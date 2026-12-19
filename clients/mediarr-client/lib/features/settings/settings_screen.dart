import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../library/wanted_missing_screen.dart';
import '../activity/downloads_activity_screen.dart';
import 'download_playback_settings_screen.dart';
import 'system_screen.dart';
import 'subtitle_settings_screen.dart';
import '../../features/playback/playback_queue.dart';
import '../../shared/services/api_client.dart';
import '../../shared/utils/async_value_ext.dart';

/// Build identifier shown on the Settings screen.
const String _kExplicitClientVersion =
    String.fromEnvironment('MEDIARR_CLIENT_VERSION');

/// Human-readable build identity for the settings screen.
///
/// This used to print "dev" on every release build because the dart-define it
/// read is never passed. It now falls back to the build name/number the Flutter
/// tool always provides, so support can ask "which build are you on?" and get a
/// truthful answer (device capture 2026-11-08 showed "dev" on 1.2.9).
String get kMediarrClientVersion {
  if (_kExplicitClientVersion.isNotEmpty) return _kExplicitClientVersion;
  const buildName = String.fromEnvironment('FLUTTER_BUILD_NAME');
  const buildNumber = int.fromEnvironment('FLUTTER_BUILD_NUMBER', defaultValue: 0);
  if (buildName.isNotEmpty && buildNumber > 0) return '$buildName ($buildNumber)';
  if (buildName.isNotEmpty) return buildName;
  if (buildNumber > 0) return 'build $buildNumber';
  return 'dev';
}

/// Minimal settings surface (owner mockup 2026-09-24, FR-6).
///
/// Shows the connected server, a `Change server` action that routes to
/// Discovery (`?switch=1`), and the client build version. The old rail
/// `Server` affordance moved here.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clientState = ref.watch(apiClientProvider);
    final server = clientState.baseUrl ?? 'Not connected';
    final autoplay = ref.watch(autoplayNextEpisodeProvider).dataOrNull;

    final statusLabel = switch (clientState.status) {
      ConnectionStatus.connected => 'Connected',
      ConnectionStatus.error => 'Unreachable',
      ConnectionStatus.connecting => 'Connecting…',
      ConnectionStatus.disconnected => 'Not connected',
    };
    final statusColor = switch (clientState.status) {
      ConnectionStatus.connected => MediarrColors.statusSuccess,
      ConnectionStatus.error => MediarrColors.statusError,
      _ => MediarrColors.textSecondary,
    };

    // Sections + one max-width column: three loose controls floating in ~85 %
    // blank space, with two competing autofocus rows, read as an unfinished
    // screen (UI review 2026-12-17).
    return NetflixScaffold(
      child: Container(
        color: MediarrColors.surfaceBase,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
          children: [
            const Text(
              'Settings',
              style: TextStyle(
                color: MediarrColors.textPrimary,
                fontSize: 28,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _SettingsSectionHeader('Playback'),
                    // FR-3: autoplay is on by default and persisted, so a
                    // viewer can turn it off and have that choice survive a
                    // restart. This is the screen's single autofocus.
                    FocusableAction(
                      autofocus: true,
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () async {
                        final next = !(autoplay ?? true);
                        await setAutoplayNextEpisode(next);
                        ref.invalidate(autoplayNextEpisodeProvider);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 14),
                        decoration: BoxDecoration(
                          color: MediarrColors.surfaceCard,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: MediarrColors.borderSubtle),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.playlist_play,
                                color: MediarrColors.textPrimary, size: 24),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Autoplay next episode',
                                style: TextStyle(
                                  color: MediarrColors.textPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(
                              // Fail closed while the preference is still
                              // loading, so the row never claims "On" for an
                              // unknown value.
                              switch (autoplay) {
                                null => '...',
                                true => 'On',
                                false => 'Off',
                              },
                              style: const TextStyle(
                                color: MediarrColors.accentPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 12),
                            // A real switch, so the row reads as a toggle and
                            // not as another navigation row (UI review round 2,
                            // 2026-12-18). Select on the row still toggles.
                            _SettingsSwitch(value: autoplay),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const _SettingsSectionHeader('Manage'),
                    FocusableAction(
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const WantedMissingScreen(),
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 14),
                        decoration: BoxDecoration(
                          color: MediarrColors.surfaceCard,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: MediarrColors.borderSubtle),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.playlist_add_check,
                                color: MediarrColors.textPrimary, size: 24),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Wanted & missing',
                                style: TextStyle(
                                  color: MediarrColors.textPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Icon(Icons.chevron_right,
                                color: MediarrColors.textSecondary, size: 26),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FocusableAction(
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const DownloadsActivityScreen(),
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 14),
                        decoration: BoxDecoration(
                          color: MediarrColors.surfaceCard,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: MediarrColors.borderSubtle),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.download_outlined,
                                color: MediarrColors.textPrimary, size: 24),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Downloads & activity',
                                style: TextStyle(
                                  color: MediarrColors.textPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Icon(Icons.chevron_right,
                                color: MediarrColors.textSecondary, size: 26),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FocusableAction(
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const SubtitleSettingsScreen(),
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 14),
                        decoration: BoxDecoration(
                          color: MediarrColors.surfaceCard,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: MediarrColors.borderSubtle),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.subtitles_outlined,
                                color: MediarrColors.textPrimary, size: 24),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Subtitles',
                                style: TextStyle(
                                  color: MediarrColors.textPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Icon(Icons.chevron_right,
                                color: MediarrColors.textSecondary, size: 26),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FocusableAction(
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const DownloadPlaybackSettingsScreen(),
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 14),
                        decoration: BoxDecoration(
                          color: MediarrColors.surfaceCard,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: MediarrColors.borderSubtle),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.speed,
                                color: MediarrColors.textPrimary, size: 24),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Downloads & playback',
                                style: TextStyle(
                                  color: MediarrColors.textPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Icon(Icons.chevron_right,
                                color: MediarrColors.textSecondary, size: 26),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FocusableAction(
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const SystemScreen(),
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 14),
                        decoration: BoxDecoration(
                          color: MediarrColors.surfaceCard,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: MediarrColors.borderSubtle),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.dns_outlined,
                                color: MediarrColors.textPrimary, size: 24),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'System',
                                style: TextStyle(
                                  color: MediarrColors.textPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Icon(Icons.chevron_right,
                                color: MediarrColors.textSecondary, size: 26),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const _SettingsSectionHeader('Connection & device'),
                    _SettingsRow(label: 'Server', value: server),
                    const SizedBox(height: 8),
                    _SettingsRow(
                      label: 'Status',
                      value: statusLabel,
                      valueColor: statusColor,
                    ),
                    const SizedBox(height: 12),
                    FocusableAction(
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () =>
                          context.go('${AppRoutes.discovery}?switch=1'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 14),
                        decoration: BoxDecoration(
                          color: MediarrColors.surfaceCard,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: MediarrColors.borderSubtle),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.dns_outlined,
                                color: MediarrColors.textPrimary, size: 24),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Change server',
                                style: TextStyle(
                                  color: MediarrColors.textPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Icon(Icons.chevron_right,
                                color: MediarrColors.textSecondary, size: 26),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    // Dedicated-box escape hatch: opens the Android Home-app
                    // picker so the TV can return to its stock launcher without
                    // ADB.
                    FocusableAction(
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () => _openSystemHomeSettings(context, ref),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 14),
                        decoration: BoxDecoration(
                          color: MediarrColors.surfaceCard,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: MediarrColors.borderSubtle),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.tv,
                                color: MediarrColors.textSecondary, size: 24),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Open Android home app',
                                style: TextStyle(
                                  color: MediarrColors.textPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Icon(Icons.chevron_right,
                                color: MediarrColors.textSecondary, size: 26),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const _SettingsSectionHeader('About'),
                    _SettingsRow(
                      label: 'Client build',
                      value: kMediarrClientVersion,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Decorative on/off switch for a row that owns its own Select action.
///
/// Not focusable on purpose: the row is the focus stop, and the switch only
/// has to make the toggle read as a toggle (UI review round 2, 2026-12-18).
class _SettingsSwitch extends StatelessWidget {
  const _SettingsSwitch({required this.value});

  /// Null while the preference is still loading (fail closed: off, muted thumb).
  final bool? value;

  @override
  Widget build(BuildContext context) {
    final on = value == true;
    return Container(
      key: const Key('settings-autoplay-switch'),
      width: 54,
      height: 30,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: on ? MediarrColors.accentPrimary : MediarrColors.surfaceElevated,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: on ? MediarrColors.accentPrimary : MediarrColors.borderSubtle,
        ),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: value == null
                ? MediarrColors.textMuted.withValues(alpha: 0.6)
                : Colors.white,
          ),
        ),
      ),
    );
  }
}

class _SettingsSectionHeader extends StatelessWidget {
  const _SettingsSectionHeader(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        label.toUpperCase(),
        style: const TextStyle(
          color: MediarrColors.textMuted,
          fontSize: 14,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 200,
          child: Text(
            label,
            style: const TextStyle(
              color: MediarrColors.textSecondary,
              fontSize: 18,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              color: valueColor ?? MediarrColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// Opens Android's "Home app" picker (dedicated-box escape hatch).
///
/// When Mediarr is the launcher a viewer can still return the box to its stock
/// launcher without ADB. Failures are reported, never thrown.
Future<void> _openSystemHomeSettings(
  BuildContext context,
  WidgetRef ref,
) async {
  const channel = MethodChannel('mediarr/system');
  try {
    await channel.invokeMethod<bool>('openHomeSettings');
  } catch (error, stack) {
    unawaited(ref.read(errorReporterProvider).report(
          message: 'openHomeSettings failed: $error',
          stack: stack.toString(),
          severity: 'system',
        ));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Android settings are not available')),
    );
  }
}
