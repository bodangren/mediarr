/// Models for the TV System panel (owner console #5, 2026-12-19).
///
/// Backed by `GET /api/system/storage` (new), `GET /api/system/status`,
/// `GET /api/scheduler/tasks`, `GET /api/tasks/history`, `GET /api/backups`,
/// `POST /api/backups` and `GET /api/logs/files`.
library;

/// One library root with the filesystem usage of the volume it lives on.
class StorageRootInfo {
  const StorageRootInfo({
    required this.label,
    required this.path,
    required this.exists,
    this.total,
    this.free,
    this.usedPercent,
  });

  final String label;
  final String path;
  final bool exists;
  final int? total;
  final int? free;
  final int? usedPercent;

  factory StorageRootInfo.fromJson(Map<String, dynamic> json) {
    return StorageRootInfo(
      label: json['label'] as String? ?? '',
      path: json['path'] as String? ?? '',
      exists: json['exists'] as bool? ?? false,
      total: (json['total'] as num?)?.toInt(),
      free: (json['free'] as num?)?.toInt(),
      usedPercent: (json['usedPercent'] as num?)?.toInt(),
    );
  }
}

/// `GET /api/system/storage` payload: every root + DB size + backups summary.
class SystemStorageSummary {
  const SystemStorageSummary({
    required this.roots,
    this.dbPath,
    this.dbSizeBytes,
    this.backupsDir,
    this.backupsCount = 0,
    this.backupsSizeBytes = 0,
  });

  final List<StorageRootInfo> roots;
  final String? dbPath;
  final int? dbSizeBytes;
  final String? backupsDir;
  final int backupsCount;
  final int backupsSizeBytes;

  factory SystemStorageSummary.fromJson(Map<String, dynamic> json) {
    final roots = <StorageRootInfo>[];
    final rawRoots = json['roots'];
    if (rawRoots is List) {
      for (final raw in rawRoots) {
        if (raw is Map<String, dynamic>) {
          roots.add(StorageRootInfo.fromJson(raw));
        }
      }
    }
    final db = json['db'];
    final backups = json['backups'];
    return SystemStorageSummary(
      roots: roots,
      dbPath: db is Map ? db['path'] as String? : null,
      dbSizeBytes: db is Map ? (db['sizeBytes'] as num?)?.toInt() : null,
      backupsDir: backups is Map ? backups['dir'] as String? : null,
      backupsCount:
          backups is Map ? (backups['count'] as num?)?.toInt() ?? 0 : 0,
      backupsSizeBytes:
          backups is Map ? (backups['sizeBytes'] as num?)?.toInt() ?? 0 : 0,
    );
  }
}

class SystemHealthCheck {
  const SystemHealthCheck({
    required this.type,
    required this.source,
    required this.message,
    required this.status,
  });

  final String type;
  final String source;
  final String message;
  final String status;

  factory SystemHealthCheck.fromJson(Map<String, dynamic> json) {
    return SystemHealthCheck(
      type: json['type'] as String? ?? '',
      source: json['source'] as String? ?? '',
      message: json['message'] as String? ?? '',
      status: json['status'] as String? ?? 'unknown',
    );
  }
}

class SystemHealthInfo {
  const SystemHealthInfo({required this.overall, required this.checks});

  final String overall;
  final List<SystemHealthCheck> checks;

  factory SystemHealthInfo.fromJson(Map<String, dynamic> json) {
    final checks = <SystemHealthCheck>[];
    final raw = json['checks'];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map<String, dynamic>) {
          checks.add(SystemHealthCheck.fromJson(item));
        }
      }
    }
    return SystemHealthInfo(
      overall: json['overall'] as String? ?? 'unknown',
      checks: checks,
    );
  }
}

/// The engine block of `GET /api/system/status`.
class SystemVersionInfo {
  const SystemVersionInfo({
    required this.version,
    this.branch,
    this.commit,
    this.startTime,
    this.uptimeSeconds = 0,
    this.os,
  });

  final String version;
  final String? branch;
  final String? commit;
  final String? startTime;
  final int uptimeSeconds;
  final String? os;

  factory SystemVersionInfo.fromJson(Map<String, dynamic> json) {
    return SystemVersionInfo(
      version: json['version'] as String? ?? 'unknown',
      branch: json['branch'] as String?,
      commit: json['commit'] as String?,
      startTime: json['startTime'] as String?,
      uptimeSeconds: (json['uptime'] as num?)?.toInt() ?? 0,
      os: json['os'] as String?,
    );
  }
}

/// Parsed `GET /api/system/status` (health + engine version/uptime).
class SystemPanelStatus {
  const SystemPanelStatus({required this.health, required this.version});

  final SystemHealthInfo health;
  final SystemVersionInfo version;

  factory SystemPanelStatus.fromJson(Map<String, dynamic> json) {
    final rawHealth = json['health'];
    final rawSystem = json['system'];
    return SystemPanelStatus(
      health: rawHealth is Map<String, dynamic>
          ? SystemHealthInfo.fromJson(rawHealth)
          : const SystemHealthInfo(overall: 'unknown', checks: []),
      version: rawSystem is Map<String, dynamic>
          ? SystemVersionInfo.fromJson(rawSystem)
          : const SystemVersionInfo(version: 'unknown'),
    );
  }
}

/// One entry of `GET /api/scheduler/tasks`.
class SchedulerJobInfo {
  const SchedulerJobInfo({
    required this.id,
    required this.taskName,
    required this.cronExpression,
    required this.enabled,
    required this.status,
    this.lastRunAt,
    this.lastDurationMs,
    this.nextRunAt,
  });

  final String id;
  final String taskName;
  final String cronExpression;
  final bool enabled;
  final String status;
  final String? lastRunAt;
  final int? lastDurationMs;
  final String? nextRunAt;

  factory SchedulerJobInfo.fromJson(Map<String, dynamic> json) {
    return SchedulerJobInfo(
      id: json['id'] as String? ?? '',
      taskName: json['taskName'] as String? ?? '',
      cronExpression: json['cronExpression'] as String? ?? '',
      enabled: json['enabled'] as bool? ?? false,
      status: json['status'] as String? ?? 'unknown',
      lastRunAt: json['lastRunAt'] as String?,
      lastDurationMs: (json['lastDurationMs'] as num?)?.toInt(),
      nextRunAt: json['nextRunAt'] as String?,
    );
  }
}

/// One entry of `GET /api/tasks/history`.
class TaskHistoryEntry {
  const TaskHistoryEntry({
    required this.id,
    required this.taskName,
    required this.started,
    required this.status,
    this.durationMs,
  });

  final int id;
  final String taskName;
  final String started;
  final String status;
  final int? durationMs;

  factory TaskHistoryEntry.fromJson(Map<String, dynamic> json) {
    return TaskHistoryEntry(
      id: (json['id'] as num?)?.toInt() ?? 0,
      taskName: json['taskName'] as String? ?? '',
      started: json['started'] as String? ?? '',
      status: json['status'] as String? ?? 'unknown',
      durationMs: (json['duration'] as num?)?.toInt(),
    );
  }
}

/// One entry of `GET /api/backups`.
class BackupFileInfo {
  const BackupFileInfo({
    required this.id,
    required this.name,
    required this.sizeBytes,
    required this.created,
    this.type,
  });

  final String id;
  final String name;
  final int sizeBytes;
  final String created;
  final String? type;

  factory BackupFileInfo.fromJson(Map<String, dynamic> json) {
    return BackupFileInfo(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      sizeBytes: (json['size'] as num?)?.toInt() ?? 0,
      created: json['created'] as String? ?? '',
      type: json['type'] as String?,
    );
  }
}

/// One entry of `GET /api/logs/files`.
class LogFileInfo {
  const LogFileInfo({
    required this.filename,
    required this.sizeBytes,
    this.lastModified,
  });

  final String filename;
  final int sizeBytes;
  final String? lastModified;

  factory LogFileInfo.fromJson(Map<String, dynamic> json) {
    return LogFileInfo(
      filename: json['filename'] as String? ?? '',
      sizeBytes: (json['size'] as num?)?.toInt() ?? 0,
      lastModified: json['lastModified'] as String?,
    );
  }
}
