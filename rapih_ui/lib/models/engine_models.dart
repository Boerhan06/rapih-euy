enum FileCategory {
  windowsTemp,
  duplicate,
  largeForgotten,
  oldInstaller,
  emptyFolder,
  appCache,
  devCache,
  runtimeCache,
  documents,
  media,
  archives,
  installers,
  developer,
  miscellaneous;

  static FileCategory fromString(String val) {
    switch (val.replaceAll('_', '').trim().toLowerCase()) {
      case 'windowstemp':
        return FileCategory.windowsTemp;
      case 'duplicate':
        return FileCategory.duplicate;
      case 'largeforgotten':
        return FileCategory.largeForgotten;
      case 'oldinstaller':
        return FileCategory.oldInstaller;
      case 'emptyfolder':
        return FileCategory.emptyFolder;
      case 'appcache':
        return FileCategory.appCache;
      case 'devcache':
        return FileCategory.devCache;
      case 'runtimecache':
        return FileCategory.runtimeCache;
      case 'documents':
        return FileCategory.documents;
      case 'media':
        return FileCategory.media;
      case 'archives':
        return FileCategory.archives;
      case 'installers':
        return FileCategory.installers;
      case 'developer':
        return FileCategory.developer;
      default:
        return FileCategory.miscellaneous;
    }
  }

  String get label => categoryLabel(this);
}

/// Returns the Indonesian display label matching the Rust engine contract.
String categoryLabel(FileCategory c) {
  switch (c) {
    case FileCategory.windowsTemp:
      return 'Temp';
    case FileCategory.duplicate:
      return 'Duplikat';
    case FileCategory.largeForgotten:
      return 'File Besar';
    case FileCategory.oldInstaller:
      return 'Installer Lama';
    case FileCategory.emptyFolder:
      return 'Folder Kosong';
    case FileCategory.appCache:
      return 'Cache App';
    case FileCategory.devCache:
      return 'Cache Dev';
    case FileCategory.runtimeCache:
      return 'Runtime AI';
    case FileCategory.documents:
      return 'Dokumen';
    case FileCategory.media:
      return 'Media';
    case FileCategory.archives:
      return 'Arsip';
    case FileCategory.installers:
      return 'Installer';
    case FileCategory.developer:
      return 'Developer';
    case FileCategory.miscellaneous:
      return 'Lainnya';
  }
}

/// Formats raw byte counts consistently with the Rust engine's binary units.
String formatBytes(int bytes) {
  const double kb = 1024.0;
  const double mb = kb * 1024.0;
  const double gb = mb * 1024.0;
  const double tb = gb * 1024.0;

  final b = bytes.toDouble();
  if (b >= tb) return '${(b / tb).toStringAsFixed(2)} TB';
  if (b >= gb) return '${(b / gb).toStringAsFixed(2)} GB';
  if (b >= mb) return '${(b / mb).toStringAsFixed(2)} MB';
  if (b >= kb) return '${(b / kb).toStringAsFixed(1)} KB';
  return '$bytes B';
}

/// Builds a descending-byte Pareto category summary list from scanned items.
List<CategorySummary> buildCategoryBreakdown(List<ScannedFile> items) {
  final counts = <FileCategory, int>{};
  final byteTotals = <FileCategory, int>{};

  for (final item in items) {
    counts[item.category] = (counts[item.category] ?? 0) + 1;
    byteTotals[item.category] = (byteTotals[item.category] ?? 0) + item.sizeBytes;
  }

  final summaries = counts.entries.map((entry) {
    final totalBytes = byteTotals[entry.key] ?? 0;
    return CategorySummary(
      category: entry.key,
      label: categoryLabel(entry.key),
      count: entry.value,
      totalBytes: totalBytes,
      humanSize: formatBytes(totalBytes),
    );
  }).toList();

  summaries.sort((a, b) => b.totalBytes.compareTo(a.totalBytes));
  return summaries;
}

class CategorySummary {
  final FileCategory category;
  final String label;
  final int count;
  final int totalBytes;
  final String humanSize;

  const CategorySummary({
    required this.category,
    required this.label,
    required this.count,
    required this.totalBytes,
    required this.humanSize,
  });

  factory CategorySummary.fromJson(Map<String, dynamic> json) {
    final category = FileCategory.fromString(json['category'] as String? ?? '');
    final rawLabel = (json['label'] as String?)?.trim();
    return CategorySummary(
      category: category,
      label: (rawLabel != null && rawLabel.isNotEmpty)
          ? rawLabel
          : categoryLabel(category),
      count: (json['count'] as num?)?.toInt() ?? 0,
      totalBytes: (json['total_bytes'] as num?)?.toInt() ?? 0,
      humanSize: json['human_size'] as String? ?? '0 B',
    );
  }
}

class ScannedFile {
  final String id;
  final String path;
  final String filename;
  final int sizeBytes;
  final String humanSize;
  final FileCategory category;
  final String reason;
  final String? lastModified;
  final String? hash;
  final bool recommendedForDeletion;
  final bool isDir;
  final String? mediaType;
  bool isSelected;

  bool get isImage => mediaType == 'image';
  bool get isVideo => mediaType == 'video';
  bool get isMedia => isImage || isVideo;

  ScannedFile({
    required this.id,
    required this.path,
    required this.filename,
    required this.sizeBytes,
    required this.humanSize,
    required this.category,
    required this.reason,
    this.lastModified,
    this.hash,
    required this.recommendedForDeletion,
    this.isDir = false,
    this.mediaType,
    this.isSelected = true,
  });

  factory ScannedFile.fromJson(Map<String, dynamic> json) {
    final recommended = json['recommended_for_deletion'] as bool? ?? false;
    return ScannedFile(
      id: json['id'] as String? ?? '',
      path: json['path'] as String? ?? '',
      filename: json['filename'] as String? ?? '',
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      humanSize: json['human_size'] as String? ?? '0 B',
      category: FileCategory.fromString(json['category'] as String? ?? ''),
      reason: json['reason'] as String? ?? '',
      lastModified: json['last_modified'] as String?,
      hash: json['hash'] as String?,
      recommendedForDeletion: recommended,
      isDir: json['is_dir'] as bool? ?? false,
      mediaType: json['media_type'] as String?,
      isSelected: recommended,
    );
  }
}

class ScanResult {
  final int totalScannedFiles;
  final int totalCandidates;
  final int totalReclaimableBytes;
  final String humanReclaimable;
  final List<ScannedFile> items;
  final int scanDurationMs;
  final List<CategorySummary> categoryBreakdown;
  final String workerSummary;
  final List<String> scannedTargets;

  ScanResult({
    required this.totalScannedFiles,
    required this.totalCandidates,
    required this.totalReclaimableBytes,
    required this.humanReclaimable,
    required this.items,
    required this.scanDurationMs,
    this.categoryBreakdown = const [],
    this.workerSummary = '',
    this.scannedTargets = const [],
  });

  factory ScanResult.fromJson(Map<String, dynamic> json) {
    final parsedItems = (json['items'] as List<dynamic>? ?? const [])
        .map((e) => ScannedFile.fromJson(e as Map<String, dynamic>))
        .toList();
    final rawBreakdown = json['category_breakdown'] as List<dynamic>?;
    final parsedBreakdown = rawBreakdown != null && rawBreakdown.isNotEmpty
        ? rawBreakdown
            .map((e) => CategorySummary.fromJson(e as Map<String, dynamic>))
            .toList()
        : buildCategoryBreakdown(parsedItems);

    return ScanResult(
      totalScannedFiles: (json['total_scanned_files'] as num?)?.toInt() ?? 0,
      totalCandidates: (json['total_candidates'] as num?)?.toInt() ?? parsedItems.length,
      totalReclaimableBytes:
          (json['total_reclaimable_bytes'] as num?)?.toInt() ?? 0,
      humanReclaimable: json['human_reclaimable'] as String? ?? '0 B',
      items: parsedItems,
      scanDurationMs: (json['scan_duration_ms'] as num?)?.toInt() ?? 0,
      categoryBreakdown: parsedBreakdown,
      workerSummary: json['worker_summary'] as String? ?? '',
      scannedTargets: (json['scanned_targets'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class ScanJobStatus {
  final String jobId;
  final String status;
  final String phase;
  final double progress;
  final int scannedFiles;
  final int candidatesFound;
  final int reclaimableBytes;
  final String humanReclaimable;
  final String workerSummary;
  final String currentTarget;
  final String? error;
  final ScanResult? result;

  const ScanJobStatus({
    required this.jobId,
    required this.status,
    required this.phase,
    required this.progress,
    required this.scannedFiles,
    required this.candidatesFound,
    required this.reclaimableBytes,
    required this.humanReclaimable,
    required this.workerSummary,
    required this.currentTarget,
    this.error,
    this.result,
  });

  bool get isRunning => status.toLowerCase() == 'running';
  bool get isCompleted => status.toLowerCase() == 'completed';
  bool get isCancelled => status.toLowerCase() == 'cancelled';
  bool get isFailed => status.toLowerCase() == 'failed';

  factory ScanJobStatus.fromJson(Map<String, dynamic> json) {
    final rawResult = json['result'];
    return ScanJobStatus(
      jobId: json['job_id'] as String? ?? '',
      status: json['status'] as String? ?? 'running',
      phase: json['phase'] as String? ?? '',
      progress: ((json['progress'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
      scannedFiles: (json['scanned_files'] as num?)?.toInt() ?? 0,
      candidatesFound: (json['candidates_found'] as num?)?.toInt() ?? 0,
      reclaimableBytes: (json['reclaimable_bytes'] as num?)?.toInt() ?? 0,
      humanReclaimable: json['human_reclaimable'] as String? ?? '0 B',
      workerSummary: json['worker_summary'] as String? ?? '',
      currentTarget: json['current_target'] as String? ?? '',
      error: json['error'] as String?,
      result: rawResult is Map<String, dynamic>
          ? ScanResult.fromJson(rawResult)
          : null,
    );
  }
}

class OrganizePlanItem {
  final String sourcePath;
  final String filename;
  final String targetFolderName;
  final String targetPath;
  final String category;
  final int sizeBytes;
  final String humanSize;
  bool isSelected;

  OrganizePlanItem({
    required this.sourcePath,
    required this.filename,
    required this.targetFolderName,
    required this.targetPath,
    required this.category,
    required this.sizeBytes,
    required this.humanSize,
    this.isSelected = true,
  });

  factory OrganizePlanItem.fromJson(Map<String, dynamic> json) {
    return OrganizePlanItem(
      sourcePath: json['source_path'] as String? ?? '',
      filename: json['filename'] as String? ?? '',
      targetFolderName: json['target_folder_name'] as String? ?? '',
      targetPath: json['target_path'] as String? ?? '',
      category: json['category'] as String? ?? '',
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      humanSize: json['human_size'] as String? ?? '0 B',
      isSelected: true,
    );
  }

  Map<String, dynamic> toJson() => {
        'source_path': sourcePath,
        'filename': filename,
        'target_folder_name': targetFolderName,
        'target_path': targetPath,
        'category': category,
        'size_bytes': sizeBytes,
        'human_size': humanSize,
      };
}

class OrganizeResult {
  final int totalItems;
  final List<OrganizePlanItem> items;

  OrganizeResult({required this.totalItems, required this.items});

  factory OrganizeResult.fromJson(Map<String, dynamic> json) {
    final parsedItems = (json['items'] as List<dynamic>? ?? const [])
        .map((e) => OrganizePlanItem.fromJson(e as Map<String, dynamic>))
        .toList();
    return OrganizeResult(
      totalItems: (json['total_items'] as num?)?.toInt() ?? parsedItems.length,
      items: parsedItems,
    );
  }
}

class QuarantineEntry {
  final String id;
  final String originalPath;
  final String quarantinePath;
  final String filename;
  final int sizeBytes;
  final String humanSize;
  final String quarantinedAt;
  final String reason;
  final String? hash;
  bool isSelected;

  QuarantineEntry({
    required this.id,
    required this.originalPath,
    required this.quarantinePath,
    required this.filename,
    required this.sizeBytes,
    required this.humanSize,
    required this.quarantinedAt,
    required this.reason,
    this.hash,
    this.isSelected = false,
  });

  factory QuarantineEntry.fromJson(Map<String, dynamic> json) {
    return QuarantineEntry(
      id: json['id'] as String? ?? '',
      originalPath: json['original_path'] as String? ?? '',
      quarantinePath: json['quarantine_path'] as String? ?? '',
      filename: json['filename'] as String? ?? '',
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      humanSize: json['human_size'] as String? ?? '0 B',
      quarantinedAt: json['quarantined_at'] as String? ?? '',
      reason: json['reason'] as String? ?? '',
      hash: json['hash'] as String?,
      isSelected: false,
    );
  }
}

class QuarantineIndex {
  final List<QuarantineEntry> entries;
  final int totalSizeBytes;
  final String humanTotalSize;

  QuarantineIndex({
    required this.entries,
    required this.totalSizeBytes,
    required this.humanTotalSize,
  });

  factory QuarantineIndex.fromJson(Map<String, dynamic> json) {
    return QuarantineIndex(
      entries: (json['entries'] as List<dynamic>? ?? const [])
          .map((e) => QuarantineEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
      totalSizeBytes: (json['total_size_bytes'] as num?)?.toInt() ?? 0,
      humanTotalSize: json['human_total_size'] as String? ?? '0 B',
    );
  }
}

class QuarantineVaultOption {
  final String id;
  final String label;
  final String path;
  final String mountPoint;
  final int availableBytes;
  final String humanAvailable;
  final bool isRemovable;
  final bool freesSourceSpace;
  final bool recommended;

  const QuarantineVaultOption({
    required this.id,
    required this.label,
    required this.path,
    required this.mountPoint,
    required this.availableBytes,
    required this.humanAvailable,
    required this.isRemovable,
    required this.freesSourceSpace,
    required this.recommended,
  });

  factory QuarantineVaultOption.fromJson(Map<String, dynamic> json) {
    return QuarantineVaultOption(
      id: json['id'] as String? ?? '',
      label: json['label'] as String? ?? '',
      path: json['path'] as String? ?? '',
      mountPoint: json['mount_point'] as String? ?? '',
      availableBytes: (json['available_bytes'] as num?)?.toInt() ?? 0,
      humanAvailable: json['human_available'] as String? ?? '0 B',
      isRemovable: json['is_removable'] as bool? ?? false,
      freesSourceSpace: json['frees_source_space'] as bool? ?? false,
      recommended: json['recommended'] as bool? ?? false,
    );
  }
}

class DiskStats {
  final String name;
  final String mountPoint;
  final int totalSpaceBytes;
  final int availableSpaceBytes;
  final int usedSpaceBytes;
  final String humanTotal;
  final String humanAvailable;
  final String humanUsed;
  final double usagePercentage;
  final String kind;
  final bool isRemovable;
  final String fileSystem;
  final bool isReadOnly;
  final int recommendedWorkers;
  final String driveBadge;

  DiskStats({
    required this.name,
    required this.mountPoint,
    required this.totalSpaceBytes,
    required this.availableSpaceBytes,
    required this.usedSpaceBytes,
    required this.humanTotal,
    required this.humanAvailable,
    required this.humanUsed,
    required this.usagePercentage,
    this.kind = 'Unknown',
    this.isRemovable = false,
    this.fileSystem = 'NTFS',
    this.isReadOnly = false,
    this.recommendedWorkers = 4,
    this.driveBadge = '',
  });

  bool get isSsd => kind.toUpperCase() == 'SSD';
  bool get isHdd => kind.toUpperCase() == 'HDD';
  bool get isUsbOrRemovable => isRemovable;

  /// Eligible target for NTFS Junction relocation: fixed, writable, NTFS, non-C:.
  bool get isFixedNonOsNtfs =>
      !isRemovable &&
      !isReadOnly &&
      fileSystem.toUpperCase() == 'NTFS' &&
      !mountPoint.toUpperCase().startsWith('C:');

  String get displayBadge {
    if (driveBadge.isNotEmpty) return driveBadge;
    if (isRemovable) return 'USB · $fileSystem';
    if (kind.toUpperCase() != 'UNKNOWN') return '$kind · $fileSystem';
    return fileSystem;
  }

  factory DiskStats.fromJson(Map<String, dynamic> json) {
    return DiskStats(
      name: json['name'] as String? ?? '',
      mountPoint: json['mount_point'] as String? ?? '',
      totalSpaceBytes: (json['total_space_bytes'] as num?)?.toInt() ?? 0,
      availableSpaceBytes: (json['available_space_bytes'] as num?)?.toInt() ?? 0,
      usedSpaceBytes: (json['used_space_bytes'] as num?)?.toInt() ?? 0,
      humanTotal: json['human_total'] as String? ?? '0 B',
      humanAvailable: json['human_available'] as String? ?? '0 B',
      humanUsed: json['human_used'] as String? ?? '0 B',
      usagePercentage: (json['usage_percentage'] as num?)?.toDouble() ?? 0.0,
      kind: json['kind'] as String? ?? 'Unknown',
      isRemovable: json['is_removable'] as bool? ?? false,
      fileSystem: json['file_system'] as String? ?? 'NTFS',
      isReadOnly: json['is_read_only'] as bool? ?? false,
      recommendedWorkers: (json['recommended_workers'] as num?)?.toInt() ?? 4,
      driveBadge: json['drive_badge'] as String? ?? '',
    );
  }
}

class DirectDeleteResult {
  final int deletedCount;
  final int skippedCount;
  final int freedBytes;
  final String humanFreed;
  final List<String> deletedPaths;
  final List<String> errors;

  DirectDeleteResult({
    required this.deletedCount,
    required this.skippedCount,
    required this.freedBytes,
    required this.humanFreed,
    required this.deletedPaths,
    this.errors = const [],
  });

  factory DirectDeleteResult.fromJson(Map<String, dynamic> json) {
    return DirectDeleteResult(
      deletedCount: (json['deleted_count'] as num?)?.toInt() ?? 0,
      skippedCount: (json['skipped_count'] as num?)?.toInt() ?? 0,
      freedBytes: (json['freed_bytes'] as num?)?.toInt() ?? 0,
      humanFreed: json['human_freed'] as String? ?? '0 B',
      deletedPaths: (json['deleted_paths'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      errors: (json['errors'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

enum RelocateCategory {
  app,
  devCache,
  largeFile;

  static RelocateCategory fromString(String val) {
    switch (val.replaceAll('_', '').trim().toLowerCase()) {
      case 'app':
        return RelocateCategory.app;
      case 'devcache':
        return RelocateCategory.devCache;
      default:
        return RelocateCategory.largeFile;
    }
  }

  String get label {
    switch (this) {
      case RelocateCategory.app:
        return 'Aplikasi';
      case RelocateCategory.devCache:
        return 'Cache & Dev';
      case RelocateCategory.largeFile:
        return 'File Besar';
    }
  }
}

class RelocateCandidate {
  final String id;
  final String name;
  final String sourcePath;
  final String targetPath;
  final bool isDir;
  final int sizeBytes;
  final String humanSize;
  final RelocateCategory category;
  final String automationLabel;
  final String? envVarName;
  final bool isRunning;
  bool isSelected;

  RelocateCandidate({
    required this.id,
    required this.name,
    required this.sourcePath,
    required this.targetPath,
    required this.isDir,
    required this.sizeBytes,
    required this.humanSize,
    required this.category,
    required this.automationLabel,
    this.envVarName,
    required this.isRunning,
    this.isSelected = false,
  });

  factory RelocateCandidate.fromJson(Map<String, dynamic> json) {
    return RelocateCandidate(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      sourcePath: json['source_path'] as String? ?? '',
      targetPath: json['target_path'] as String? ?? '',
      isDir: json['is_dir'] as bool? ?? false,
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      humanSize: json['human_size'] as String? ?? '0 B',
      category: RelocateCategory.fromString(json['category'] as String? ?? ''),
      automationLabel: json['automation_label'] as String? ?? '',
      envVarName: json['env_var_name'] as String?,
      isRunning: json['is_running'] as bool? ?? false,
      isSelected: false,
    );
  }
}

class RelocateScanResult {
  final String targetDriveRoot;
  final bool targetDriveAvailable;
  final int targetDriveFreeBytes;
  final String humanTargetFree;
  final int totalCandidates;
  final int totalMovableBytes;
  final String humanMovable;
  final List<RelocateCandidate> items;

  RelocateScanResult({
    required this.targetDriveRoot,
    required this.targetDriveAvailable,
    required this.targetDriveFreeBytes,
    required this.humanTargetFree,
    required this.totalCandidates,
    required this.totalMovableBytes,
    required this.humanMovable,
    required this.items,
  });

  factory RelocateScanResult.fromJson(Map<String, dynamic> json) {
    final parsedItems = (json['items'] as List<dynamic>? ?? const [])
        .map((e) => RelocateCandidate.fromJson(e as Map<String, dynamic>))
        .toList();
    return RelocateScanResult(
      targetDriveRoot: json['target_drive_root'] as String? ?? r'D:\RapihMoved',
      targetDriveAvailable: json['target_drive_available'] as bool? ?? true,
      targetDriveFreeBytes:
          (json['target_drive_free_bytes'] as num?)?.toInt() ?? 0,
      humanTargetFree: json['human_target_free'] as String? ?? '0 B',
      totalCandidates:
          (json['total_candidates'] as num?)?.toInt() ?? parsedItems.length,
      totalMovableBytes: (json['total_movable_bytes'] as num?)?.toInt() ?? 0,
      humanMovable: json['human_movable'] as String? ?? '0 B',
      items: parsedItems,
    );
  }
}

class RelocateMoveItem {
  final String sourcePath;
  final String targetPath;
  final bool isDir;
  final bool autoLinkPath;
  final String? envVarName;

  RelocateMoveItem({
    required this.sourcePath,
    required this.targetPath,
    required this.isDir,
    required this.autoLinkPath,
    this.envVarName,
  });

  Map<String, dynamic> toJson() => {
        'source_path': sourcePath,
        'target_path': targetPath,
        'is_dir': isDir,
        'auto_link_path': autoLinkPath,
        if (envVarName != null) 'env_var_name': envVarName,
      };
}

class RelocateMovedRecord {
  final String id;
  final String name;
  final String sourcePath;
  final String targetPath;
  final bool isDir;
  final bool junctionCreated;
  final List<String> updatedEnvVars;
  final int sizeBytes;
  final String humanSize;
  final String movedAt;

  RelocateMovedRecord({
    required this.id,
    required this.name,
    required this.sourcePath,
    required this.targetPath,
    required this.isDir,
    required this.junctionCreated,
    required this.updatedEnvVars,
    required this.sizeBytes,
    required this.humanSize,
    required this.movedAt,
  });

  factory RelocateMovedRecord.fromJson(Map<String, dynamic> json) {
    return RelocateMovedRecord(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      sourcePath: json['source_path'] as String? ?? '',
      targetPath: json['target_path'] as String? ?? '',
      isDir: json['is_dir'] as bool? ?? false,
      junctionCreated: json['junction_created'] as bool? ?? false,
      updatedEnvVars: (json['updated_env_vars'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      humanSize: json['human_size'] as String? ?? '0 B',
      movedAt: json['moved_at'] as String? ?? '',
    );
  }
}

class RelocateExecuteResult {
  final int movedCount;
  final int skippedCount;
  final int freedBytes;
  final String humanFreed;
  final int updatedPathsCount;
  final List<String> movedPaths;
  final List<String> errors;

  RelocateExecuteResult({
    required this.movedCount,
    required this.skippedCount,
    required this.freedBytes,
    required this.humanFreed,
    required this.updatedPathsCount,
    required this.movedPaths,
    required this.errors,
  });

  factory RelocateExecuteResult.fromJson(Map<String, dynamic> json) {
    return RelocateExecuteResult(
      movedCount: (json['moved_count'] as num?)?.toInt() ?? 0,
      skippedCount: (json['skipped_count'] as num?)?.toInt() ?? 0,
      freedBytes: (json['freed_bytes'] as num?)?.toInt() ?? 0,
      humanFreed: json['human_freed'] as String? ?? '0 B',
      updatedPathsCount: (json['updated_paths_count'] as num?)?.toInt() ?? 0,
      movedPaths: (json['moved_paths'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      errors: (json['errors'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}
