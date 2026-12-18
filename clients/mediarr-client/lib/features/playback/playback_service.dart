import 'dart:async';
import '../../core/media/audio_focus.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import '../../shared/services/api_client.dart';
import 'media_player.dart';
import 'subtitle_renderer.dart';
import 'track_selection.dart';

/// Playback state.
enum PlaybackStatus { idle, loading, playing, paused, buffering, error, completed }

Duration normalizeResumeOffset(Duration resumeFrom) =>
    resumeFrom < Duration.zero ? Duration.zero : resumeFrom;

/// Nudge steps supported by the playback UI (FR-7).
///
/// Subtitle timing nudge is Kodi-style: ±5s, ±1s, ±0.5s, plus a reset.
const List<Duration> subtitleNudgeSteps = <Duration>[
  Duration(milliseconds: -5000),
  Duration(milliseconds: -1000),
  Duration(milliseconds: -500),
  Duration(milliseconds: 500),
  Duration(milliseconds: 1000),
  Duration(milliseconds: 5000),
];

/// Immutable playback state.
class PlaybackState {
  const PlaybackState({
    this.status = PlaybackStatus.idle,
    this.mediaTitle,
    this.mediaId,
    this.mediaType,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = Duration.zero,
    this.error,
    this.audioTracks = const [],
    this.subtitleTracks = const [],
    this.selectedAudioIndex,
    this.selectedSubtitleIndex,
    this.subtitleDelay = Duration.zero,
    this.subtitleDelayToast,
    this.seekToast,
    // Hidden by default: the transport overlay appears via `showOverlay()`
    // (startup and every input) and hides on its 4 s window (FR-7). A `true`
    // default created a spurious hide transition during playback start, which
    // parked focus on the key handler instead of the overlay's controls.
    this.overlayVisible = false,
  });

  final PlaybackStatus status;
  final String? mediaTitle;
  final int? mediaId;
  final String? mediaType;
  final Duration position;
  final Duration duration;
  final Duration buffered;
  final String? error;
  final List<AudioTrackInfo> audioTracks;
  final List<SubtitleTrackInfo> subtitleTracks;
  final int? selectedAudioIndex;
  final int? selectedSubtitleIndex;
  final Duration subtitleDelay;
  final String? subtitleDelayToast;
  /// Transient label for a seek performed while the overlay is hidden, e.g. "+30s".
  final String? seekToast;
  final bool overlayVisible;

  double get progress =>
      duration.inMilliseconds > 0
          ? position.inMilliseconds / duration.inMilliseconds
          : 0.0;

  PlaybackState copyWith({
    PlaybackStatus? status,
    String? mediaTitle,
    int? mediaId,
    String? mediaType,
    Duration? position,
    Duration? duration,
    Duration? buffered,
    String? error,
    List<AudioTrackInfo>? audioTracks,
    List<SubtitleTrackInfo>? subtitleTracks,
    int? selectedAudioIndex,
    int? selectedSubtitleIndex,
    bool clearSelectedAudioIndex = false,
    bool clearSelectedSubtitleIndex = false,
    Duration? subtitleDelay,
    String? subtitleDelayToast,
    String? seekToast,
    bool clearSeekToast = false,
    bool clearSubtitleDelayToast = false,
    bool? overlayVisible,
  }) {
    return PlaybackState(
      status: status ?? this.status,
      mediaTitle: mediaTitle ?? this.mediaTitle,
      mediaId: mediaId ?? this.mediaId,
      mediaType: mediaType ?? this.mediaType,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      buffered: buffered ?? this.buffered,
      error: error,
      audioTracks: audioTracks ?? this.audioTracks,
      subtitleTracks: subtitleTracks ?? this.subtitleTracks,
      selectedAudioIndex: clearSelectedAudioIndex
          ? null
          : (selectedAudioIndex ?? this.selectedAudioIndex),
      selectedSubtitleIndex: clearSelectedSubtitleIndex
          ? null
          : (selectedSubtitleIndex ?? this.selectedSubtitleIndex),
      subtitleDelay: subtitleDelay ?? this.subtitleDelay,
      subtitleDelayToast:
          clearSubtitleDelayToast ? null : (subtitleDelayToast ?? this.subtitleDelayToast),
      // seekToast was missing from copyWith, so the hidden-seek feedback was always null
      // (fixed 2026-12-19: the toast is the only confirmation when the HUD is hidden).
      seekToast: clearSeekToast ? null : (seekToast ?? this.seekToast),
      overlayVisible: overlayVisible ?? this.overlayVisible,
    );
  }
}

/// Manages media playback.
///
/// FR-6: on every `play()`, when the player discovers tracks, the service
/// silently selects English audio + Chinese Simplified subs. Manual picker
/// is reachable through `selectAudio` / `selectSubtitle`.
///
/// FR-7: subtitle timing nudge is exposed via `nudgeSubtitleDelay` /
/// `resetSubtitleDelay`. Offset is per-session (per `play()` call) and is
/// cleared whenever a different media item starts.
/// Replacement for the default `/api/playback/progress` write. Used by the Adult library, whose
/// progress lives on its own endpoint and must never enter movie/episode Continue Watching.
typedef PlaybackProgressReporter = Future<void> Function({
  required int mediaId,
  required String type,
  required int positionSeconds,
  required int durationSeconds,
});

/// True when a progress write must be skipped because a resume seek has not landed yet.
///
/// Device defect 2026-11-08: resuming The Avengers at 27% reported position 6 s before the seek
/// completed, overwriting the stored 38:35 bookmark. A report is suppressed while it is far behind
/// the resume target and the player has only just opened.
bool shouldSkipProgressReport({
  required Duration position,
  required Duration? resumeTarget,
  required Duration sincePlayStart,
}) {
  final target = resumeTarget;
  if (target == null || target <= const Duration(seconds: 30)) return false;
  if (sincePlayStart >= const Duration(seconds: 120)) return false;
  return position + const Duration(seconds: 15) < target;
}

/// `m:ss` / `h:mm:ss` for the hidden-seek toast, matching the HUD clock.
String formatPlaybackClock(Duration d) {
  final hours = d.inHours;
  final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (hours > 0) return '$hours:$minutes:$seconds';
  return '$minutes:$seconds';
}

/// Retry rule for a resume seek that lost the race with stream loading.
///
/// Default number of automatic retries for a stream that fails to open.
///
/// Raised from 2 to 6 on 2026-11-26: the TV logged `player error: Failed to open
/// .../stream` three times (22:29:02/09/16) while the engine's event loop was
/// stalled up to 31 s by overlapping maintenance sweeps, and gave up after ~25 s.
/// With exponential backoff the budget spans about a minute, which is how long a
/// stalled engine took to recover.
const int defaultMaxOpenRetries = 6;

/// Largest delay between open retries; a stalled engine clears well inside this,
/// while a genuinely dead URL still fails within a minute.
const Duration maxOpenRetryDelay = Duration(seconds: 15);

/// Exponential backoff for the [retry]-th automatic open retry (1-based):
/// `base * 2^(retry-1)`, capped at [maxOpenRetryDelay].
Duration openRetryBackoff(Duration base, int retry) {
  final scaled = base.inMilliseconds * (1 << (retry - 1).clamp(0, 10));
  final capped = scaled > maxOpenRetryDelay.inMilliseconds
      ? maxOpenRetryDelay.inMilliseconds
      : scaled;
  return Duration(milliseconds: capped);
}

/// Owner defect 2026-11-08: resume sometimes started at 0:00 and then overwrote the bookmark. The
/// position listener re-seeks while playback is far behind the target, throttled so a buffering stall
/// cannot thrash the player.
bool shouldRetryResumeSeek({
  required Duration position,
  required Duration? resumeTarget,
  required Duration sinceLastAttempt,
  required int attempts,
  Duration interval = const Duration(seconds: 2),
}) {
  if (resumeTarget == null) return false;
  if (attempts >= 20) return false;
  if (position + const Duration(seconds: 15) >= resumeTarget) return false;
  return sinceLastAttempt >= interval;
}

class PlaybackService extends StateNotifier<PlaybackState> {
  PlaybackService(
    this._apiClient, {
    MediaPlayer? player,
    SubtitleRenderer? subtitleRenderer,
    this.resumeRetryInterval = const Duration(seconds: 2),
    this.maxResumeAttempts = 20,
    this.retryDelay = const Duration(milliseconds: 1500),
    this.maxOpenRetries = defaultMaxOpenRetries,
    PlaybackProgressReporter? progressReporter,
  })  : _progressReporter = progressReporter,
        super(const PlaybackState()) {
    final defaultPlayer = player ?? MediaKitMediaPlayer();
    _player = defaultPlayer;
    _subtitleRenderer = subtitleRenderer ??
        (defaultPlayer is MediaKitMediaPlayer
            ? MediaKitSubtitleRenderer(defaultPlayer.player)
            : NoOpSubtitleRenderer());
    _listenToPlayer();
    // A running video pauses music; music starting pauses this service (AudioFocus).
    AudioFocus.instance.pauseVideo = () => unawaited(pauseMedia());
  }

  final MediarrApiClient _apiClient;

  /// Overrides where progress is written. Null keeps the standard movie/episode endpoint.
  PlaybackProgressReporter? _progressReporter;

  /// The reporter currently installed by the playback screen (exposed for tests).
  ///
  /// A stale non-null value here is the bug behind the 2026-12-09 episode-progress loss: the
  /// YouTube screen's reporter stayed installed on this shared service and posted episode ids to the
  /// YouTube endpoint, so `PlaybackProgress` never advanced.
  @visibleForTesting
  PlaybackProgressReporter? get progressReporterForTesting => _progressReporter;

  /// Decoder watchdog (owner report 2026-11-21): this TV decodes with
  /// `mediacodec-copy`, but after a while mpv can silently fall back to software
  /// (`hwdec-current=no`), which drops the video to a few frames per second while audio and
  /// subtitles stay correct. The owner's own workaround — rewind ten seconds or pause for
  /// fifteen — re-opens the decoder and restores hardware decode. The watchdog automates
  /// exactly that: watch hwdec-current while playing, and when it degrades, seek back ten
  /// seconds (which re-inits the decoder) at most once a minute.
  Timer? _decoderWatchdogTimer;
  Timer? _sessionKeepAliveTimer;
  bool _disposed = false;
  String? _decoderBaseline;
  DateTime? _lastDecoderHealAt;

  set progressReporter(PlaybackProgressReporter? reporter) {
    _progressReporter = reporter;
  }

  /// Delay before automatically retrying a failed stream open.
  final Duration retryDelay;

  /// How many times a failed open is retried before the error is shown.
  ///
  /// Measured 2026-11-07: the server's event loop stalls (node-cron reported
  /// missed executions at the same minute) and a sleeping 4 TB drive makes the
  /// first byte take >3 s, so libmpv reported "Failed to open" for files that
  /// serve HTTP 206 a second later. A silent retry turns that into a normal
  /// start instead of an error the viewer has to dismiss.
  ///
  /// Raised from 2 to 6 with exponential backoff on 2026-11-26: the TV logged
  /// "player error: Failed to open ..." three times (22:29:02/09/16) while the
  /// engine's loop was stalled up to 31 s by overlapping maintenance sweeps, and
  /// gave up after ~25 s. A stalled engine usually clears within a minute, so
  /// the budget now spans ~1 minute instead of 3 seconds.
  final int maxOpenRetries;

  /// The parameters of the in-flight play, kept so a failed open can retry.
  Map<String, dynamic>? _lastPlayRequest;
  int _openRetries = 0;

  /// AV1 / unsupported-profile fallback: when libmpv reports "Could not open codec." the decoder
  /// switch is moved to software (dav1d) once and the existing retry ladder reopens the stream.
  bool _softwareDecodeFallback = false;
  Timer? _openRetryTimer;

  late final MediaPlayer _player;
  late final SubtitleRenderer _subtitleRenderer;
  Timer? _progressReportTimer;
  Duration? _resumeTarget;
  DateTime? _playStartedAt;
  Duration? _pendingResumeTarget;
  final Duration resumeRetryInterval;
  final int maxResumeAttempts;
  DateTime? _lastResumeAttemptAt;
  int _resumeAttempts = 0;
  String? _lastResumeSeekError;
  Timer? _overlayHideTimer;
  Timer? _subtitleToastTimer;
  Timer? _seekToastTimer;

  /// Returns the underlying `media_kit` `Player` if this service was
  /// constructed with a `MediaKitMediaPlayer`. The playback screen uses
  /// this to attach a `VideoController` to the same instance.
  ///
  /// Throws when the service was constructed with a custom [MediaPlayer]
  /// (e.g. tests injecting a `FakeMediaPlayer`). Callers that need to
  /// attach a `VideoController` must do so on the production path.
  Player get player {
    final mp = _player;
    if (mp is MediaKitMediaPlayer) return mp.player;
    throw StateError(
      'PlaybackService was not constructed with MediaKitMediaPlayer; '
      'cannot expose a media_kit Player.',
    );
  }

  Future<void>? _pendingPlay;
  String? _pendingPlayKey;

  /// Start playing a media item.
  ///
  /// Duplicate starts for the same item (the TV can deliver two selects, and a rebuild can mount the
  /// screen twice) are collapsed into the in-flight call. Two overlapping `open(start:)` calls made
  /// mpv drop the resume offset and start at 0 (device, 2026-11-09).
  Future<void> play({
    required String streamUrl,
    required String title,
    required int mediaId,
    required String mediaType,
    Duration resumeFrom = Duration.zero,
    List<ExternalSubtitleSource> externalSubtitles = const [],
  }) {
    final key = '$mediaId|$mediaType|$streamUrl|${resumeFrom.inSeconds}';
    final pending = _pendingPlay;
    if (pending != null && _pendingPlayKey == key) return pending;
    _pendingPlayKey = key;
    final run = _performPlay(
      streamUrl: streamUrl,
      title: title,
      mediaId: mediaId,
      mediaType: mediaType,
      resumeFrom: resumeFrom,
      externalSubtitles: externalSubtitles,
    ).whenComplete(() {
      _pendingPlay = null;
      _pendingPlayKey = null;
    });
    _pendingPlay = run;
    return run;
  }

  Future<void> _performPlay({
    required String streamUrl,
    required String title,
    required int mediaId,
    required String mediaType,
    Duration resumeFrom = Duration.zero,
    List<ExternalSubtitleSource> externalSubtitles = const [],
  }) async {
    // Exclusive audio: starting a video silences music (owner report 2026-11-22 — both
    // mpv instances were playing at once because nothing owned focus).
    AudioFocus.instance.takeForVideo();
    final startPosition = normalizeResumeOffset(resumeFrom);
    _openRetryTimer?.cancel();
    // A fresh user-initiated play resets the retry budget; a retry of the same
    // request re-enters play() with the budget intact.
    if (!_isRetryingOpen) _openRetries = 0;
    _lastPlayRequest = {
      'streamUrl': streamUrl,
      'title': title,
      'mediaId': mediaId,
      'mediaType': mediaType,
      'resumeFrom': startPosition,
      'externalSubtitles': externalSubtitles,
    };

    _resumeTarget = startPosition > const Duration(seconds: 30) ? startPosition : null;
    _pendingResumeTarget = startPosition > const Duration(seconds: 30) ? startPosition : null;
    _resumeAttempts = 0;
    _lastResumeAttemptAt = null;
    _playStartedAt = DateTime.now();

    // Per-media reset of subtitle timing nudge (FR-7).
    await _subtitleRenderer.setDelay(Duration.zero);
    _subtitleToastTimer?.cancel();
    _seekToastTimer?.cancel();

    state = state.copyWith(
      status: PlaybackStatus.loading,
      mediaTitle: title,
      mediaId: mediaId,
      mediaType: mediaType,
      position: startPosition,
      duration: Duration.zero,
      error: null,
      audioTracks: const [],
      subtitleTracks: const [],
      clearSelectedAudioIndex: true,
      clearSelectedSubtitleIndex: true,
      subtitleDelay: Duration.zero,
      clearSubtitleDelayToast: true,
      clearSeekToast: true,
    );

    try {
      // FR-7: resume must be applied by the player's load path. Opening and
      // then seeking loses the seek, because mpv resets the position when the
      // file finishes loading (device-measured 2026-11-07: a 10:00 resume
      // restarted from the 0:00 opening card).
      if (!_isRetryingOpen && _softwareDecodeFallback) {
        _softwareDecodeFallback = false;
        await _player.setHardwareDecoding(true);
      }
      await _player.open(streamUrl, startAt: startPosition);
      await _subtitleRenderer.setFontSize(defaultSubtitleFontSize);
      await _player.attachExternalSubtitles(externalSubtitles);
      if (startPosition > Duration.zero) {
        unawaited(_enforceResume(startPosition));
      }
      _startProgressReporting();
      _startOverlayTimer();
    } catch (e, stack) {
      state = state.copyWith(
        status: PlaybackStatus.error,
        error: e.toString(),
      );
      _reportFailure('playback open failed: $e', stack, {
        'stage': 'open',
        'streamUrl': streamUrl,
        'mediaId': mediaId,
        'mediaType': mediaType,
        'resumeFrom': startPosition.inSeconds,
      });
    }
  }

  /// Ship a playback failure to the server (owner requirement 2026-11-07).
  void _reportFailure(
    String message,
    StackTrace stack,
    Map<String, dynamic> context,
  ) {
    unawaited(_apiClient.reportClientError(
      message: message,
      stack: stack.toString(),
      severity: 'playback',
      route: '/playback',
      context: context,
    ).catchError((_) {}));
  }

  /// Applies the resume position once the media has actually loaded.
  ///
  /// `Media.start` is set by media_kit in mpv's `on_load` hook, but on the
  /// Android box it did not move playback (measured 2026-11-07: a 10:00 resume
  /// still began at 0:00). This waits for the first real duration report — the
  /// load signal — then seeks and re-checks, so a dropped seek cannot silently
  /// restart the episode.
  Future<void> _enforceResume(Duration target) async {
    const timeout = Duration(seconds: 20);
    const tolerance = Duration(seconds: 8);

    // Bind the enforcement to the play session that started it: a screen that leaves runs
    // `resetForNewPlayback()` (mediaId/duration cleared), and the wait for the load signal can
    // outlive it. Seeking the dead player and reporting a failure afterwards produced a false
    // "resume seek did not take effect" on APK 154 (triage 2026-11-27: mediaId null, duration 0).
    final sessionMediaId = state.mediaId;
    // `mounted` also guards the dispose race: the load wait can outlive the service (teardown,
    // hot restart) and touching `state` afterwards throws.
    bool sameSession() => mounted && sessionMediaId != null && state.mediaId == sessionMediaId;

    // The duration stream is a broadcast that emits once. By the time `open()`
    // returns the load signal may already have passed, so read the current
    // state first and only wait when it is still unknown.
    var loaded = state.duration;
    if (loaded == Duration.zero) {
      try {
        loaded = await _player.duration
            .firstWhere(
              (value) => value > Duration.zero,
              orElse: () => Duration.zero,
            )
            .timeout(timeout, onTimeout: () => Duration.zero);
      } catch (_) {
        return; // The player was stopped/disposed before it ever loaded.
      }
    }
    if (!mounted || loaded == Duration.zero || !sameSession()) return;

    for (var attempt = 0; attempt < 3; attempt++) {
      if (!sameSession()) return;
      await _player.seek(target);
      // Give mpv a moment to land, then verify the position actually moved.
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (!sameSession()) return; // disposed or replaced while the seek landed
      final current = state.position;
      if (current + tolerance >= target) return;
    }
    if (!sameSession()) return;
    _reportResumeFailure(target, state.position, 'enforceResume');
  }

  /// One diagnostic record per play when the player refuses to move to the stored resume point.
  /// Without it a failed resume only shows up as the viewer starting from the beginning.
  void _reportResumeFailure(Duration target, Duration actual, String stage) {
    _reportFailure(
      'resume seek did not take effect ($stage)',
      StackTrace.current,
      {
        'targetSeconds': target.inSeconds,
        'actualSeconds': actual.inSeconds,
        'durationSeconds': state.duration.inSeconds,
        'mediaId': state.mediaId,
        'mediaType': state.mediaType,
        'attempts': _resumeAttempts,
        'seekError': _lastResumeSeekError,
      },
    );
  }

  /// Toggle play/pause.
  Future<void> togglePlayPause() async {
    _touchOverlay();
    await _player.playOrPause();
    if (state.status == PlaybackStatus.paused) await _reportProgress();
  }

  /// Start playback from a dedicated remote media Play key.
  Future<void> playMedia() async {
    _touchOverlay();
    await _player.play();
  }

  /// Pause playback from a dedicated remote media Pause key.
  Future<void> pauseMedia() async {
    _touchOverlay();
    await _player.pause();
    if (state.status == PlaybackStatus.paused) await _reportProgress();
  }

  /// Seek to a specific position.
  Future<void> seekTo(Duration position) async {
    _touchOverlay();
    await _player.seek(position);
    state = state.copyWith(position: position);
    // Persist the new place immediately: if the viewer seeks and then pauses,
    // the periodic beacon no longer carries a paused position.
    if (state.status != PlaybackStatus.playing) await _reportProgress();
  }

  /// Seek relative to current position.
  Future<void> seekRelative(Duration offset) async {
    final target = state.position + offset;
    // Duration is unknown (zero) until the stream loads; clamping to it would swallow a seek
    // entirely, which is what made remote seeks move 0 seconds in the first tests.
    final upper = state.duration > Duration.zero ? state.duration : null;
    final clamped = target < Duration.zero
        ? Duration.zero
        : (upper != null && target > upper ? upper : target);
    await seekTo(clamped);
  }

  /// Stop playback and report final position.
  ///
  /// Phase 4b+ follow-up: stop() must NOT close the underlying media_kit
  /// stream surface so a subsequent [play] reopens cleanly without the
  /// "playback breaks after one exit" regression. We report progress, hide
  /// the overlay, and reset the state machine so a second play() starts
  /// from a clean slate.
  Future<void> stop() async {
    // A screen that is leaving may run its stop after the provider was
    // disposed (widget tests, hot restart). Never touch a dead notifier.
    if (!mounted) return;
    _openRetryTimer?.cancel();
    _openRetries = 0;
    _progressReportTimer?.cancel();
    _overlayHideTimer?.cancel();
    _subtitleToastTimer?.cancel();
    _seekToastTimer?.cancel();
    _pendingResumeTarget = null;
    _resumeTarget = null;

    // Stop the native player FIRST: a screen that is leaving must never keep a
    // newly opened stream alive while it awaits a network write. On the
    // Android box a fast "play A, back, play B" left B black because A's
    // dispose ran `stop()` after B's `open()` (Kimi K3.1 audit 2026-11-07).
    try {
      await _player.stop();
    } catch (_) {}

    // Report final position best-effort, after the player is quiet.
    try {
      await _reportProgress();
    } catch (_) {}

    if (!mounted) return;
    state = const PlaybackState(overlayVisible: false);
  }

  bool _isRetryingOpen = false;

  /// Retries the current stream once or twice before surfacing the error.
  /// Exponential backoff for a stream that failed to open: 1.5 s, 3 s, 6 s, 12 s, then capped at
  /// 15 s. Long enough to ride out an engine stall without making a genuinely dead URL hang for
  /// minutes.
  Duration _openRetryBackoff() => openRetryBackoff(retryDelay, _openRetries);

  void _scheduleOpenRetry() {
    if (_openRetries >= maxOpenRetries) return;
    final request = _lastPlayRequest;
    if (request == null) return;
    _openRetries += 1;
    _openRetryTimer?.cancel();
    _openRetryTimer = Timer(_openRetryBackoff(), () async {
      if (!mounted) return;
      _isRetryingOpen = true;
      try {
        await play(
          streamUrl: request['streamUrl'] as String,
          title: request['title'] as String,
          mediaId: request['mediaId'] as int,
          mediaType: request['mediaType'] as String,
          resumeFrom: request['resumeFrom'] as Duration,
          externalSubtitles:
              (request['externalSubtitles'] as List).cast<ExternalSubtitleSource>(),
        );
      } finally {
        _isRetryingOpen = false;
      }
    });
  }

  /// Playback session ownership.
  ///
  /// The service is app-wide, so a leaving screen must not tear down a stream
  /// another screen has already started. Each [PlaybackScreen] owns one
  /// session; only the owner may stop it.
  int _nextSessionId = 0;
  int? _activeSessionId;

  int beginSession() {
    _activeSessionId = ++_nextSessionId;
    return _activeSessionId!;
  }

  /// Stops playback only when [sessionId] still owns it.
  Future<void> endSession(int sessionId) async {
    if (!mounted) return;
    if (_activeSessionId != sessionId) return;
    _activeSessionId = null;
    await stop();
  }

  /// Reset transient playback state to a clean slate before opening a new
  /// stream. Used by [PlaybackScreen] before each `play()` call so a
  /// play → exit → play sequence starts from a known-good state (status
  /// loading, no stale tracks, overlay hidden, subtitle reset to 0).
  void resetForNewPlayback() {
    _openRetryTimer?.cancel();
    _openRetries = 0;
    if (_softwareDecodeFallback) {
      _softwareDecodeFallback = false;
      unawaited(_player.setHardwareDecoding(true));
    }
    _progressReportTimer?.cancel();
    _overlayHideTimer?.cancel();
    _subtitleToastTimer?.cancel();
    state = const PlaybackState(overlayVisible: false);
  }

  /// Show the overlay and restart the auto-hide timer.
  /// Seeks without opening the overlay, and shows a transient label so the viewer can see how far
  /// the press moved. Repeated presses are accelerated by the caller (see PlaybackScreen).
  Future<void> seekWithFeedback(Duration offset) async {
    await seekRelative(offset);
    final delta = offset.inSeconds >= 0 ? '+${offset.inSeconds}s' : '${offset.inSeconds}s';
    // Show where the seek landed, not just how far it moved (2026-12-19): with the HUD hidden the
    // toast is the only feedback, and "+30s" alone left the viewer guessing the new position.
    final label = '$delta · ${formatPlaybackClock(state.position)}';
    state = state.copyWith(seekToast: label);
    _seekToastTimer?.cancel();
    _seekToastTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) state = state.copyWith(clearSeekToast: true);
    });
  }

  void showOverlay() {
    state = state.copyWith(overlayVisible: true);
    _startOverlayTimer();
  }

  /// Hide the overlay without affecting playback.
  void hideOverlay() {
    _overlayHideTimer?.cancel();
    if (state.overlayVisible) {
      state = state.copyWith(overlayVisible: false);
    }
  }

  /// Toggle overlay visibility.
  void toggleOverlay() {
    if (state.overlayVisible) {
      hideOverlay();
    } else {
      showOverlay();
    }
  }

  /// Select a subtitle track by index (`null` to disable).
  ///
  /// Manual picker hook. The default selection happens silently in
  /// [_onTracks] when tracks arrive.
  void selectSubtitle(int? index) {
    final tracks = state.subtitleTracks;
    if (index != null && index < tracks.length) {
      state = state.copyWith(selectedSubtitleIndex: index);
      _player.setSubtitleTrack(tracks[index].id);
    } else {
      state = state.copyWith(clearSelectedSubtitleIndex: true);
      _player.setSubtitleTrack(null);
    }
  }

  /// Select an audio track by index. `null` falls back to the player's
  /// default selection.
  void selectAudio(int? index) {
    final tracks = state.audioTracks;
    if (index != null && index < tracks.length) {
      state = state.copyWith(selectedAudioIndex: index);
      _player.setAudioTrack(tracks[index].id);
    } else {
      state = state.copyWith(clearSelectedAudioIndex: true);
      _player.setAudioTrack(null);
    }
  }

  /// Shift the subtitle timing by [step] (FR-7).
  ///
  /// Steps are clamped to a sane Kodi-style range (±60s) to prevent runaway
  /// accumulation from accidental double-taps. The toast label is set and
  /// cleared automatically after a short interval.
  Future<void> nudgeSubtitleDelay(Duration step) async {
    _touchOverlay();
    final next = state.subtitleDelay + step;
    final clamped = next < const Duration(seconds: -60)
        ? const Duration(seconds: -60)
        : (next > const Duration(seconds: 60)
            ? const Duration(seconds: 60)
            : next);
    state = state.copyWith(
      subtitleDelay: clamped,
      subtitleDelayToast: SubtitleDelay.format(clamped),
    );
    await _subtitleRenderer.setDelay(clamped);
    _startSubtitleToastTimer();
  }

  /// Reset the subtitle timing offset back to 0 (FR-7).
  Future<void> resetSubtitleDelay() async {
    _touchOverlay();
    state = state.copyWith(
      subtitleDelay: Duration.zero,
      clearSubtitleDelayToast: true,
    );
    await _subtitleRenderer.setDelay(Duration.zero);
  }

  void _listenToPlayer() {
    _player.status.listen((status) {
      switch (status) {
        case MediaPlayerStatus.playing:
          state = state.copyWith(status: PlaybackStatus.playing);
          _startDecoderWatchdog();
          _signalPlaybackSession('playing');
          break;
        case MediaPlayerStatus.paused:
          if (state.status == PlaybackStatus.playing) {
            state = state.copyWith(status: PlaybackStatus.paused);
            // Paused means the USB volume is free again: tell the engine it may resume
            // downloads and transcoding (owner request 2026-11-21).
            _signalPlaybackSession('paused');
          }
          break;
        case MediaPlayerStatus.buffering:
          state = state.copyWith(status: PlaybackStatus.buffering);
          break;
        case MediaPlayerStatus.completed:
          state = state.copyWith(status: PlaybackStatus.completed);
          _progressReportTimer?.cancel();
          break;
        case MediaPlayerStatus.opening:
        case MediaPlayerStatus.idle:
          // No-op for the state.
          break;
      }
    });

    _player.position.listen((position) {
      state = state.copyWith(position: position);
      unawaited(_maybeRetryResume(position));
    });

    _player.duration.listen((duration) {
      state = state.copyWith(duration: duration);
    });

    _player.errors.listen((error) {
      // An open failure is auto-retried before the viewer is shown an error (2026-12-19): keep the
      // buffering overlay up while retries remain and enter the error state only when the budget
      // is spent. Setting status=error on every attempt made the error screen and the buffering
      // overlay alternate while the retries ran in the background.
      final willRetry = _openRetries < maxOpenRetries && _lastPlayRequest != null;
      state = state.copyWith(
        status: willRetry ? PlaybackStatus.buffering : PlaybackStatus.error,
        error: willRetry ? null : error,
      );
      _reportFailure('player error: $error', StackTrace.current, {
        'stage': 'player',
        'mediaId': state.mediaId,
        'mediaType': state.mediaType,
        'position': state.position.inSeconds,
        'duration': state.duration.inSeconds,
        'attempt': _openRetries,
      });
      if (error.toLowerCase().contains('could not open codec') && !_softwareDecodeFallback) {
        _softwareDecodeFallback = true;
        unawaited(_player.setHardwareDecoding(false));
      }
      if (willRetry) _scheduleOpenRetry();
    });

    _player.tracks.listen(_onTracks);
  }

  void _onTracks(MediaTrackLists lists) {
    final audioIndex = selectDefaultAudioTrackIndex(lists.audio);
    final subtitleIndex = selectDefaultSubtitleTrackIndex(lists.subtitle);

    state = state.copyWith(
      audioTracks: lists.audio,
      subtitleTracks: lists.subtitle,
      selectedAudioIndex: audioIndex,
      selectedSubtitleIndex: subtitleIndex,
    );

    if (audioIndex != null) {
      _player.setAudioTrack(lists.audio[audioIndex].id);
    }
    if (subtitleIndex != null) {
      _player.setSubtitleTrack(lists.subtitle[subtitleIndex].id);
    } else {
      // No Chinese Simplified subtitle → explicitly disable subtitles so the
      // player doesn't fall back to a non-zho track silently.
      _player.setSubtitleTrack(null);
    }
  }

  /// Tells the server whether this client is playing (engine throttles heavy jobs).
  ///
  /// Sent on every transition plus a 20 s keep-alive while playing, so the registry's TTL
  /// stays fresh without relying on progress beacons.
  void _signalPlaybackSession(String state, {bool stop = false}) {
    final mediaId = this.state.mediaId;
    if (mediaId == null) return;
    final mediaType = this.state.mediaType;
    if (mediaType == null) return;
    _sessionKeepAliveTimer?.cancel();
    unawaited(_apiClient.reportPlaybackSession(
      type: mediaType,
      mediaId: mediaId,
      state: state,
      stop: stop,
    ));
    if (!stop && state == 'playing') {
      _sessionKeepAliveTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        if (this.state.status == PlaybackStatus.playing && this.state.mediaId != null) {
          unawaited(_apiClient.reportPlaybackSession(
            type: this.state.mediaType!,
            mediaId: this.state.mediaId!,
            state: 'playing',
          ));
        }
      });
    }
  }

  void _startDecoderWatchdog() {
    _decoderWatchdogTimer?.cancel();
    _decoderBaseline = null;
    _decoderWatchdogTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      unawaited(checkDecoderHealth());
    });
  }

  /// One watchdog tick. Public so tests can drive it without waiting 15 seconds.
  ///
  /// Returns true when it healed (seeked back), false otherwise.
  Future<bool> checkDecoderHealth() async {
    if (state.status != PlaybackStatus.playing) return false;
    final current = await _player.hardwareDecoder();
    if (current == null) return false;
    final decoder = current.trim();
    if (decoder.isEmpty) return false;
    // Baseline: the decoder the session started with, once hardware is confirmed.
    if (_decoderBaseline == null) {
      if (decoder != 'no') _decoderBaseline = decoder;
      return false;
    }
    final degraded = decoder == 'no';
    if (!degraded) return false;
    final now = DateTime.now();
    if (_lastDecoderHealAt != null &&
        now.difference(_lastDecoderHealAt!) < const Duration(seconds: 60)) {
      return false;
    }
    _lastDecoderHealAt = now;
    // Rewind ten seconds: this re-opens the decoder the same way the owner's manual
    // rewind did, and it is the smallest interruption that restores playback.
    final target = state.position - const Duration(seconds: 10);
    final clamped = target < Duration.zero ? Duration.zero : target;
    _reportFailure(
      'decoder fell back to software; re-initialising at $clamped',
      StackTrace.current,
      {
        'stage': 'decoder-watchdog',
        'baseline': _decoderBaseline,
        'current': decoder,
        'position': state.position.inSeconds,
      },
    );
    await seekTo(clamped);
    return true;
  }

  void _startProgressReporting() {
    _progressReportTimer?.cancel();
    _progressReportTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _reportProgressIfPlaying(),
    );
  }

  /// Beacon only while the position is actually moving.
  ///
  /// The timer used to fire every 10 s regardless of play state, so a paused
  /// player kept reporting a frozen position forever — measured on the device,
  /// the owner left it paused for 7.5 hours and the server saw a "live" session
  /// the whole time (it used to defer library scans on that basis; a fresh
  /// position still has to be written once on pause, seek and stop, which is
  /// what those paths do explicitly).
  void _reportProgressIfPlaying() {
    if (state.status != PlaybackStatus.playing) return;
    _reportProgress();
  }

  Future<void> _maybeRetryResume(Duration position) async {
    final target = _pendingResumeTarget;
    if (target == null) return;
    // mpv/media_kit silently drop seeks issued while the stream is still loading; the device defect
    // (episodes starting at 0:00 despite startAt) matches a budget spent on a buffering player. Only
    // spend attempts once playback is actually running and the duration is known.
    if (state.status != PlaybackStatus.playing || state.duration <= const Duration(seconds: 30)) {
      return;
    }
    if (position + const Duration(seconds: 15) >= target) {
      // The seek (or the player's own start offset) landed.
      _pendingResumeTarget = null;
      _resumeTarget = null;
      return;
    }
    if (_resumeAttempts >= maxResumeAttempts) {
      _pendingResumeTarget = null;
      _reportResumeFailure(target, position, 'retryExhausted');
      return;
    }
    final last = _lastResumeAttemptAt;
    final sinceLast = last == null ? const Duration(days: 1) : DateTime.now().difference(last);
    if (!shouldRetryResumeSeek(position: position, resumeTarget: target, sinceLastAttempt: sinceLast, attempts: _resumeAttempts, interval: resumeRetryInterval)) {
      return;
    }
    _resumeAttempts += 1;
    _lastResumeAttemptAt = DateTime.now();
    try {
      await _player.seek(target);
    } catch (error) {
      // Keep the pending target; the next tick retries. Remember the first error so the exhaustion
      // record explains the real cause instead of only the position mismatch.
      _lastResumeSeekError ??= error.toString();
    }
  }

  Future<void> _reportProgress() async {
    final id = state.mediaId;
    final type = state.mediaType;
    if (id == null || type == null) return;
    // Never write progress while the stream is still opening: the position is
    // not real yet, and writing it would clobber the stored resume point (this
    // is how a failed resume turned a 10:00 bookmark into 0:32 on 2026-11-07).
    if (state.status == PlaybackStatus.loading) return;
    if (state.position == Duration.zero && state.duration == Duration.zero) {
      return;
    }
    if (shouldSkipProgressReport(
      position: state.position,
      resumeTarget: _resumeTarget,
      sincePlayStart: DateTime.now().difference(_playStartedAt ?? DateTime.now()),
    )) {
      return;
    }
    // The resume seek has landed (or the grace window passed); stop guarding.
    _resumeTarget = null;

    final override = _progressReporter;
    if (override != null) {
      try {
        await override(
          mediaId: id,
          type: type,
          positionSeconds: state.position.inSeconds,
          durationSeconds: state.duration.inSeconds,
        );
      } catch (_) {
        // Best-effort, same contract as the default path.
      }
      return;
    }

    try {
      await _apiClient.reportPlaybackProgress(
        mediaId: id,
        type: type,
        positionSeconds: state.position.inSeconds,
        durationSeconds: state.duration.inSeconds,
      );
    } catch (_) {
      // Best-effort — don't interrupt playback for sync failures
    }
  }

  void _startOverlayTimer() {
    _overlayHideTimer?.cancel();
    _overlayHideTimer = Timer(const Duration(seconds: 5), () {
      if (!state.overlayVisible) return;
      // Hide only while the video is actually running. A paused or buffering
      // screen with no controls looks frozen and the viewer cannot resume
      // without guessing (owner + 10-foot UX review 2026-11-07). The earlier
      // one-shot `playing` guard was different: it never re-armed, so the
      // overlay stayed up after a blip. This re-checks per tick and the next
      // input re-arms the window.
      if (state.status == PlaybackStatus.playing) {
        state = state.copyWith(overlayVisible: false);
      } else {
        // One-shot timers made the HUD stick forever when the 5 s mark fell during the startup
        // resume/buffer (owner report 2026-11-08: "the HUD never disappears on its own"). Re-arm so
        // it hides as soon as playback is actually running.
        _startOverlayTimer();
      }
    });
  }

  /// FR-7: every transport input restarts the auto-hide window.
  void _touchOverlay() => _startOverlayTimer();

  void _startSubtitleToastTimer() {
    _subtitleToastTimer?.cancel();
    _subtitleToastTimer = Timer(const Duration(seconds: 2), () {
      state = state.copyWith(clearSubtitleDelayToast: true);
    });
  }

  @override
  void dispose() {
    // Idempotent: the route can dispose the service while a test/tearDown does too, and
    // the closing-signal path reads `state`, which throws after the notifier is disposed.
    if (_disposed) return;
    _disposed = true;
    _progressReportTimer?.cancel();
    _overlayHideTimer?.cancel();
    _subtitleToastTimer?.cancel();
    _decoderWatchdogTimer?.cancel();
    _sessionKeepAliveTimer?.cancel();
    // Tell the engine this client stopped watching before the notifier is gone, so heavy
    // jobs resume immediately instead of waiting for the registry TTL.
    final closingMediaId = state.mediaId;
    final closingType = state.mediaType;
    if (closingMediaId != null && closingType != null) {
      unawaited(_apiClient.reportPlaybackSession(
        type: closingType,
        mediaId: closingMediaId,
        state: 'paused',
        stop: true,
      ));
    }
    _player.dispose();
    super.dispose();
  }
}

/// Provider for the playback service.
final playbackServiceProvider =
    StateNotifierProvider<PlaybackService, PlaybackState>((ref) {
  final apiClient = ref.read(apiClientProvider.notifier);
  return PlaybackService(apiClient);
});
