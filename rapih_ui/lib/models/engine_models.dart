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
    switch (val.toLowerCase()) {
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

  String get label {
    switch (this) {
      case FileCategory.windowsTemp:
        return 'Temp';
      case FileCategory.duplicate:
        return 'Duplikat';
      case FileCategory.largeForgotten:
        return 'File Besar';
      case FileCategory.oldInstaller:
        return 'Installer';
      case FileCategory.emptyFolder:
        return 'Kosong';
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
        return 'Setup';
      case FileCategory.developer:
        return 'Kode';
      case FileCategory.miscellaneous:
        return 'Lainnya';
    }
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
    return ScannedFile(
      id: json['id'] as String,
      path: json['path'] as String,
      filename: json['filename'] as String,
      sizeBytes: (json['size_bytes'] as num).toInt(),
      humanSize: json['human_size'] as String,
      category: FileCategory.fromString(json['category'] as String),
      reason: json['reason'] as String,
      lastModified: json['last_modified'] as String?,
      hash: json['hash'] as String?,
      recommendedForDeletion: json['recommended_for_deletion'] as bool? ?? false,
      isDir: json['is_dir'] as bool? ?? false,
      mediaType: json['media_type'] as String?,
      isSelected: json['recommended_for_deletion'] as bool? ?? false,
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

  ScanResult({
    required this.totalScannedFiles,
    required this.totalCandidates,
    required this.totalReclaimableBytes,
    required this.humanReclaimable,
    required this.items,
    required this.scanDurationMs,
  });

  factory ScanResult.fromJson(Map<String, dynamic> json) {
    return ScanResult(
      totalScannedFiles: (json['total_scanned_files'] as num).toInt(),
      totalCandidates: (json['total_candidates'] as num).toInt(),
      totalReclaimableBytes: (json['total_reclaimable_bytes'] as num).toInt(),
      humanReclaimable: json['human_reclaimable'] as String,
      items: (json['items'] as List<dynamic>)
          .map((e) => ScannedFile.fromJson(e as Map<String, dynamic>))
          .toList(),
      scanDurationMs: (json['scan_duration_ms'] as num).toInt(),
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
      sourcePath: json['source_path'] as String,
      filename: json['filename'] as String,
      targetFolderName: json['target_folder_name'] as String,
      targetPath: json['target_path'] as String,
      category: json['category'] as String,
      sizeBytes: (json['size_bytes'] as num).toInt(),
      humanSize: json['human_size'] as String,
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
    return OrganizeResult(
      totalItems: (json['total_items'] as num).toInt(),
      items: (json['items'] as List<dynamic>)
          .map((e) => OrganizePlanItem.fromJson(e as Map<String, dynamic>))
          .toList(),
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
      id: json['id'] as String,
      originalPath: json['original_path'] as String,
      quarantinePath: json['quarantine_path'] as String,
      filename: json['filename'] as String,
      sizeBytes: (json['size_bytes'] as num).toInt(),
      humanSize: json['human_size'] as String,
      quarantinedAt: json['quarantined_at'] as String,
      reason: json['reason'] as String,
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
      entries: (json['entries'] as List<dynamic>)
          .map((e) => QuarantineEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
      totalSizeBytes: (json['total_size_bytes'] as num).toInt(),
      humanTotalSize: json['human_total_size'] as String,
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
  });

  factory DiskStats.fromJson(Map<String, dynamic> json) {
    return DiskStats(
      name: json['name'] as String,
      mountPoint: json['mount_point'] as String,
      totalSpaceBytes: (json['total_space_bytes'] as num).toInt(),
      availableSpaceBytes: (json['available_space_bytes'] as num).toInt(),
      usedSpaceBytes: (json['used_space_bytes'] as num).toInt(),
      humanTotal: json['human_total'] as String,
      humanAvailable: json['human_available'] as String,
      humanUsed: json['human_used'] as String,
      usagePercentage: (json['usage_percentage'] as num).toDouble(),
    );
  }
}

class DirectDeleteResult {
  final int deletedCount;
  final int skippedCount;
  final int freedBytes;
  final String humanFreed;
  final List<String> deletedPaths;

  DirectDeleteResult({
    required this.deletedCount,
    required this.skippedCount,
    required this.freedBytes,
    required this.humanFreed,
    required this.deletedPaths,
  });

  factory DirectDeleteResult.fromJson(Map<String, dynamic> json) {
    return DirectDeleteResult(
      deletedCount: (json['deleted_count'] as num).toInt(),
      skippedCount: (json['skipped_count'] as num).toInt(),
      freedBytes: (json['freed_bytes'] as num).toInt(),
      humanFreed: json['human_freed'] as String,
      deletedPaths: (json['deleted_paths'] as List<dynamic>)
          .map((e) => e as String)
          .toList(),
    );
  }
}

enum RelocateCategory {
  app,
  devCache,
  largeFile;

  static RelocateCategory fromString(String val) {
    switch (val.toLowerCase()) {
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
      id: json['id'] as String,
      name: json['name'] as String,
      sourcePath: json['source_path'] as String,
      targetPath: json['target_path'] as String,
      isDir: json['is_dir'] as bool? ?? false,
      sizeBytes: (json['size_bytes'] as num).toInt(),
      humanSize: json['human_size'] as String,
      category: RelocateCategory.fromString(json['category'] as String),
      automationLabel: json['automation_label'] as String,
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
    return RelocateScanResult(
      targetDriveRoot: json['target_drive_root'] as String,
      targetDriveAvailable: json['target_drive_available'] as bool? ?? true,
      targetDriveFreeBytes: (json['target_drive_free_bytes'] as num).toInt(),
      humanTargetFree: json['human_target_free'] as String,
      totalCandidates: (json['total_candidates'] as num).toInt(),
      totalMovableBytes: (json['total_movable_bytes'] as num).toInt(),
      humanMovable: json['human_movable'] as String,
      items: (json['items'] as List<dynamic>)
          .map((e) => RelocateCandidate.fromJson(e as Map<String, dynamic>))
          .toList(),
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
      id: json['id'] as String,
      name: json['name'] as String,
      sourcePath: json['source_path'] as String,
      targetPath: json['target_path'] as String,
      isDir: json['is_dir'] as bool? ?? false,
      junctionCreated: json['junction_created'] as bool? ?? false,
      updatedEnvVars: (json['updated_env_vars'] as List<dynamic>? ?? [])
          .map((e) => e as String)
          .toList(),
      sizeBytes: (json['size_bytes'] as num).toInt(),
      humanSize: json['human_size'] as String,
      movedAt: json['moved_at'] as String,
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
      movedCount: (json['moved_count'] as num).toInt(),
      skippedCount: (json['skipped_count'] as num).toInt(),
      freedBytes: (json['freed_bytes'] as num).toInt(),
      humanFreed: json['human_freed'] as String,
      updatedPathsCount: (json['updated_paths_count'] as num).toInt(),
      movedPaths: (json['moved_paths'] as List<dynamic>? ?? [])
          .map((e) => e as String)
          .toList(),
      errors: (json['errors'] as List<dynamic>? ?? [])
          .map((e) => e as String)
          .toList(),
    );
  }
}
