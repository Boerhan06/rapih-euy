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
  bool useDemoMode = false;

  // Demo Mode simulation state (active only when Rust binary/HTTP server is offline)
  int _demoJobSeq = 0;
  final Map<String, _DemoScanJob> _demoJobs = {};
  final List<Map<String, dynamic>> _demoQuarantineEntries = [];
  bool _demoMcpInstalled = false;

  Future<void> initEngine() async {
    isLive = await _transport.init();
  }

  void dispose() {
    _transport.dispose();
    isLive = false;
  }

  Future<dynamic> _callMethod(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (useDemoMode) {
      return _mockResponse(method, params);
    }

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
    final data = await _callMethod('disk_info');
    if (data is List) {
      return data
          .map((e) => DiskStats.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  Future<String> startScan({
    List<String>? targets,
    bool includeDuplicates = true,
  }) async {
    final data = await _callMethod('start_scan', {
      if (targets != null && targets.isNotEmpty) 'targets': targets,
      'include_duplicates': includeDuplicates,
    });
    if (data is Map<String, dynamic>) {
      return data['job_id'] as String? ?? '';
    }
    return data?.toString() ?? '';
  }

  Future<ScanJobStatus> getScanStatus(String jobId) async {
    final data = await _callMethod('scan_status', {'job_id': jobId});
    return ScanJobStatus.fromJson(data as Map<String, dynamic>);
  }

  Future<bool> cancelScan(String jobId) async {
    final data = await _callMethod('cancel_scan', {'job_id': jobId});
    if (data is bool) return data;
    if (data is Map<String, dynamic>) {
      return data['cancelled'] as bool? ?? true;
    }
    return true;
  }

  Future<ScanResult> scanRecommendations({List<String>? targets}) async {
    final data = await _callMethod('scan_recommendations', {
      if (targets != null && targets.isNotEmpty) 'targets': targets,
    });
    return ScanResult.fromJson(data as Map<String, dynamic>);
  }

  Future<String?> pickFolder({String? initialDir}) async {
    final data = await _callMethod('pick_folder', {
      if (initialDir != null && initialDir.trim().isNotEmpty)
        'initial_dir': initialDir.trim(),
    }).timeout(const Duration(seconds: 120));

    if (data is String) {
      final trimmed = data.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    if (data is Map<String, dynamic>) {
      if (data['cancelled'] == true) return null;
      final raw = data['path'] as String?;
      final trimmed = raw?.trim();
      return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    }
    return null;
  }

  Future<List<QuarantineVaultOption>> listQuarantineVaults({
    List<String>? sourcePaths,
  }) async {
    final data = await _callMethod('list_quarantine_vaults', {
      if (sourcePaths != null && sourcePaths.isNotEmpty)
        'source_paths': sourcePaths,
    });
    if (data is List) {
      return data
          .map((e) => QuarantineVaultOption.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  Future<OrganizeResult> scanOrganizer({String? path}) async {
    final data = await _callMethod('scan_organizer', {
      if (path != null) 'path': path,
    });
    return OrganizeResult.fromJson(data as Map<String, dynamic>);
  }

  Future<int> executeOrganize(List<OrganizePlanItem> items) async {
    final payload = items.map((i) => i.toJson()).toList();
    final data = await _callMethod('execute_organize', {'items': payload});
    return (data as num?)?.toInt() ?? items.length;
  }

  Future<List<QuarantineEntry>> quarantineFiles(
    List<String> files, {
    String? vaultRoot,
  }) async {
    final data = await _callMethod('quarantine_files', {
      'files': files,
      if (vaultRoot != null && vaultRoot.trim().isNotEmpty)
        'vault_root': vaultRoot.trim(),
    });
    if (data is List) {
      return data
          .map((e) => QuarantineEntry.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  Future<QuarantineIndex> listQuarantine() async {
    final data = await _callMethod('list_quarantine');
    return QuarantineIndex.fromJson(data as Map<String, dynamic>);
  }

  Future<int> restoreFiles(List<String> ids) async {
    final data = await _callMethod('restore_files', {'ids': ids});
    return (data as num?)?.toInt() ?? ids.length;
  }

  Future<int> purgeFiles(List<String> ids) async {
    final data = await _callMethod('purge_files', {'ids': ids});
    return (data as num?)?.toInt() ?? ids.length;
  }

  Future<DirectDeleteResult> deleteFilesDirectly(List<String> files) async {
    final data = await _callMethod('delete_files', {'files': files});
    return DirectDeleteResult.fromJson(data as Map<String, dynamic>);
  }

  Future<RelocateScanResult> scanRelocate({String? destRoot}) async {
    final data = await _callMethod('scan_relocate', {
      if (destRoot != null) 'dest_root': destRoot,
    });
    return RelocateScanResult.fromJson(data as Map<String, dynamic>);
  }

  Future<RelocateExecuteResult> executeRelocate(
    List<RelocateMoveItem> items,
  ) async {
    final payload = items.map((i) => i.toJson()).toList();
    final data = await _callMethod('execute_relocate', {'items': payload});
    return RelocateExecuteResult.fromJson(data as Map<String, dynamic>);
  }

  Future<List<RelocateMovedRecord>> listRelocated() async {
    final data = await _callMethod('list_relocated');
    if (data is List) {
      return data
          .map((e) => RelocateMovedRecord.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  Future<int> restoreRelocated(List<String> ids) async {
    final data = await _callMethod('restore_relocated', {'ids': ids});
    return (data as num?)?.toInt() ?? ids.length;
  }

  Future<bool> openFile(String path) async {
    try {
      final data = await _callMethod('open_file', {'path': path});
      return data as bool? ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> getMcpStatus() async {
    final data = await _callMethod('mcp_status');
    if (data is Map<String, dynamic>) {
      return Map<String, dynamic>.from(data);
    }
    return _demoMcpStatusJson();
  }

  Future<Map<String, dynamic>> installMcpAntigravity() async {
    final data = await _callMethod('install_mcp_antigravity');
    if (data is Map<String, dynamic>) {
      return Map<String, dynamic>.from(data);
    }
    return _demoMcpStatusJson();
  }

  Future<Map<String, dynamic>> uninstallMcpAntigravity() async {
    final data = await _callMethod('uninstall_mcp_antigravity');
    if (data is Map<String, dynamic>) {
      return Map<String, dynamic>.from(data);
    }
    return _demoMcpStatusJson();
  }

  String thumbUrl(String path) =>
      'http://127.0.0.1:8787/thumb?path=${Uri.encodeComponent(path)}';

  String mediaUrl(String path) =>
      'http://127.0.0.1:8787/media?path=${Uri.encodeComponent(path)}';

  // Fallback demo data only used when engine binary/server is unavailable
  dynamic _mockResponse(String method, [Map<String, dynamic>? params]) {
    switch (method) {
      case 'disk_info':
        return _demoDisksJson();
      case 'start_scan':
        final rawTargets = params?['targets'] as List<dynamic>?;
        final targets = rawTargets?.map((e) => e.toString()).toList();
        final includeDuplicates = params?['include_duplicates'] as bool? ?? true;
        final jobId = 'demo_scan_${++_demoJobSeq}';
        _demoJobs[jobId] = _DemoScanJob(
          jobId: jobId,
          targets: targets,
          includeDuplicates: includeDuplicates,
          startedAt: DateTime.now(),
        );
        return {'job_id': jobId};
      case 'scan_status':
        final jobId = params?['job_id'] as String? ?? '';
        final job = _demoJobs[jobId];
        if (job == null) {
          return {
            'job_id': jobId,
            'status': 'failed',
            'phase': 'Tidak ditemukan',
            'progress': 0.0,
            'scanned_files': 0,
            'candidates_found': 0,
            'reclaimable_bytes': 0,
            'human_reclaimable': '0 B',
            'worker_summary': '',
            'current_target': '',
            'error': 'Job pemindaian tidak ditemukan.',
            'result': null,
          };
        }
        return _buildDemoScanStatus(job);
      case 'cancel_scan':
        final jobId = params?['job_id'] as String? ?? '';
        final job = _demoJobs[jobId];
        if (job != null) {
          job.cancelled = true;
          return {'cancelled': true};
        }
        return {'cancelled': false};
      case 'scan_recommendations':
        final rawTargets = params?['targets'] as List<dynamic>?;
        final targets = rawTargets?.map((e) => e.toString()).toList();
        return _mockScanResultJson(targets: targets, includeDuplicates: true);
      case 'pick_folder':
        final initialDir = params?['initial_dir'] as String?;
        final resolved = (initialDir != null && initialDir.trim().isNotEmpty)
            ? initialDir.trim()
            : r'D:\Projects\DemoScan';
        return {'path': resolved, 'cancelled': false};
      case 'list_quarantine_vaults':
        final rawPaths = (params?['source_paths'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList();
        return _demoVaultOptionsJson(rawPaths);
      case 'scan_organizer':
        return _mockOrganizeResultJson();
      case 'list_quarantine':
        final totalBytes = _demoQuarantineEntries.fold<int>(
          0,
          (sum, e) => sum + ((e['size_bytes'] as num?)?.toInt() ?? 0),
        );
        return {
          'entries': List<Map<String, dynamic>>.from(_demoQuarantineEntries),
          'total_size_bytes': totalBytes,
          'human_total_size': formatBytes(totalBytes),
        };
      case 'quarantine_files':
        final files = (params?['files'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList();
        final vaultRoot =
            (params?['vault_root'] as String?) ?? r'D:\.rapih_quarantine';
        return _quarantineDemoFiles(files, vaultRoot);
      case 'delete_files':
        final files = (params?['files'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList();
        return _deleteDemoFiles(files);
      case 'restore_files':
      case 'purge_files':
        final ids = (params?['ids'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toSet();
        final before = _demoQuarantineEntries.length;
        _demoQuarantineEntries.removeWhere((e) => ids.contains(e['id']));
        return before - _demoQuarantineEntries.length;
      case 'execute_organize':
        final items = params?['items'] as List<dynamic>? ?? const [];
        return items.length;
      case 'restore_relocated':
        final ids = params?['ids'] as List<dynamic>? ?? const [];
        return ids.length;
      case 'scan_relocate':
        return _mockRelocateScanResultJson(
          destRoot: params?['dest_root'] as String?,
        );
      case 'list_relocated':
        return <Map<String, dynamic>>[];
      case 'execute_relocate':
        final items = (params?['items'] as List<dynamic>? ?? const []);
        return {
          'moved_count': items.length,
          'skipped_count': 0,
          'freed_bytes': 1549795328,
          'human_freed': '1.44 GB',
          'updated_paths_count': items.length,
          'moved_paths': items
              .map((e) => (e as Map<String, dynamic>)['source_path'] ?? '')
              .toList(),
          'errors': <String>[],
        };
      case 'mcp_status':
        return _demoMcpStatusJson();
      case 'install_mcp_antigravity':
        _demoMcpInstalled = true;
        return _demoMcpStatusJson();
      case 'uninstall_mcp_antigravity':
        _demoMcpInstalled = false;
        return _demoMcpStatusJson();
      default:
        return null;
    }
  }

  List<Map<String, dynamic>> _demoDisksJson() => [
        {
          'name': 'SSD Internal (C:)',
          'mount_point': r'C:\',
          'total_space_bytes': 512000000000,
          'available_space_bytes': 210000000000,
          'used_space_bytes': 302000000000,
          'human_total': '476.8 GB',
          'human_available': '195.5 GB',
          'human_used': '281.3 GB',
          'usage_percentage': 59.0,
          'kind': 'SSD',
          'is_removable': false,
          'file_system': 'NTFS',
          'is_read_only': false,
          'recommended_workers': 6,
          'drive_badge': 'SSD · NTFS',
        },
        {
          'name': 'HDD Internal (D:)',
          'mount_point': r'D:\',
          'total_space_bytes': 1000202039296,
          'available_space_bytes': 557808861184,
          'used_space_bytes': 442393178112,
          'human_total': '931.5 GB',
          'human_available': '519.5 GB',
          'human_used': '412.0 GB',
          'usage_percentage': 44.2,
          'kind': 'HDD',
          'is_removable': false,
          'file_system': 'NTFS',
          'is_read_only': false,
          'recommended_workers': 2,
          'drive_badge': 'HDD · NTFS',
        },
        {
          'name': 'USB Flashdisk (E:)',
          'mount_point': r'E:\',
          'total_space_bytes': 62914560000,
          'available_space_bytes': 43164408064,
          'used_space_bytes': 19750151936,
          'human_total': '58.6 GB',
          'human_available': '40.2 GB',
          'human_used': '18.4 GB',
          'usage_percentage': 31.4,
          'kind': 'Unknown',
          'is_removable': true,
          'file_system': 'exFAT',
          'is_read_only': false,
          'recommended_workers': 1,
          'drive_badge': 'USB · exFAT',
        },
      ];

  List<Map<String, dynamic>> _demoVaultOptionsJson(List<String> sourcePaths) {
    final hasCSource = sourcePaths.isEmpty ||
        sourcePaths.any((p) => p.toUpperCase().startsWith('C:'));
    return [
      {
        'id': 'vault_d',
        'label': 'Vault Drive D:',
        'path': r'D:\.rapih_quarantine',
        'mount_point': r'D:\',
        'available_bytes': 557808861184,
        'human_available': '519.5 GB',
        'is_removable': false,
        'frees_source_space': hasCSource,
        'recommended': true,
      },
      {
        'id': 'vault_c',
        'label': 'Vault AppData C:',
        'path': r'C:\Users\Burhan\AppData\Local\RapihEuy\Quarantine',
        'mount_point': r'C:\',
        'available_bytes': 210000000000,
        'human_available': '195.5 GB',
        'is_removable': false,
        'frees_source_space': false,
        'recommended': false,
      },
    ];
  }

  Map<String, dynamic> _buildDemoScanStatus(_DemoScanJob job) {
    const workerSummary = 'SSD 6 worker · HDD 2 worker';
    if (job.cancelled) {
      return {
        'job_id': job.jobId,
        'status': 'cancelled',
        'phase': 'Pemindaian dibatalkan',
        'progress': job.lastProgress,
        'scanned_files': job.lastScannedFiles,
        'candidates_found': job.lastCandidatesFound,
        'reclaimable_bytes': job.lastReclaimableBytes,
        'human_reclaimable': formatBytes(job.lastReclaimableBytes),
        'worker_summary': workerSummary,
        'current_target': '',
        'error': null,
        'result': null,
      };
    }

    final elapsedMs = DateTime.now().difference(job.startedAt).inMilliseconds;
    final fullResult = _mockScanResultJson(
      targets: job.targets,
      includeDuplicates: job.includeDuplicates,
    );
    final totalCandidates = fullResult['total_candidates'] as int;
    final totalBytes = fullResult['total_reclaimable_bytes'] as int;

    if (elapsedMs < 200) {
      job.lastProgress = 0.28;
      job.lastScannedFiles = 380;
      job.lastCandidatesFound = totalCandidates >= 2 ? 2 : totalCandidates;
      job.lastReclaimableBytes = (totalBytes * 0.15).round();
      return {
        'job_id': job.jobId,
        'status': 'running',
        'phase': 'Menyiapkan worker disk...',
        'progress': job.lastProgress,
        'scanned_files': job.lastScannedFiles,
        'candidates_found': job.lastCandidatesFound,
        'reclaimable_bytes': job.lastReclaimableBytes,
        'human_reclaimable': formatBytes(job.lastReclaimableBytes),
        'worker_summary': workerSummary,
        'current_target':
            job.targets?.first ?? r'C:\Users\Burhan\AppData\Local\Temp',
        'error': null,
        'result': null,
      };
    }

    if (elapsedMs < 400) {
      job.lastProgress = 0.62;
      job.lastScannedFiles = 940;
      job.lastCandidatesFound = totalCandidates >= 4 ? 4 : totalCandidates;
      job.lastReclaimableBytes = (totalBytes * 0.45).round();
      return {
        'job_id': job.jobId,
        'status': 'running',
        'phase': 'Memindai cache & file besar...',
        'progress': job.lastProgress,
        'scanned_files': job.lastScannedFiles,
        'candidates_found': job.lastCandidatesFound,
        'reclaimable_bytes': job.lastReclaimableBytes,
        'human_reclaimable': formatBytes(job.lastReclaimableBytes),
        'worker_summary': workerSummary,
        'current_target': r'C:\Users\Burhan\Downloads',
        'error': null,
        'result': null,
      };
    }

    if (elapsedMs < 600) {
      job.lastProgress = 0.88;
      job.lastScannedFiles = 1310;
      job.lastCandidatesFound = totalCandidates;
      job.lastReclaimableBytes = (totalBytes * 0.85).round();
      return {
        'job_id': job.jobId,
        'status': 'running',
        'phase': job.includeDuplicates
            ? 'Mencocokkan duplikat BLAKE3...'
            : 'Menghitung ringkasan kategori...',
        'progress': job.lastProgress,
        'scanned_files': job.lastScannedFiles,
        'candidates_found': job.lastCandidatesFound,
        'reclaimable_bytes': job.lastReclaimableBytes,
        'human_reclaimable': formatBytes(job.lastReclaimableBytes),
        'worker_summary': workerSummary,
        'current_target':
            r'C:\Users\Burhan\Downloads\Asset_Project_Final(1).zip',
        'error': null,
        'result': null,
      };
    }

    job.lastProgress = 1.0;
    job.lastScannedFiles = 1420;
    job.lastCandidatesFound = totalCandidates;
    job.lastReclaimableBytes = totalBytes;
    return {
      'job_id': job.jobId,
      'status': 'completed',
      'phase': 'Selesai',
      'progress': 1.0,
      'scanned_files': 1420,
      'candidates_found': totalCandidates,
      'reclaimable_bytes': totalBytes,
      'human_reclaimable': formatBytes(totalBytes),
      'worker_summary': workerSummary,
      'current_target': '',
      'error': null,
      'result': fullResult,
    };
  }

  List<Map<String, dynamic>> _quarantineDemoFiles(
    List<String> files,
    String vaultRoot,
  ) {
    final mockByPath = <String, Map<String, dynamic>>{
      for (final item in _allDemoScanItems()) item['path'] as String: item,
    };
    final created = <Map<String, dynamic>>[];
    final nowIso = DateTime.now().toIso8601String();

    for (final filePath in files) {
      final meta = mockByPath[filePath];
      final filename = meta?['filename'] as String? ??
          filePath.split(RegExp(r'[/\\]')).last;
      final sizeBytes = (meta?['size_bytes'] as num?)?.toInt() ?? 1048576;
      final humanSize = meta?['human_size'] as String? ?? formatBytes(sizeBytes);
      final id = 'demo_quar_${DateTime.now().microsecondsSinceEpoch}_${created.length}';
      final entry = {
        'id': id,
        'original_path': filePath,
        'quarantine_path': '$vaultRoot\\${id}_$filename',
        'filename': filename,
        'size_bytes': sizeBytes,
        'human_size': humanSize,
        'quarantined_at': nowIso,
        'reason': meta?['reason'] as String? ?? 'Dipilih pengguna',
        'hash': meta?['hash'],
      };
      _demoQuarantineEntries.add(entry);
      created.add(entry);
    }
    return created;
  }

  Map<String, dynamic> _deleteDemoFiles(List<String> files) {
    final mockByPath = <String, Map<String, dynamic>>{
      for (final item in _allDemoScanItems()) item['path'] as String: item,
    };
    var freedBytes = 0;
    for (final path in files) {
      final meta = mockByPath[path];
      freedBytes += (meta?['size_bytes'] as num?)?.toInt() ?? 1048576;
    }
    return {
      'deleted_count': files.length,
      'skipped_count': 0,
      'freed_bytes': freedBytes,
      'human_freed': formatBytes(freedBytes),
      'deleted_paths': files,
      'errors': <String>[],
    };
  }

  Map<String, dynamic> _mockRelocateScanResultJson({String? destRoot}) {
    final root = (destRoot != null && destRoot.trim().isNotEmpty)
        ? destRoot.trim()
        : r'D:\RapihMoved';
    return {
      'target_drive_root': root,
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
          'source_path': r'C:\Users\Burhan\.rustup',
          'target_path': '$root\\DevCache\\Rustup',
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
          'source_path':
              r'C:\Users\Burhan\AppData\Local\Programs\Microsoft VS Code',
          'target_path': '$root\\Apps\\Microsoft VS Code',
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
          'source_path':
              r'C:\Users\Burhan\Downloads\Ubuntu_Desktop_24.04_LTS.iso',
          'target_path': '$root\\Files\\Downloads\\Ubuntu_Desktop_24.04_LTS.iso',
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
  }

  List<Map<String, dynamic>> _allDemoScanItems() => [
        {
          'id': 'large_1',
          'path': r'C:\Users\Burhan\Downloads\Ubuntu_Desktop_24.04_LTS.iso',
          'filename': 'Ubuntu_Desktop_24.04_LTS.iso',
          'size_bytes': 3432448320,
          'human_size': '3.20 GB',
          'category': 'LargeForgotten',
          'reason': '110 hari tak dibuka',
          'last_modified': '2026-08-08 14:02',
          'recommended_for_deletion': false,
        },
        {
          'id': 'dev_1',
          'path': r'C:\Users\Burhan\AppData\Local\Pub\Cache',
          'filename': 'Pub Cache (Flutter/Dart)',
          'size_bytes': 1120000000,
          'human_size': '1.04 GB',
          'category': 'DevCache',
          'reason': 'Cache paket dev aman dibersihkan',
          'last_modified': '2026-10-20 09:30',
          'recommended_for_deletion': true,
          'is_dir': true,
        },
        {
          'id': 'dup_1',
          'path': r'C:\Users\Burhan\Downloads\Asset_Project_Final(1).zip',
          'filename': 'Asset_Project_Final(1).zip',
          'size_bytes': 850000000,
          'human_size': '810.62 MB',
          'category': 'Duplicate',
          'reason': 'Sama dengan Asset_Project_Final.zip',
          'last_modified': '2026-11-02 16:40',
          'hash': 'c8a3f9e21...',
          'recommended_for_deletion': true,
        },
        {
          'id': 'app_1',
          'path': r'C:\Users\Burhan\AppData\Local\Google\Chrome\User Data\Default\Cache',
          'filename': 'Chrome Browser Cache',
          'size_bytes': 340000000,
          'human_size': '324.25 MB',
          'category': 'AppCache',
          'reason': 'Cache browser aman',
          'last_modified': '2026-12-01 08:15',
          'recommended_for_deletion': true,
          'is_dir': true,
        },
        {
          'id': 'temp_1',
          'path': r'C:\Users\Burhan\AppData\Local\Temp\chrome_installer_old.tmp',
          'filename': 'chrome_installer_old.tmp',
          'size_bytes': 145000000,
          'human_size': '138.28 MB',
          'category': 'WindowsTemp',
          'reason': 'Usia 45 hari',
          'last_modified': '2026-10-12 11:20',
          'recommended_for_deletion': true,
        },
        {
          'id': 'inst_1',
          'path': r'C:\Users\Burhan\Downloads\VSCodeUserSetup-x64-1.92.0.exe',
          'filename': 'VSCodeUserSetup-x64-1.92.0.exe',
          'size_bytes': 102400000,
          'human_size': '97.66 MB',
          'category': 'OldInstaller',
          'reason': 'Diunduh 62 hari lalu',
          'last_modified': '2026-09-25 09:14',
          'recommended_for_deletion': true,
        },
      ];

  Map<String, dynamic> _mockScanResultJson({
    List<String>? targets,
    bool includeDuplicates = true,
  }) {
    var items = _allDemoScanItems().where((item) {
      if (!includeDuplicates && item['category'] == 'Duplicate') return false;
      return true;
    }).toList();

    // If user scanned non-C drives explicitly in demo mode, show realistic custom items too
    if (targets != null &&
        targets.isNotEmpty &&
        !targets.any((t) => t.toUpperCase().startsWith('C:'))) {
      final firstTarget = targets.first;
      items = [
        {
          'id': 'ext_dup_1',
          'path': '$firstTarget\\Backup_Lama\\Archive_2025(1).zip',
          'filename': 'Archive_2025(1).zip',
          'size_bytes': 640000000,
          'human_size': '610.35 MB',
          'category': 'Duplicate',
          'reason': 'Duplikat identik di folder target',
          'last_modified': '2026-09-18 10:05',
          'hash': 'a92d11b40...',
          'recommended_for_deletion': true,
        },
        {
          'id': 'ext_large_1',
          'path': '$firstTarget\\Raw_Video_Export.mp4',
          'filename': 'Raw_Video_Export.mp4',
          'size_bytes': 1420000000,
          'human_size': '1.32 GB',
          'category': 'LargeForgotten',
          'reason': '95 hari tak dibuka',
          'last_modified': '2026-08-22 19:45',
          'recommended_for_deletion': false,
          'media_type': 'video',
        },
      ].where((item) {
        if (!includeDuplicates && item['category'] == 'Duplicate') return false;
        return true;
      }).toList();
    }

    final totalBytes = items.fold<int>(
      0,
      (sum, item) => sum + ((item['size_bytes'] as num?)?.toInt() ?? 0),
    );

    final parsedForBreakdown = items.map(ScannedFile.fromJson).toList();
    final breakdownJson = buildCategoryBreakdown(parsedForBreakdown)
        .map((c) => {
              'category': c.category.name,
              'label': c.label,
              'count': c.count,
              'total_bytes': c.totalBytes,
              'human_size': c.humanSize,
            })
        .toList();

    return {
      'total_scanned_files': 1420,
      'total_candidates': items.length,
      'total_reclaimable_bytes': totalBytes,
      'human_reclaimable': formatBytes(totalBytes),
      'scan_duration_ms': 620,
      'category_breakdown': breakdownJson,
      'worker_summary': 'SSD 6 worker · HDD 2 worker',
      'scanned_targets': targets ?? [r'C:\'],
      'items': items,
    };
  }

  Map<String, dynamic> _mockOrganizeResultJson() => {
        'total_items': 3,
        'items': [
          {
            'source_path': r'C:\Users\Burhan\Downloads\Laporan_Keuangan_Q3.pdf',
            'filename': 'Laporan_Keuangan_Q3.pdf',
            'target_folder_name': 'Documents',
            'target_path':
                r'C:\Users\Burhan\Downloads\Documents\Laporan_Keuangan_Q3.pdf',
            'category': 'Dokumen',
            'size_bytes': 2400000,
            'human_size': '2.29 MB',
          },
          {
            'source_path': r'C:\Users\Burhan\Downloads\Screenshot_2026_Banner.png',
            'filename': 'Screenshot_2026_Banner.png',
            'target_folder_name': 'Images',
            'target_path':
                r'C:\Users\Burhan\Downloads\Images\Screenshot_2026_Banner.png',
            'category': 'Gambar',
            'size_bytes': 1800000,
            'human_size': '1.72 MB',
          },
          {
            'source_path': r'C:\Users\Burhan\Downloads\NodeJS_v22_Setup.msi',
            'filename': 'NodeJS_v22_Setup.msi',
            'target_folder_name': 'Setups',
            'target_path':
                r'C:\Users\Burhan\Downloads\Setups\NodeJS_v22_Setup.msi',
            'category': 'Installer & Setup',
            'size_bytes': 35000000,
            'human_size': '33.38 MB',
          },
        ],
      };

  Map<String, dynamic> _demoMcpStatusJson() {
    const exePath =
        r'D:\Projek\2026\rapih-euy\rapih_engine\target\release\rapih_engine.exe';
    const configPath = r'C:\Users\User\.gemini\config\mcp_config.json';
    const configSnippet = '''{
  "mcpServers": {
    "rapih-euy": {
      "command": "D:\\\\Projek\\\\2026\\\\rapih-euy\\\\rapih_engine\\\\target\\\\release\\\\rapih_engine.exe",
      "args": ["--mcp"]
    }
  }
}''';
    return {
      'server_name': 'rapih-euy',
      'executable_path': exePath,
      'args': ['--mcp'],
      'config_path': configPath,
      'installed_in_antigravity': _demoMcpInstalled,
      'path_matches_current': _demoMcpInstalled,
      'config_snippet': configSnippet,
      'tools': [
        {
          'name': 'disk_info',
          'description': 'Cek daftar drive terpasang, kapasitas, dan ruang kosong',
          'read_only': true,
          'destructive': false,
        },
        {
          'name': 'scan_storage',
          'description': 'Pindai cache, file besar, dan duplikat BLAKE3',
          'read_only': true,
          'destructive': false,
        },
        {
          'name': 'scan_organizer',
          'description': 'Pratinjau rencana Auto-Rapih folder berdasarkan kategori',
          'read_only': true,
          'destructive': false,
        },
        {
          'name': 'execute_organize',
          'description': 'Jalankan pemindahan file Auto-Rapih sesuai rencana',
          'read_only': false,
          'destructive': false,
        },
        {
          'name': 'quarantine_files',
          'description': 'Pindahkan file terpilih secara aman ke Vault Karantina',
          'read_only': false,
          'destructive': false,
        },
        {
          'name': 'list_quarantine',
          'description': 'Lihat daftar file di dalam Vault Karantina',
          'read_only': true,
          'destructive': false,
        },
        {
          'name': 'restore_files',
          'description': 'Pulihkan file dari karantina ke lokasi asalnya',
          'read_only': false,
          'destructive': false,
        },
        {
          'name': 'scan_relocate',
          'description': 'Pindai kandidat relokasi Junction ke drive NTFS lain',
          'read_only': true,
          'destructive': false,
        },
        {
          'name': 'execute_relocate',
          'description': 'Pindahkan folder/aplikasi ke drive lain dengan Junction',
          'read_only': false,
          'destructive': false,
        },
        {
          'name': 'delete_files',
          'description': 'Hapus permanen file terpilih (tidak dapat dikembalikan)',
          'read_only': false,
          'destructive': true,
        },
      ],
    };
  }
}

class _DemoScanJob {
  final String jobId;
  final List<String>? targets;
  final bool includeDuplicates;
  final DateTime startedAt;
  bool cancelled = false;
  double lastProgress = 0.0;
  int lastScannedFiles = 0;
  int lastCandidatesFound = 0;
  int lastReclaimableBytes = 0;

  _DemoScanJob({
    required this.jobId,
    required this.targets,
    required this.includeDuplicates,
    required this.startedAt,
  });
}
