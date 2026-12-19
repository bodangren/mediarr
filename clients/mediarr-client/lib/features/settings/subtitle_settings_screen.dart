import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../../shared/models/tv_settings.dart';
import '../../shared/services/api_client.dart';

/// Subtitles settings on the TV (owner console #3, 2026-12-19).
///
/// Reads/writes the TV-safe `GET/PUT /api/settings/subtitles` endpoint: the wanted-language
/// priority order and the subtitle-provider status. Provider keys are write-only here — they are
/// never echoed back (unlike the SPA's provider endpoint, audit F-05). Before this the TV could not
/// configure subtitle priority or keys at all, so subtitle fetching was SPA-only.
///
/// Reached from Settings → Manage → Subtitles.
class SubtitleSettingsScreen extends ConsumerStatefulWidget {
  const SubtitleSettingsScreen({super.key});

  @override
  ConsumerState<SubtitleSettingsScreen> createState() =>
      _SubtitleSettingsScreenState();
}

class _SubtitleSettingsScreenState
    extends ConsumerState<SubtitleSettingsScreen> {
  List<String>? _languages;
  List<SubtitleProviderStatus>? _providers;
  Object? _error;
  bool _loading = true;
  String? _busy;

  final FocusNode _backNode = FocusNode(debugLabel: 'Subtitles.back');
  final FocusNode _retryNode = FocusNode(debugLabel: 'Subtitles.retry');
  final FocusNode _addNode = FocusNode(debugLabel: 'Subtitles.add');
  final Map<String, FocusNode> _rowNodes = {};

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _backNode.dispose();
    _retryNode.dispose();
    _addNode.dispose();
    for (final node in _rowNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _rowNode(String code) =>
      _rowNodes.putIfAbsent(code, () => FocusNode(debugLabel: 'Subtitles.row.$code'));

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final settings = await ref.read(apiClientProvider.notifier).getSubtitleSettings();
      if (!mounted) return;
      setState(() {
        _languages = List.of(settings.wantedLanguages);
        _providers = settings.providers;
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final languages = _languages ?? const <String>[];
        if (languages.isNotEmpty) {
          _rowNode(languages.first).requestFocus();
        } else {
          _addNode.requestFocus();
        }
      });
    } catch (error, stack) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
      unawaited(ref.read(errorReporterProvider).report(
            message: 'subtitle settings load failed: $error',
            stack: stack.toString(),
            route: '/settings/subtitles',
          ));
    }
  }

  Future<void> _saveLanguages(
    List<String> next, {
    String? focusCode,
  }) async {
    if (_busy != null) return;
    final previous = List<String>.of(_languages ?? const <String>[]);
    setState(() {
      _busy = 'languages';
      _languages = List.of(next);
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final settings = await ref
          .read(apiClientProvider.notifier)
          .putSubtitleSettings(wantedLanguages: next);
      if (!mounted) return;
      setState(() {
        _languages = List.of(settings.wantedLanguages);
        _providers = settings.providers;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final languages = _languages ?? const <String>[];
        if (focusCode != null && languages.contains(focusCode)) {
          _rowNode(focusCode).requestFocus();
        } else if (languages.isNotEmpty) {
          _rowNode(languages.first).requestFocus();
        } else {
          _addNode.requestFocus();
        }
      });
    } catch (error, stack) {
      if (!mounted) return;
      setState(() => _languages = previous);
      unawaited(ref.read(errorReporterProvider).report(
            message: 'subtitle language save failed: $error',
            stack: stack.toString(),
            route: '/settings/subtitles',
          ));
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text('Could not save languages: $error')),
      );
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _addLanguage() async {
    if (_busy != null) return;
    final languages = _languages ?? const <String>[];
    final code = await showDialog<String>(
      context: context,
      builder: (_) => _LanguagePickerDialog(existing: languages),
    );
    if (!mounted || code == null || code.isEmpty) return;
    if (languages.contains(code)) return;
    await _saveLanguages([...languages, code], focusCode: code);
  }

  Future<void> _removeLanguage(String code) async {
    if (_busy != null) return;
    final languages = List<String>.of(_languages ?? const <String>[]);
    final index = languages.indexOf(code);
    if (index < 0) return;
    languages.removeAt(index);
    final nextFocus = languages.isEmpty
        ? null
        : languages[index.clamp(0, languages.length - 1)];
    await _saveLanguages(languages, focusCode: nextFocus);
  }

  Future<void> _moveLanguage(String code, int delta) async {
    if (_busy != null) return;
    final languages = List<String>.of(_languages ?? const <String>[]);
    final index = languages.indexOf(code);
    final target = index + delta;
    if (index < 0 || target < 0 || target >= languages.length) return;
    languages.removeAt(index);
    languages.insert(target, code);
    await _saveLanguages(languages, focusCode: code);
  }

  Future<void> _setProviderKey(SubtitleProviderStatus provider) async {
    if (_busy != null) return;
    final key = await showDialog<String>(
      context: context,
      builder: (_) => _ApiKeyDialog(provider: provider),
    );
    if (!mounted || key == null || key.isEmpty) return;
    await _applyProviderKeys(provider, key);
  }

  Future<void> _clearProviderKey(SubtitleProviderStatus provider) async {
    if (_busy != null) return;
    await _applyProviderKeys(provider, null);
  }

  Future<void> _applyProviderKeys(
    SubtitleProviderStatus provider,
    String? key,
  ) async {
    if (_busy != null) return;
    setState(() => _busy = 'provider:${provider.id}');
    final messenger = ScaffoldMessenger.of(context);
    try {
      final settings = await ref
          .read(apiClientProvider.notifier)
          .putSubtitleSettings(providers: {provider.id: key});
      if (!mounted) return;
      setState(() {
        _languages = List.of(settings.wantedLanguages);
        _providers = settings.providers;
      });
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          content: Text(key == null
              ? 'Removed the ${provider.name} key'
              : 'Saved the ${provider.name} key'),
        ),
      );
    } catch (error, stack) {
      if (!mounted) return;
      unawaited(ref.read(errorReporterProvider).report(
            message: 'subtitle provider key save failed: $error',
            stack: stack.toString(),
            route: '/settings/subtitles',
            context: {'provider': provider.id},
          ));
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text('Could not save the key: $error')),
      );
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final languages = _languages ?? const <String>[];
    final providers = _providers ?? const <SubtitleProviderStatus>[];
    final active = providers.where((p) => p.isActive).length;
    final summary = _loading
        ? 'Loading…'
        : _error != null
            ? 'Could not load'
            : '${languages.isEmpty ? 'No wanted languages' : languages.map(subtitleLanguageName).join(' → ')} · '
                '$active of ${providers.length} providers active';

    return NetflixScaffold(
      child: Scaffold(
        backgroundColor: MediarrColors.surfaceBase,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                child: Row(
                  children: [
                    FocusableAction(
                      focusNode: _backNode,
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () => Navigator.of(context).maybePop(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 12),
                        color: MediarrColors.surfaceCard,
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.arrow_back,
                                size: 28, color: MediarrColors.textPrimary),
                            SizedBox(width: 8),
                            Text(
                              'Back',
                              style: TextStyle(
                                color: MediarrColors.textPrimary,
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Subtitles',
                            style: TextStyle(
                              color: MediarrColors.textPrimary,
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            summary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: MediarrColors.textSecondary,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    FocusableAction(
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: _load,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: MediarrColors.surfaceCard,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: MediarrColors.borderSubtle),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.refresh,
                                color: MediarrColors.textPrimary, size: 22),
                            SizedBox(width: 6),
                            Text(
                              'Refresh',
                              style: TextStyle(
                                color: MediarrColors.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // Keep the header actions clear of the shell's top-right clock.
                    const SizedBox(width: 120),
                  ],
                ),
              ),
              Expanded(child: _buildBody(languages, providers)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    List<String> languages,
    List<SubtitleProviderStatus> providers,
  ) {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 48,
              height: 48,
              child: CircularProgressIndicator(
                  strokeWidth: 4, color: MediarrColors.accentPrimary),
            ),
            SizedBox(height: 14),
            Text('Loading subtitle settings…',
                style: TextStyle(color: MediarrColors.textSecondary, fontSize: 18)),
          ],
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline,
                color: MediarrColors.statusError, size: 56),
            const SizedBox(height: 12),
            const Text(
              'Could not load subtitle settings',
              style: TextStyle(
                color: MediarrColors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 48),
              child: Text(
                '$_error',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: MediarrColors.textSecondary, fontSize: 15),
              ),
            ),
            const SizedBox(height: 20),
            FocusableAction(
              focusNode: _retryNode,
              autofocus: true,
              variant: FocusableActionVariant.button,
              borderRadius: 8,
              onSelect: _load,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                decoration: BoxDecoration(
                  color: MediarrColors.accentPrimary,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Retry',
                  style: TextStyle(
                    color: Colors.black,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
      children: [
        const _SectionHeader('WANTED LANGUAGES — PRIORITY ORDER'),
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            'Subtitle automation fetches these languages in this order (when no per-title override exists).',
            style: TextStyle(color: MediarrColors.textSecondary, fontSize: 14),
          ),
        ),
        if (languages.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'No wanted languages — add one below.',
              style: TextStyle(color: MediarrColors.textSecondary, fontSize: 18),
            ),
          )
        else
          for (var i = 0; i < languages.length; i++)
            Padding(
              key: ValueKey('lang:${languages[i]}'),
              padding: const EdgeInsets.only(bottom: 8),
              child: _languageRow(i, languages[i], languages.length),
            ),
        FocusableAction(
          focusNode: _addNode,
          variant: FocusableActionVariant.button,
          borderRadius: 10,
          onSelect: _addLanguage,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              color: MediarrColors.surfaceCard,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: MediarrColors.borderSubtle),
            ),
            child: const Row(
              children: [
                Icon(Icons.add, color: MediarrColors.accentPrimary, size: 24),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Add a language',
                    style: TextStyle(
                      color: MediarrColors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right,
                    color: MediarrColors.textSecondary, size: 24),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        const _SectionHeader('PROVIDERS'),
        if (providers.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'No subtitle providers are registered.',
              style: TextStyle(color: MediarrColors.textSecondary, fontSize: 18),
            ),
          )
        else
          for (final provider in providers)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _providerRow(provider),
            ),
      ],
    );
  }

  Widget _languageRow(int index, String code, int count) {
    final busy = _busy == 'languages';
    final firstNode = _rowNode(code);
    final actions = <Widget>[];
    void addPill(Widget pill) {
      if (actions.isNotEmpty) actions.add(const SizedBox(width: 8));
      actions.add(pill);
    }

    if (index > 0) {
      addPill(FocusableAction(
        focusNode: actions.isEmpty ? firstNode : null,
        variant: FocusableActionVariant.button,
        borderRadius: 8,
        onSelect: () => _moveLanguage(code, -1),
        child: _pill('Up'),
      ));
    }
    if (index < count - 1) {
      addPill(FocusableAction(
        focusNode: actions.isEmpty ? firstNode : null,
        variant: FocusableActionVariant.button,
        borderRadius: 8,
        onSelect: () => _moveLanguage(code, 1),
        child: _pill('Down'),
      ));
    }
    addPill(FocusableAction(
      focusNode: actions.isEmpty ? firstNode : null,
      variant: FocusableActionVariant.button,
      borderRadius: 8,
      onSelect: () => _removeLanguage(code),
      child: _pill('Remove'),
    ));

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 10, 12, 10),
      decoration: BoxDecoration(
        color: MediarrColors.surfaceCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: MediarrColors.borderSubtle),
      ),
      child: Row(
        children: [
          Text(
            '${index + 1}',
            style: const TextStyle(
              color: MediarrColors.textSecondary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              '${subtitleLanguageName(code)} ($code)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: MediarrColors.textPrimary,
                fontSize: 19,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 3, color: MediarrColors.accentPrimary),
              ),
            )
          else
            ...actions,
        ],
      ),
    );
  }

  Widget _providerRow(SubtitleProviderStatus provider) {
    final busy = _busy == 'provider:${provider.id}';
    final statusColor = provider.isActive
        ? MediarrColors.statusSuccess
        : provider.status == 'unavailable'
            ? MediarrColors.statusError
            : MediarrColors.textSecondary;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
      decoration: BoxDecoration(
        color: MediarrColors.surfaceCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: MediarrColors.borderSubtle),
      ),
      child: Row(
        children: [
          Icon(
            provider.isActive
                ? Icons.check_circle_outline
                : provider.status == 'unavailable'
                    ? Icons.error_outline
                    : Icons.key_off_outlined,
            color: statusColor,
            size: 26,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  provider.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: MediarrColors.textPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  provider.statusLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: statusColor, fontSize: 15),
                ),
              ],
            ),
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 3, color: MediarrColors.accentPrimary),
              ),
            )
          else if (!provider.isEmbedded && provider.available) ...[
            // Unavailable providers get no key action: setting a key cannot register them.
            FocusableAction(
              variant: FocusableActionVariant.button,
              borderRadius: 8,
              onSelect: () => _setProviderKey(provider),
              child: _pill(provider.configured ? 'Change key' : 'Set key'),
            ),
            if (provider.configured) ...[
              const SizedBox(width: 8),
              FocusableAction(
                variant: FocusableActionVariant.button,
                borderRadius: 8,
                onSelect: () => _clearProviderKey(provider),
                child: _pill('Clear key'),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _pill(String label, {bool enabled = true}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: MediarrColors.surfaceCard,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: MediarrColors.borderSubtle),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: enabled
              ? MediarrColors.textPrimary
              : MediarrColors.textSecondary.withValues(alpha: 0.4),
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        label,
        style: const TextStyle(
          color: MediarrColors.textSecondary,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}

/// Picks one language code the wanted list does not have yet.
class _LanguagePickerDialog extends StatelessWidget {
  const _LanguagePickerDialog({required this.existing});

  final List<String> existing;

  @override
  Widget build(BuildContext context) {
    final available = kCommonSubtitleLanguages
        .where((language) => !existing.contains(language.code))
        .toList();
    return FocusScope(
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: AlertDialog(
          backgroundColor: MediarrColors.surfaceElevated,
          title: const Text(
            'Add a language',
            style: TextStyle(color: MediarrColors.textPrimary),
          ),
          content: SizedBox(
            width: 520,
            height: 420,
            child: available.isEmpty
                ? const Center(
                    child: Text(
                      'Every common language is already in the list.',
                      style: TextStyle(
                          color: MediarrColors.textSecondary, fontSize: 17),
                    ),
                  )
                : ListView.separated(
                    itemCount: available.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      final language = available[index];
                      return FocusableAction(
                        autofocus: index == 0,
                        variant: FocusableActionVariant.button,
                        borderRadius: 8,
                        onSelect: () => Navigator.of(context).pop(language.code),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: MediarrColors.surfaceCard,
                            borderRadius: BorderRadius.circular(8),
                            border:
                                Border.all(color: MediarrColors.borderSubtle),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  language.name,
                                  style: const TextStyle(
                                    color: MediarrColors.textPrimary,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                language.code,
                                style: const TextStyle(
                                  color: MediarrColors.textSecondary,
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Icon(Icons.add,
                                  color: MediarrColors.accentPrimary, size: 24),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

/// Write-only provider key entry. The existing key is never shown; Save pops the new key.
class _ApiKeyDialog extends StatefulWidget {
  const _ApiKeyDialog({required this.provider});

  final SubtitleProviderStatus provider;

  @override
  State<_ApiKeyDialog> createState() => _ApiKeyDialogState();
}

class _ApiKeyDialogState extends State<_ApiKeyDialog> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _cancelNode = FocusNode(debugLabel: 'ApiKey.cancel');

  @override
  void dispose() {
    _controller.dispose();
    _cancelNode.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return FocusScope(
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: AlertDialog(
          backgroundColor: MediarrColors.surfaceElevated,
          title: Text(
            '${widget.provider.name} API key',
            style: const TextStyle(color: MediarrColors.textPrimary),
          ),
          content: SizedBox(
            width: 620,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.provider.configured
                      ? 'A key is already set. Saving replaces it; the current key is never shown.'
                      : 'The key is stored on the server and never shown again.',
                  style: const TextStyle(
                      color: MediarrColors.textSecondary, fontSize: 15),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _controller,
                  autofocus: true,
                  style: const TextStyle(
                      color: MediarrColors.textPrimary, fontSize: 18),
                  decoration: const InputDecoration(
                    hintText: 'Paste or type the API key, then press Done',
                    hintStyle: TextStyle(color: MediarrColors.textSecondary),
                    enabledBorder: OutlineInputBorder(
                      borderSide: BorderSide(color: MediarrColors.borderSubtle),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderSide: BorderSide(color: MediarrColors.accentPrimary),
                    ),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FocusableAction(
                      focusNode: _cancelNode,
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () => Navigator.of(context).pop(),
                      child: _dialogPill('Cancel'),
                    ),
                    const SizedBox(width: 10),
                    FocusableAction(
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: _submit,
                      child: _dialogPill('Save', primary: true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dialogPill(String label, {bool primary = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
      decoration: BoxDecoration(
        color: primary ? MediarrColors.accentPrimary : MediarrColors.surfaceCard,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: primary ? MediarrColors.accentPrimary : Colors.white24,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: primary ? Colors.black : MediarrColors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
