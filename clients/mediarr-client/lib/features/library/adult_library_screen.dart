import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/widgets/netflix_scaffold.dart';
import '../../shared/models/adult_item.dart';
import '../search/search_keyboard.dart';
import '../../shared/services/api_client.dart';
import 'adult_decision_prompt.dart';
import 'adult_item_card.dart';

/// Adult library screen (track feature_adult_library_20261107).
///
/// A separate screen with its own data path (`/api/adult/*`), search, a review counter and paged
/// results. Selecting a card hands the item to `onSelect` so the caller owns playback and progress —
/// this screen never touches movie/episode playback.
///
/// Retention track (2026-11-11): watched-but-undecided items get a "Needs a decision" strip with
/// big **Keep** / **Delete** targets, and a focused grid card for such an item reveals the same two
/// actions (Down enters them). Both call the one durable decision endpoint; delete asks for a single
/// focused confirmation first. After a decision the list refreshes.
class AdultLibraryScreen extends StatefulWidget {
  const AdultLibraryScreen({
    super.key,
    required this.api,
    this.onSelect,
    this.autofocusFirst = true,
    this.pageSize = 24,
    this.baseUrl,
  });

  final MediarrApiClient api;
  final void Function(AdultItem item)? onSelect;
  final bool autofocusFirst;
  final int pageSize;

  /// API origin for thumbnail URLs; supplied by the router from the client state.
  final String? baseUrl;

  @override
  State<AdultLibraryScreen> createState() => _AdultLibraryScreenState();
}

class _AdultLibraryScreenState extends State<AdultLibraryScreen> {
  final _searchController = TextEditingController();
  AdultItemsPage? _page;
  bool _loading = false;
  String? _error;
  int _pageNumber = 1;

  /// Watched-but-undecided items (`GET /api/adult/decisions`), newest watched first.
  List<AdultDecisionCandidate> _decisions = const [];
  int _decisionsTotal = 0;

  /// Ids whose decision request is in flight, so a double Select cannot double-post.
  final Set<int> _deciding = {};

  /// Derived filter tags (track feature_adult_sections_tags_20261121) and the active ones.
  List<AdultTagCount> _tagChoices = const [];
  final Set<String> _activeTags = {};
  bool _onlyReview = false;


  /// Series shelves and the view toggle: Series (shelves) vs All (the flat grid).
  AdultSeriesPage? _seriesPage;
  bool _seriesMode = false;

  /// Items fetched for the "All" paging loop are also enough to group shelves locally: the
  /// library is a few hundred rows, and one extra pageSize-200 request is cheaper than a
  /// per-shelf request storm. (Revisit when the library outgrows one page.)
  List<AdultItem> _shelfItems = const [];

  /// Focus targets used to put the viewer back on a real control after the decisions list shrinks.
  final FocusNode _firstDecisionFocus = FocusNode(debugLabel: 'AdultLibrary.firstDecision');
  final FocusNode _firstCardFocus = FocusNode(debugLabel: 'AdultLibrary.firstCard');
  bool _restoreFocusAfterDecision = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _firstDecisionFocus.dispose();
    _firstCardFocus.dispose();
    super.dispose();
  }

  /// Decisions are a prompt, not the library: a failure here must never hide the grid.
  Future<List<AdultDecisionCandidate>?> _loadDecisions() async {
    try {
      final decisions = await widget.api.fetchAdultDecisions();
      if (!mounted) return null;
      setState(() {
        _decisions = decisions.items;
        _decisionsTotal = decisions.total;
      });
      return decisions.items;
    } catch (_) {
      return null;
    }
  }

  Future<void> _load({bool append = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    // Start both requests together: the decision strip must not delay the grid.
    final decisionsFuture = _loadDecisions();
    if (_tagChoices.isEmpty) unawaited(_loadTagChoices());
    try {
      final page = await widget.api.getAdultItems(
        query: _searchController.text,
        page: _pageNumber,
        pageSize: widget.pageSize,
        tags: _activeTags.toList(),
        reviewOnly: _onlyReview,
      );
      await decisionsFuture;
      if (!mounted) return;
      setState(() {
        // Titled items first, review bucket after: eight raw filenames at the top blocked discovery
        // (review finding). Order inside each group stays the server's.
        final sorted = [...page.items]..sort((a, b) {
            if (a.needsReview != b.needsReview) return a.needsReview ? 1 : -1;
            return 0;
          });
        final orderedPage = AdultItemsPage(
          items: sorted,
          page: page.page,
          pageSize: page.pageSize,
          totalCount: page.totalCount,
          needsReview: page.needsReview,
        );
        _page = append && _page != null
            ? AdultItemsPage(
                items: [..._page!.items, ...orderedPage.items],
                page: page.page,
                pageSize: page.pageSize,
                totalCount: page.totalCount,
                needsReview: page.needsReview,
              )
            : orderedPage;
      });
      _restoreFocus();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Could not load the Adult library: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// After a decision the targeted control may be gone. Land on the next decision, else the grid:
  /// focus must never be left on a node that no longer renders a cue.
  void _restoreFocus() {
    if (!_restoreFocusAfterDecision) return;
    _restoreFocusAfterDecision = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_decisions.isNotEmpty) {
        _firstDecisionFocus.requestFocus();
      } else {
        _firstCardFocus.requestFocus();
      }
    });
  }

  /// State/action tags are rendered in row 1 (and counted there), so they must
  /// not consume the top-10 slots of the tag row: that left only seven type
  /// tags and hid quality:4k / quality:480p entirely (UI review round 2,
  /// 2026-12-18). The full tag list is kept so the "More tags" picker can
  /// reach everything.
  static bool _isStateTag(String tag) =>
      const {'unwatched', 'watched', 'kept'}.contains(tag.toLowerCase());

  Future<void> _loadTagChoices() async {
    try {
      final tags = await widget.api.getAdultTags();
      if (!mounted) return;
      setState(() => _tagChoices = List<AdultTagCount>.of(tags, growable: false));
    } catch (_) {
      // Chips are a convenience; a failure must never hide the library.
    }
  }

  Future<void> _openTagPicker() async {
    final tags = _tagChoices
        .where((choice) => !_isStateTag(choice.tag))
        .toList(growable: false);
    if (tags.isEmpty) return;
    await showDialog<void>(
      context: context,
      barrierColor: const Color(0x99000000),
      builder: (_) => _AdultTagPickerDialog(
        tags: tags,
        initiallyActive: Set<String>.of(_activeTags),
        onToggle: (tag) => unawaited(_toggleTag(tag)),
      ),
    );
  }

  Future<void> _toggleTag(String tag) async {
    setState(() {
      if (!_activeTags.remove(tag)) _activeTags.add(tag);
      _pageNumber = 1;
    });
    await _load();
  }

  Future<void> _toggleSeriesMode() async {
    if (!_seriesMode) {
      setState(() => _loading = true);
      try {
        final series = await widget.api.getAdultSeries();
        final all = await widget.api.getAdultItems(pageSize: 200);
        if (!mounted) return;
        setState(() {
          _seriesPage = series;
          _shelfItems = all.items;
          _seriesMode = true;
        });
      } catch (error) {
        if (mounted) setState(() => _error = 'Could not load series: $error');
      } finally {
        if (mounted) setState(() => _loading = false);
      }
      return;
    }
    setState(() => _seriesMode = false);
  }

  /// Filters in two D-pad rows (UI review 2026-12-17): state/action chips
  /// (Series, Search, All, Needs review, Unwatched, Watched, Kept) and a second
  /// row for quality/type tags (1080p, 720p, Asian, ...). Nine chips in one row
  /// overflowed with no scroll affordance and mixed unrelated dimensions.
  Widget _filterControls() {
    final page = _page;
    final needsReview = page?.needsReview ?? 0;
    final stateChips = <Widget>[
      _chip(
        label: _seriesMode ? 'All items' : 'Series',
        selected: _seriesMode,
        onSelect: () => unawaited(_toggleSeriesMode()),
      ),
      _chip(
        label: _searchController.text.isEmpty ? 'Search…' : _searchController.text,
        selected: _searchController.text.isNotEmpty,
        onSelect: () => unawaited(_openSearchKeyboard()),
      ),
      _chip(
        label: 'All',
        selected: _activeTags.isEmpty && !_seriesMode && !_onlyReview,
        onSelect: () {
          if (_activeTags.isEmpty && !_onlyReview) return;
          setState(() {
            _activeTags.clear();
            _onlyReview = false;
            _pageNumber = 1;
          });
          unawaited(_load());
        },
      ),
      if (needsReview > 0)
        _chip(
          label: 'Needs review ($needsReview)',
          selected: _onlyReview,
          warning: true,
          onSelect: () {
            setState(() {
              _onlyReview = !_onlyReview;
              _pageNumber = 1;
            });
            unawaited(_load());
          },
        ),
    ];
    // State tags stay in row 1; the tag row shows every quality tag first (so
    // 4k / 480p are visible), then the top type tags, then any active tag that
    // would otherwise be hidden, then a picker for the rest. Before, three
    // state tags consumed top-10 slots and 4k/480p could never be selected
    // (UI review round 2, 2026-12-18).
    final otherChips = <Widget>[];
    final nonStateTags = <AdultTagCount>[];
    for (final choice in _tagChoices) {
      if (_isStateTag(choice.tag)) {
        stateChips.add(_chip(
          label: '${choice.label} (${choice.count})',
          selected: _activeTags.contains(choice.tag),
          onSelect: () => unawaited(_toggleTag(choice.tag)),
        ));
      } else {
        nonStateTags.add(choice);
      }
    }
    final qualityTags = nonStateTags
        .where((choice) => choice.tag.toLowerCase().startsWith('quality:'))
        .toList(growable: false);
    final topOtherTags = nonStateTags
        .where((choice) => !choice.tag.toLowerCase().startsWith('quality:'))
        .take(8)
        .toList(growable: false);
    final visibleTags = <AdultTagCount>[...qualityTags, ...topOtherTags];
    for (final choice in nonStateTags) {
      if (_activeTags.contains(choice.tag) &&
          !visibleTags.any((visible) => visible.tag == choice.tag)) {
        visibleTags.add(choice);
      }
    }
    for (final choice in visibleTags) {
      otherChips.add(_chip(
        label: '${choice.label} (${choice.count})',
        selected: _activeTags.contains(choice.tag),
        onSelect: () => unawaited(_toggleTag(choice.tag)),
      ));
    }
    if (nonStateTags.length > visibleTags.length) {
      otherChips.add(_chip(
        label: 'More tags (${nonStateTags.length})',
        selected: false,
        onSelect: () => unawaited(_openTagPicker()),
      ));
    }
    Widget row(List<Widget> chips) => SizedBox(
          height: 46,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: chips.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) => chips[index],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row(stateChips),
        if (otherChips.isNotEmpty) ...[
          const SizedBox(height: 8),
          row(otherChips),
        ],
      ],
    );
  }

  Widget _chip({
    required String label,
    required bool selected,
    required VoidCallback onSelect,
    bool warning = false,
  }) {
    return FocusableAction(
      variant: FocusableActionVariant.button,
      onSelect: onSelect,
      borderRadius: 20,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          // Accent = focus (drawn by FocusableAction), check = selected: a filled chip.
          color: selected
              ? (warning ? const Color(0xFFB45309) : const Color(0xFF2563EB))
              : const Color(0xFF1F2937),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected
                ? (warning ? const Color(0xFFFBBF24) : const Color(0xFF60A5FA))
                : (warning ? const Color(0xFF92400E) : const Color(0xFF374151)),
          ),
        ),
        child: Row(children: [
          if (selected) ...[
            const Icon(Icons.check, size: 16, color: Colors.white),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ]),
      ),
    );
  }

  /// Shelves: one horizontal row per series key, most populated first. Items without a
  /// shelf appear only under All - a shelf is never invented to hide that.
  Widget _seriesShelves() {
    final page = _seriesPage;
    if (page == null) return const Center(child: CircularProgressIndicator());
    final byKey = <String, List<AdultItem>>{};
    for (final item in _shelfItems) {
      final key = item.seriesKey?.trim();
      if (key == null || key.isEmpty) continue;
      byKey.putIfAbsent(key, () => []).add(item);
    }
    final shelves = page.series.where((shelf) => (byKey[shelf.seriesKey] ?? const []).isNotEmpty).toList();
    if (shelves.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text('No series shelves yet.', style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 16)),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 48),
      itemCount: shelves.length,
      itemBuilder: (context, index) {
        final shelf = shelves[index];
        final shelfItems = byKey[shelf.seriesKey]!;
        return Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Text(
                  shelf.seriesKey,
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 8),
                Text('${shelfItems.length}', style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 16)),
              ]),
              const SizedBox(height: 10),
              SizedBox(
                height: 250,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: shelfItems.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 16),
                  itemBuilder: (context, cardIndex) {
                    final item = shelfItems[cardIndex];
                    return SizedBox(
                      width: 300,
                      child: AdultItemCard(
                        item: item,
                        imageUrl: _thumbUrl(item),
                        onSelect: () => widget.onSelect?.call(item),
                        showDecisionActions: false,
                        deciding: false,
                        onKeep: () {},
                        onDelete: () {},
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Opens the TV's own keyboard: it appends characters to the query and applies on Select.
  Future<void> _openSearchKeyboard() async {
    final draft = ValueNotifier<String>(_searchController.text);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: ValueListenableBuilder<String>(
          valueListenable: draft,
          builder: (context, value, _) => Text(
            value.isEmpty ? 'Search the Adult library' : value,
            style: const TextStyle(color: Colors.white, fontSize: 22),
          ),
        ),
        content: SizedBox(
          width: 620,
          child: SearchKeyboard(
            onCharacter: (character) => draft.value += character,
            onBackspace: () {
              if (draft.value.isNotEmpty) draft.value = draft.value.substring(0, draft.value.length - 1);
            },
            onClear: () => draft.value = '',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              final query = draft.value.trim();
              _searchController.text = query;
              Navigator.of(dialogContext).pop();
              _submitSearch(query);
            },
            child: const Text('Search'),
          ),
        ],
      ),
    );
    draft.dispose();
    if (mounted) setState(() {});
  }

  void _submitSearch(String value) {
    _pageNumber = 1;
    _load();
  }

  /// Auto-advance: the remote has no obvious way to reach paging buttons, so focusing a card near
  /// the end of the grid loads the next page and appends it.
  void _maybeLoadNext(int index) {
    final page = _page;
    if (page == null || _loading) return;
    if (_pageNumber >= page.totalPages) return;
    // Prefetch two rows early so a fast Down press never outruns the network (review finding).
    if (index < page.items.length - 8) return;
    _pageNumber += 1;
    unawaited(_load(append: true));
  }

  String? _thumbUrl(AdultItem item) {
    final thumb = item.thumbUrl;
    if (thumb == null) return null;
    final base = widget.baseUrl ?? '';
    return thumb.startsWith('http') ? thumb : '$base$thumb';
  }

  Future<void> _decide({
    required int id,
    required String title,
    required String decision,
  }) async {
    if (_deciding.contains(id)) return;
    // One confirmation, defaulting to Keep: delete physically purges the file.
    if (decision == 'delete' && !await confirmAdultDelete(context, title)) return;
    if (!mounted) return;
    setState(() => _deciding.add(id));
    try {
      final result = await widget.api.decideAdultItem(id, decision);
      if (!mounted) return;
      _restoreFocusAfterDecision = true;
      _showMessage(_decisionMessage(title, decision, result));
      await _load();
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not save the decision: $error', isError: true);
    } finally {
      if (mounted) setState(() => _deciding.remove(id));
    }
  }

  String _decisionMessage(String title, String decision, AdultDecisionResult result) {
    if (result.alreadyDecided) {
      return decision == 'delete' ? 'Already deleted: $title' : 'Already kept: $title';
    }
    return decision == 'delete'
        ? 'Deleted “$title” — file quarantined and purged'
        : 'Kept “$title”';
  }

  void _showMessage(String message, {bool isError = false}) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 4),
          backgroundColor: isError ? const Color(0xFF7F1D1D) : const Color(0xFF1F2937),
          content: Text(
            message,
            style: const TextStyle(color: Colors.white, fontSize: 16),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    final items = page?.items ?? const <AdultItem>[];
    final undecidedIds = {for (final candidate in _decisions) candidate.id};
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0F),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    'Adult',
                    style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      '${page?.totalCount ?? 0} items'
                      '${_decisions.isNotEmpty ? ' · ${_decisions.length} need a decision' : ''}',
                      style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 16),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _filterControls(),
              const SizedBox(height: 12),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: Color(0xFFF87171), fontSize: 16)),
              if (_decisions.isNotEmpty) _decisionsSection(),
              Expanded(
                child: _seriesMode
                    ? _seriesShelves()
                    : _loading && items.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : Stack(children: [
                      GridView.builder(
                        // Card height fits a 96px still + title + metadata + the review badge. At 120 it
                        // clipped the badge, so the header claimed "8 need review" while no visible card
                        // showed one (review finding, 2026-11-08).
                        padding: const EdgeInsets.only(bottom: 48),
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 320,
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 16,
                          mainAxisExtent: 250,
                        ),
                        itemCount: items.length,
                        itemBuilder: (context, index) => AdultItemCard(
                          item: items[index],
                          // The decision strip owns initial focus while it has items: it is the
                          // actionable part of the screen and its first Keep is a real control.
                          autofocus:
                              widget.autofocusFirst && _decisions.isEmpty && index == 0,
                          focusNode: index == 0 ? _firstCardFocus : null,
                          imageUrl: _thumbUrl(items[index]),
                          onFocused: () => _maybeLoadNext(index),
                          onSelect: () => widget.onSelect?.call(items[index]),
                          showDecisionActions:
                              undecidedIds.contains(items[index].id) && !items[index].keep,
                          deciding: _deciding.contains(items[index].id),
                          onKeep: () => _decide(
                            id: items[index].id,
                            title: items[index].displayTitle,
                            decision: 'keep',
                          ),
                          onDelete: () => _decide(
                            id: items[index].id,
                            title: items[index].displayTitle,
                            decision: 'delete',
                          ),
                        ),
                      ),
                      // Auto-paging is silent otherwise: nothing tells the viewer more is coming or
                      // that they reached the end (review finding, 2026-11-08).
                      if (_loading)
                        const Positioned(
                          left: 0,
                          right: 0,
                          bottom: 8,
                          child: Center(
                            child: Text('Loading more…', style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 14)),
                          ),
                        )
                      else if (page != null && _pageNumber >= page.totalPages)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 8,
                          child: Center(
                            child: Text(
                              '${page.items.length} of ${page.totalCount} · end of list',
                              style: const TextStyle(color: Color(0xFF6B7280), fontSize: 13),
                            ),
                          ),
                        ),
                    ]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _decisionsSection() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.how_to_vote_outlined, color: Color(0xFFFBBF24), size: 20),
              const SizedBox(width: 8),
              const Text(
                'Needs a decision',
                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 10),
              Text(
                _decisionsTotal > _decisions.length
                    ? '${_decisions.length} of $_decisionsTotal watched'
                    : '${_decisions.length} watched',
                style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 14),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 124,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _decisions.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final candidate = _decisions[index];
                return _DecisionTile(
                  candidate: candidate,
                  // Keep is the default focus: one stray Select must never delete a file.
                  autofocus: widget.autofocusFirst && index == 0,
                  focusNode: index == 0 ? _firstDecisionFocus : null,
                  busy: _deciding.contains(candidate.id),
                  onKeep: () => _decide(
                    id: candidate.id,
                    title: candidate.displayTitle,
                    decision: 'keep',
                  ),
                  onDelete: () => _decide(
                    id: candidate.id,
                    title: candidate.displayTitle,
                    decision: 'delete',
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// One watched-undecided item in the "Needs a decision" strip.
class _DecisionTile extends StatelessWidget {
  const _DecisionTile({
    required this.candidate,
    required this.autofocus,
    required this.busy,
    required this.onKeep,
    required this.onDelete,
    this.focusNode,
  });

  final AdultDecisionCandidate candidate;
  final bool autofocus;
  final bool busy;
  final VoidCallback onKeep;
  final VoidCallback onDelete;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 300,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF262635)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            candidate.displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(
            _metaLine(candidate),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 12),
          ),
          const Spacer(),
          Row(
            children: [
              Expanded(
                child: _DecisionButton(
                  label: 'Keep',
                  icon: Icons.check,
                  color: const Color(0xFF86EFAC),
                  autofocus: autofocus,
                  focusNode: focusNode,
                  onSelect: busy ? null : onKeep,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _DecisionButton(
                  label: 'Delete',
                  icon: Icons.delete_outline,
                  color: const Color(0xFFFCA5A5),
                  onSelect: busy ? null : onDelete,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _metaLine(AdultDecisionCandidate candidate) {
    final parts = <String>[];
    if (candidate.subtitleLine.isNotEmpty) parts.add(candidate.subtitleLine);
    if (candidate.sizeBytes > 0) parts.add(_formatBytes(candidate.sizeBytes));
    final watched = candidate.lastPlayedAt;
    if (watched != null) parts.add('watched ${_relativeDay(watched)}');
    return parts.isEmpty ? 'watched' : parts.join(' · ');
  }

  static String _formatBytes(int bytes) {
    const gigabyte = 1024 * 1024 * 1024;
    if (bytes >= gigabyte) return '${(bytes / gigabyte).toStringAsFixed(1)} GB';
    return '${(bytes / (1024 * 1024)).round()} MB';
  }

  static String _relativeDay(DateTime watched) {
    final days = DateTime.now().difference(watched).inDays;
    if (days <= 0) return 'today';
    return '${days}d ago';
  }
}

/// A big D-pad target of the decisions strip (same white focus ring as every other control).
class _DecisionButton extends StatelessWidget {
  const _DecisionButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onSelect,
    this.autofocus = false,
    this.focusNode,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback? onSelect;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    return FocusableAction(
      focusNode: focusNode,
      autofocus: autofocus,
      variant: FocusableActionVariant.button,
      borderRadius: 6,
      focusPadding: 2,
      onSelect: onSelect,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF1F2937),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.8)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full tag picker behind the "More tags" chip.
///
/// The chip strip can only show a handful of tags; the API returns 66 (63
/// non-state). Multi-select toggles apply immediately to the library behind
/// the dialog; Back closes it and the active chips stay in the strip.
class _AdultTagPickerDialog extends StatefulWidget {
  const _AdultTagPickerDialog({
    required this.tags,
    required this.initiallyActive,
    required this.onToggle,
  });

  final List<AdultTagCount> tags;
  final Set<String> initiallyActive;
  final ValueChanged<String> onToggle;

  @override
  State<_AdultTagPickerDialog> createState() => _AdultTagPickerDialogState();
}

class _AdultTagPickerDialogState extends State<_AdultTagPickerDialog> {
  late final Set<String> _selected = Set<String>.of(widget.initiallyActive);

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFF111827),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 600),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('All tags',
                  style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              const Text('Select to toggle a tag; Back closes this dialog.',
                  style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 14)),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var index = 0; index < widget.tags.length; index++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: FocusableAction(
                            variant: FocusableActionVariant.button,
                            autofocus: index == 0,
                            onSelect: () {
                              final tag = widget.tags[index].tag;
                              setState(() {
                                if (!_selected.remove(tag)) _selected.add(tag);
                              });
                              widget.onToggle(tag);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              decoration: BoxDecoration(
                                color: _selected.contains(widget.tags[index].tag)
                                    ? const Color(0xFF1E3A8A)
                                    : const Color(0xFF1F2937),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: _selected.contains(widget.tags[index].tag)
                                      ? const Color(0xFF60A5FA)
                                      : Colors.transparent,
                                ),
                              ),
                              child: Row(
                                children: [
                                  if (_selected.contains(widget.tags[index].tag)) ...[
                                    const Icon(Icons.check, size: 18, color: Colors.white),
                                    const SizedBox(width: 8),
                                  ],
                                  Expanded(
                                    child: Text(widget.tags[index].label,
                                        style: const TextStyle(color: Colors.white, fontSize: 17)),
                                  ),
                                  Text('${widget.tags[index].count}',
                                      style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 15)),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              const Text('Back closes this dialog',
                  style: TextStyle(color: Color(0xFF6B7280), fontSize: 14)),
            ],
          ),
        ),
      ),
    );
  }
}
