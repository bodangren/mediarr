// System panel on the TV (owner console #5, 2026-12-20): storage for every root + DB + backups,
// health, jobs with an on-demand Run now (confirmed), backups list + Create backup (confirmed),
// and the log viewer. The engine endpoints already returned this data; the TV had no surface.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/settings/log_viewer_screen.dart';
import 'package:mediarr_client/features/settings/system_screen.dart';
import 'package:mediarr_client/shared/models/system_panel.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

const _status = SystemPanelStatus(
  health: SystemHealthInfo(overall: 'ok', checks: [
    SystemHealthCheck(
      type: 'database',
      source: 'SQLite',
      message: 'Database is healthy',
      status: 'ok',
    ),
  ]),
  version: SystemVersionInfo(
    version: '1.0.0',
    branch: 'main',
    commit: 'unknown',
    uptimeSeconds: 3600,
  ),
);

const _storage = SystemStorageSummary(
  roots: [
    StorageRootInfo(
      label: 'Movies',
      path: '/data/Movies',
      exists: true,
      total: 4000000000000,
      free: 100000000000,
      usedPercent: 96,
    ),
    StorageRootInfo(label: 'Music', path: '/data/Music', exists: false),
  ],
  dbPath: '/config/mediarr.db',
  dbSizeBytes: 88752128,
  backupsDir: '/config/backups',
  backupsCount: 72,
  backupsSizeBytes: 6500000000,
);

const _jobs = [
  SchedulerJobInfo(
    id: 'rss-sync',
    taskName: 'rss-sync',
    cronExpression: '*/30 * * * *',
    enabled: true,
    status: 'healthy',
    nextRunAt: '2026-12-20T08:00:00.000Z',
    lastRunAt: '2026-12-20T07:30:00.000Z',
    lastDurationMs: 65,
  ),
  SchedulerJobInfo(
    id: 'subtitle-sync',
    taskName: 'subtitle-sync',
    cronExpression: '12,27,42,57 * * * *',
    enabled: false,
    status: 'disabled',
  ),
];

const _backups = [
  BackupFileInfo(
    id: 'agent_backup_20261220T023051Z.db',
    name: 'agent_backup_20261220T023051Z.db',
    sizeBytes: 88748032,
    created: '2026-12-20T02:30:52.000Z',
    type: 'scheduled',
  ),
];

const _logFiles = [
  LogFileInfo(
    filename: 'mediarr.log',
    sizeBytes: 28488,
    lastModified: '2026-12-20T07:00:00.000Z',
  ),
];

void main() {
  late FakeMediarrApiClient api;

  setUp(() {
    api = FakeMediarrApiClient()
      ..systemPanelStatusReturn = _status
      ..systemStorageReturn = _storage
      ..schedulerJobsReturn = _jobs
      ..backupsReturn = _backups
      ..logFilesReturn = _logFiles
      ..logTextReturn =
          '[2026-12-20T07:00:00.000Z] INFO engine ready\n[2026-12-20T07:01:00.000Z] INFO rss-sync done';
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWith((ref) => api)],
        child: const MaterialApp(home: SystemScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows storage for every root + DB + backups, health, version, jobs and logs',
      (tester) async {
    await pumpScreen(tester);

    expect(find.text('System'), findsOneWidget);
    expect(find.text('STORAGE'), findsOneWidget);
    // Storage: a live root with usage and a missing root.
    expect(find.text('Movies'), findsOneWidget);
    expect(find.text('/data/Movies'), findsOneWidget);
    expect(find.textContaining('96% used'), findsOneWidget);
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('not found'), findsOneWidget);
    // DB + backups summary.
    expect(find.textContaining('89 MB · /config/mediarr.db'), findsOneWidget);
    expect(find.textContaining('72 files'), findsOneWidget);
    // Health + engine version/uptime.
    expect(find.text('All systems OK'), findsOneWidget);
    expect(find.text('SQLite: Database is healthy'), findsOneWidget);
    expect(find.textContaining('1.0.0 · main'), findsOneWidget);
    expect(find.text('1h 0m'), findsOneWidget);
    // Jobs: enabled has Run now, disabled is labelled.
    expect(find.text('rss-sync'), findsOneWidget);
    expect(find.text('Run now'), findsOneWidget);
    expect(find.text('subtitle-sync'), findsOneWidget);
    expect(find.textContaining('disabled'), findsOneWidget);
    // Backups + logs.
    expect(find.text('Create backup'), findsOneWidget);
    expect(find.text('mediarr.log'), findsOneWidget);
  });

  testWidgets('Run now asks first; Cancel/Back does nothing, Run triggers the job',
      (tester) async {
    await pumpScreen(tester);

    await tester.ensureVisible(find.text('rss-sync'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('rss-sync'));
    await tester.pumpAndSettle();
    expect(find.text('Run rss-sync now?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.triggerJobCalls, isEmpty);
    expect(find.text('Run rss-sync now?'), findsNothing);

    // Closing the dialog returns focus to the storage card at the top; scroll back down.
    await tester.ensureVisible(find.text('rss-sync'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('rss-sync'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Run'));
    await tester.pumpAndSettle();
    expect(api.triggerJobCalls, ['rss-sync']);
    expect(find.text('Run requested: rss-sync'), findsOneWidget);
  });

  testWidgets('Create backup asks first; Cancel does nothing, Create calls the API',
      (tester) async {
    await pumpScreen(tester);

    await tester.ensureVisible(find.text('Create backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create backup'));
    await tester.pumpAndSettle();
    expect(find.text('Create a backup now?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.createBackupCalls, 0);

    // Closing the dialog returns focus to the storage card at the top; scroll back down.
    await tester.ensureVisible(find.text('Create backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(api.createBackupCalls, 1);
    expect(find.textContaining('Backup created:'), findsOneWidget);
  });

  testWidgets('opens the log viewer from the LOGS section and goes back', (tester) async {
    await pumpScreen(tester);

    await tester.ensureVisible(find.text('mediarr.log'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('mediarr.log'));
    await tester.pumpAndSettle();

    expect(find.byType(LogViewerScreen), findsOneWidget);
    final viewer = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(viewer.data, contains('INFO engine ready'));
    expect(viewer.data, contains('INFO rss-sync done'));

    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(SystemScreen), findsOneWidget);
  });

  testWidgets('shows an error with Retry and recovers', (tester) async {
    api.systemPanelError = Exception('server unreachable');
    await pumpScreen(tester);

    expect(find.text('Could not load the system panel'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    api.systemPanelError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('All systems OK'), findsOneWidget);
    expect(find.text('Movies'), findsOneWidget);
  });
}
