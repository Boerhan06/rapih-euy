import 'dart:async';
import '../models/engine_models.dart';
import 'rust_engine_transport.dart';
import 'rust_engine_transport_interface.dart';

class RustEngineService {
  static final RustEngineService _instance = RustEngineService._internal();
  factory RustEngineService() => _instance;
  RustEngineService._internal();

  final PlatformEngineTransport _transport = createEngineTransport();
  bool isLive = false;

  Future<void> initEngine() async {
    isLive = await _transport.init();
  }

  void dispose() {
    _transport.dispose();
    isLive = false;
  }

  Future<dynamic> _callMethod(String method, [Map<String, dynamic>? params]) async {
    if (!isLive) {
      // Retry initializing once in case engine started after UI
      isLive = await _transport.init();
    }

    if (isLive) {
      return _transport.callMethod(method, params);
    }

    return _mockResponse(method, params);
  }

  Future<List<DiskStats>> getDiskStats() async {
    try {
      final data = await _callMethod('disk_info');
      if (data is List) {
        return data.map((e) => DiskStats.fromJson(e as Map<String, dynamic>)).toList();
      }
    } catch (_) {}
    return [
      DiskStats(
        name: 'Local Disk (C:)',
        mountPoint: 'C:\\',
        totalSpaceBytes: 512 * 1024 * 1024 * 1024,
        availableSpaceBytes: 198 * 1024 * 1024 * 1024,
        usedSpaceBytes: 314 * 1024 * 1024 * 1024,
        humanTotal: '512 GB',
        humanAvailable: '198 GB',
        humanUsed: '314 GB',
        usagePercentage: 61.3,
      ),
    ];
  }

  Future<ScanResult> scanRecommendations({List<String>? targets}) async {
    try {
      final data = await _callMethod('scan_recommendations', {
        if (targets != null) 'targets': targets,
      });
      return ScanResult.fromJson(data as Map<String, dynamic>);
    } catch (_) {
      return _mockScanResult();
    }
  }

  Future<OrganizeResult> scanOrganizer({String? path}) async {
    try {
      final data = await _callMethod('scan_organizer', {
        if (path != null) 'path': path,
      });
      return OrganizeResult.fromJson(data as Map<String, dynamic>);
    } catch (_) {
      return _mockOrganizeResult();
    }
  }

  Future<int> executeOrganize(List<OrganizePlanItem> items) async {
    final payload = items.map((i) => i.toJson()).toList();
    final data = await _callMethod('execute_organize', {'items': payload});
    return data as int? ?? items.length;
  }

  Future<List<QuarantineEntry>> quarantineFiles(List<String> files) async {
    final data = await _callMethod('quarantine_files', {'files': files});
    if (data is List) {
      return data.map((e) => QuarantineEntry.fromJson(e as Map<String, dynamic>)).toList();
    }
    return [];
  }

  Future<QuarantineIndex> listQuarantine() async {
    try {
      final data = await _callMethod('list_quarantine');
      return QuarantineIndex.fromJson(data as Map<String, dynamic>);
    } catch (_) {
      return QuarantineIndex(entries: [], totalSizeBytes: 0, humanTotalSize: '0 B');
    }
  }

  Future<int> restoreFiles(List<String> ids) async {
    final data = await _callMethod('restore_files', {'ids': ids});
    return data as int? ?? ids.length;
  }

  Future<int> purgeFiles(List<String> ids) async {
    final data = await _callMethod('purge_files', {'ids': ids});
    return data as int? ?? ids.length;
  }

  Future<DirectDeleteResult> deleteFilesDirectly(List<String> files) async {
    final data = await _callMethod('delete_files', {'files': files});
    return DirectDeleteResult.fromJson(data as Map<String, dynamic>);
  }

  Future<RelocateScanResult> scanRelocate({String? destRoot}) async {
    try {
      final data = await _callMethod('scan_relocate', {
        if (destRoot != null) 'dest_root': destRoot,
      });
      return RelocateScanResult.fromJson(data as Map<String, dynamic>);
    } catch (_) {
      return _mockRelocateScanResult();
    }
  }

  Future<RelocateExecuteResult> executeRelocate(List<RelocateMoveItem> items) async {
    final payload = items.map((i) => i.toJson()).toList();
    final data = await _callMethod('execute_relocate', {'items': payload});
    return RelocateExecuteResult.fromJson(data as Map<String, dynamic>);
  }

  Future<List<RelocateMovedRecord>> listRelocated() async {
    try {
      final data = await _callMethod('list_relocated');
      if (data is List) {
        return data
            .map((e) => RelocateMovedRecord.fromJson(e as Map<String, dynamic>))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  Future<int> restoreRelocated(List<String> ids) async {
    final data = await _callMethod('restore_relocated', {'ids': ids});
    return data as int? ?? ids.length;
  }

  Future<bool> openFile(String path) async {
    try {
      final data = await _callMethod('open_file', {'path': path});
      return data as bool? ?? true;
    } catch (_) {
      return false;
    }
  }

  String thumbUrl(String path) =>
      'http://127.0.0.1:8787/thumb?path=${Uri.encodeComponent(path)}';

  String mediaUrl(String path) =>
      'http://127.0.0.1:8787/media?path=${Uri.encodeComponent(path)}';

  // Fallback demo data only used when engine binary/server is unavailable
  dynamic _mockResponse(String method, [Map<String, dynamic>? params]) {
    switch (method) {
      case 'disk_info':
        return [
          {
            'name': 'Windows (C:)',
            'mount_point': 'C:\\',
            'total_space_bytes': 512000000000,
            'available_space_bytes': 210000000000,
            'used_space_bytes': 302000000000,
            'human_total': '476.8 GB',
            'human_available': '195.5 GB',
            'human_used': '281.3 GB',
            'usage_percentage': 58.9,
          }
        ];
      case 'scan_recommendations':
        return _mockScanResultJson();
      case 'scan_organizer':
        return _mockOrganizeResultJson();
      case 'list_quarantine':
        return {'entries': [], 'total_size_bytes': 0, 'human_total_size': '0 B'};
      case 'quarantine_files':
        return [];
      case 'delete_files':
        final files = (params?['files'] as List<dynamic>?) ?? [];
        return {
          'deleted_count': files.length,
          'skipped_count': 0,
          'freed_bytes': 0,
          'human_freed': '0 B',
          'deleted_paths': files,
        };
      case 'restore_files':
      case 'purge_files':
      case 'execute_organize':
      case 'restore_relocated':
        return 1;
      case 'scan_relocate':
        return _mockRelocateScanResultJson();
      case 'list_relocated':
        return [];
      case 'execute_relocate':
        final items = (params?['items'] as List<dynamic>?) ?? [];
        return {
          'moved_count': items.length,
          'skipped_count': 0,
          'freed_bytes': 0,
          'human_freed': '0 B',
          'updated_paths_count': items.length,
          'moved_paths': items.map((e) => (e as Map<String, dynamic>)['source_path'] ?? '').toList(),
          'errors': [],
        };
      default:
        return null;
    }
  }

  RelocateScanResult _mockRelocateScanResult() =>
      RelocateScanResult.fromJson(_mockRelocateScanResultJson());

  Map<String, dynamic> _mockRelocateScanResultJson() => {
        'target_drive_root': 'D:\\RapihMoved',
        'target_drive_available': true,
        'target_drive_free_bytes': 43864408064,
        'human_target_free': '40.85 GB',
        'total_candidates': 3,
        'total_movable_bytes': 5153960755,
        'human_movable': '4.80 GB',
        'items': [
          {
            'id': 'dev_rustup',
            'name': 'Rustup Toolchains',
            'source_path': 'C:\\Users\\Burhan\\.rustup',
            'target_path': 'D:\\RapihMoved\\DevCache\\Rustup',
            'is_dir': true,
            'size_bytes': 1549795328,
            'human_size': '1.44 GB',
            'category': 'DevCache',
            'automation_label': 'Junction + Env',
            'env_var_name': 'RUSTUP_HOME',
            'is_running': false,
          },
          {
            'id': 'app_vscode',
            'name': 'Microsoft VS Code',
            'source_path': 'C:\\Users\\Burhan\\AppData\\Local\\Programs\\Microsoft VS Code',
            'target_path': 'D:\\RapihMoved\\Apps\\Microsoft VS Code',
            'is_dir': true,
            'size_bytes': 419430400,
            'human_size': '400.0 MB',
            'category': 'App',
            'automation_label': 'Junction + PATH',
            'env_var_name': null,
            'is_running': true,
          },
          {
            'id': 'file_iso',
            'name': 'Ubuntu_Desktop_24.04_LTS.iso',
            'source_path': 'C:\\Users\\Burhan\\Downloads\\Ubuntu_Desktop_24.04_LTS.iso',
            'target_path': 'D:\\RapihMoved\\Files\\Downloads\\Ubuntu_Desktop_24.04_LTS.iso',
            'is_dir': false,
            'size_bytes': 3184735027,
            'human_size': '2.97 GB',
            'category': 'LargeFile',
            'automation_label': 'Pindah Bersih',
            'env_var_name': null,
            'is_running': false,
          },
        ],
      };

  ScanResult _mockScanResult() => ScanResult.fromJson(_mockScanResultJson());

  Map<String, dynamic> _mockScanResultJson() => {
        'total_scanned_files': 1420,
        'total_candidates': 4,
        'total_reclaimable_bytes': 4529848320,
        'human_reclaimable': '4.22 GB',
        'scan_duration_ms': 340,
        'items': [
          {
            'id': 'temp_1',
            'path': 'C:\\Users\\Burhan\\AppData\\Local\\Temp\\chrome_installer_old.tmp',
            'filename': 'chrome_installer_old.tmp',
            'size_bytes': 145000000,
            'human_size': '138.2 MB',
            'category': 'WindowsTemp',
            'reason': 'Usia 45 hari',
            'last_modified': '2026-10-12 11:20',
            'recommended_for_deletion': true,
          },
          {
            'id': 'inst_1',
            'path': 'C:\\Users\\Burhan\\Downloads\\VSCodeUserSetup-x64-1.92.0.exe',
            'filename': 'VSCodeUserSetup-x64-1.92.0.exe',
            'size_bytes': 102400000,
            'human_size': '97.6 MB',
            'category': 'OldInstaller',
            'reason': 'Diunduh 62 hari lalu',
            'last_modified': '2026-09-25 09:14',
            'recommended_for_deletion': true,
          },
          {
            'id': 'dup_1',
            'path': 'C:\\Users\\Burhan\\Downloads\\Asset_Project_Final(1).zip',
            'filename': 'Asset_Project_Final(1).zip',
            'size_bytes': 850000000,
            'human_size': '810.6 MB',
            'category': 'Duplicate',
            'reason': 'Sama dengan Asset_Project_Final.zip',
            'last_modified': '2026-11-02 16:40',
            'hash': 'c8a3f9e21...',
            'recommended_for_deletion': true,
          },
          {
            'id': 'large_1',
            'path': 'C:\\Users\\Burhan\\Downloads\\Ubuntu_Desktop_24.04_LTS.iso',
            'filename': 'Ubuntu_Desktop_24.04_LTS.iso',
            'size_bytes': 3432448320,
            'human_size': '3.19 GB',
            'category': 'LargeForgotten',
            'reason': '110 hari tak dibuka',
            'last_modified': '2026-08-08 14:02',
            'recommended_for_deletion': false,
          },
        ],
      };

  OrganizeResult _mockOrganizeResult() => OrganizeResult.fromJson(_mockOrganizeResultJson());

  Map<String, dynamic> _mockOrganizeResultJson() => {
        'total_items': 3,
        'items': [
          {
            'source_path': 'C:\\Users\\Burhan\\Downloads\\Laporan_Keuangan_Q3.pdf',
            'filename': 'Laporan_Keuangan_Q3.pdf',
            'target_folder_name': 'Documents',
            'target_path': 'C:\\Users\\Burhan\\Downloads\\Documents\\Laporan_Keuangan_Q3.pdf',
            'category': 'Dokumen',
            'size_bytes': 2400000,
            'human_size': '2.3 MB',
          },
          {
            'source_path': 'C:\\Users\\Burhan\\Downloads\\Screenshot_2026_Banner.png',
            'filename': 'Screenshot_2026_Banner.png',
            'target_folder_name': 'Images',
            'target_path': 'C:\\Users\\Burhan\\Downloads\\Images\\Screenshot_2026_Banner.png',
            'category': 'Gambar',
            'size_bytes': 1800000,
            'human_size': '1.7 MB',
          },
          {
            'source_path': 'C:\\Users\\Burhan\\Downloads\\NodeJS_v22_Setup.msi',
            'filename': 'NodeJS_v22_Setup.msi',
            'target_folder_name': 'Setups',
            'target_path': 'C:\\Users\\Burhan\\Downloads\\Setups\\NodeJS_v22_Setup.msi',
            'category': 'Installer & Setup',
            'size_bytes': 35000000,
            'human_size': '33.3 MB',
          },
        ]
      };
}
