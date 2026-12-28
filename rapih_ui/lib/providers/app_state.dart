import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/engine_models.dart';
import '../services/rust_engine_service.dart';

class AppState extends ChangeNotifier {
  final RustEngineService _engine = RustEngineService();
  bool _disposed = false;

  int _currentNavIndex = 0;
  int get currentNavIndex => _currentNavIndex;

  List<DiskStats> _disks = [];
  List<DiskStats> get disks => _disks;

  String? _activeDiskMount;
  String? get activeDiskMount => activeDisk?.mountPoint;
  DiskStats? get activeDisk {
    if (_disks.isEmpty) return null;
    if (_activeDiskMount != null) {
      for (final d in _disks) {
        if (d.mountPoint.toLowerCase() == _activeDiskMount!.toLowerCase()) {
          return d;
        }
      }
    }
    return _disks.first;
  }

  final List<String> _selectedScanDrives = [];
  List<String> get selectedScanDrives => List.unmodifiable(_selectedScanDrives);

  final List<String> _customScanFolders = [];
  List<String> get customScanFolders => List.unmodifiable(_customScanFolders);

  Set<String> get selectedScanTargets => {
        ..._selectedScanDrives,
        ..._customScanFolders,
      };

  ScanResult? _scanResult;
  ScanResult? get scanResult => _scanResult;

  ScanJobStatus? _activeScanJob;
  ScanJobStatus? get activeScanJob => _activeScanJob;

  bool _isScanning = false;
  bool get isScanning => _isScanning;

  bool _isCancellingScan = false;
  bool get isCancellingScan => _isCancellingScan;

  bool _includeDuplicatesScan = true;
  bool get includeDuplicatesScan => _includeDuplicatesScan;

  OrganizeResult? _organizeResult;
  OrganizeResult? get organizeResult => _organizeResult;

  bool _isOrganizing = false;
  bool get isOrganizing => _isOrganizing;

  QuarantineIndex? _quarantineIndex;
  QuarantineIndex? get quarantineIndex => _quarantineIndex;

  List<QuarantineVaultOption> _quarantineVaultOptions = [];
  List<QuarantineVaultOption> get quarantineVaultOptions =>
      List.unmodifiable(_quarantineVaultOptions);

  String? _selectedVaultRoot;
  String? get selectedVaultRoot => _selectedVaultRoot;

  FileCategory? _selectedCategoryFilter;
  FileCategory? get selectedCategoryFilter => _selectedCategoryFilter;

  String _sortBy = 'size_desc'; // 'size_desc', 'age_desc', 'name_asc', 'category'
  String get sortBy => _sortBy;

  String _searchQuery = '';
  String get searchQuery => _searchQuery;

  bool get isEngineLive => _engine.isLive;

  String _organizeTarget = 'downloads';
  String get organizeTarget => _organizeTarget;

  RelocateScanResult? _relocateResult;
  RelocateScanResult? get relocateResult => _relocateResult;

  List<RelocateMovedRecord> _relocatedHistory = [];
  List<RelocateMovedRecord> get relocatedHistory => _relocatedHistory;

  bool _isScanningRelocate = false;
  bool get isScanningRelocate => _isScanningRelocate;

  bool _isMovingRelocate = false;
  bool get isMovingRelocate => _isMovingRelocate;

  bool _autoLinkPath = true;
  bool get autoLinkPath => _autoLinkPath;

  String _relocateDestRoot = r'D:\RapihMoved';
  String get relocateDestRoot => _relocateDestRoot;
  bool _hasCustomRelocateDest = false;

  RelocateCategory? _relocateFilter;
  RelocateCategory? get relocateFilter => _relocateFilter;

  String _relocateSearchQuery = '';
  String get relocateSearchQuery => _relocateSearchQuery;

  String? _lastError;
  String? get lastError => _lastError;

  List<String> _lastErrorDetails = [];
  List<String> get lastErrorDetails => List.unmodifiable(_lastErrorDetails);

  AppState({bool autoInit = true}) {
    if (autoInit) {
      init();
    }
  }

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _engine.dispose();
    super.dispose();
  }

  void clearError() {
    if (_lastError != null || _lastErrorDetails.isNotEmpty) {
      _lastError = null;
      _lastErrorDetails = [];
      notifyListeners();
    }
  }

  void _setError(Object error) {
    _lastError = _friendlyError(error);
    _lastErrorDetails = [];
    notifyListeners();
  }

  String _friendlyError(Object error) {
    final msg = error.toString().trim();
    if (msg.startsWith('Exception: ')) {
      return msg.substring('Exception: '.length);
    }
    return msg.isEmpty ? 'Terjadi kesalahan pada operasi engine.' : msg;
  }

  Future<void> init() async {
    await _engine.initEngine();
    await refreshDiskStats();
    await Future.wait([
      refreshQuarantine(),
      refreshRelocatedHistory(),
      runQuickScan(),
      scanRelocate(),
    ]);
  }

  void setNavIndex(int index) {
    if (_currentNavIndex == index) return;
    _currentNavIndex = index;
    notifyListeners();
  }

  void setActiveDisk(String mountPoint) {
    _activeDiskMount = mountPoint;
    notifyListeners();
  }

  void toggleScanDrive(String mountPoint) {
    final existingIdx = _selectedScanDrives.indexWhere(
      (d) => d.toLowerCase() == mountPoint.toLowerCase(),
    );
    if (existingIdx >= 0) {
      _selectedScanDrives.removeAt(existingIdx);
    } else {
      _selectedScanDrives.add(mountPoint);
      _activeDiskMount = mountPoint;
    }
    notifyListeners();
  }

  void selectSingleDrive(String mountPoint) {
    _selectedScanDrives
      ..clear()
      ..add(mountPoint);
    _activeDiskMount = mountPoint;
    notifyListeners();
  }

  Future<String?> addCustomScanFolder() async {
    clearError();
    try {
      final picked = await _engine.pickFolder();
      if (picked == null || picked.trim().isEmpty) return null;
      final clean = picked.trim();
      final exists = _customScanFolders.any(
        (p) => p.toLowerCase() == clean.toLowerCase(),
      );
      if (!exists) {
        _customScanFolders.add(clean);
        notifyListeners();
      }
      return clean;
    } catch (e) {
      _setError(e);
      return null;
    }
  }

  void removeCustomScanFolder(String path) {
    _customScanFolders.removeWhere(
      (p) => p.toLowerCase() == path.toLowerCase(),
    );
    notifyListeners();
  }

  void clearCustomScanTargets() {
    _customScanFolders.clear();
    _selectedScanDrives.clear();
    if (_disks.isNotEmpty) {
      _selectedScanDrives.add(_disks.first.mountPoint);
      _activeDiskMount = _disks.first.mountPoint;
    }
    notifyListeners();
  }

  void setIncludeDuplicatesScan(bool value) {
    if (_includeDuplicatesScan == value) return;
    _includeDuplicatesScan = value;
    notifyListeners();
  }

  void setCategoryFilter(FileCategory? category) {
    _selectedCategoryFilter = category;
    notifyListeners();
  }

  void setSortBy(String sort) {
    _sortBy = sort;
    notifyListeners();
  }

  void setSearchQuery(String q) {
    _searchQuery = q.toLowerCase();
    notifyListeners();
  }

  Future<void> refreshDiskStats() async {
    try {
      final fetched = await _engine.getDiskStats();
      _disks = fetched;

      if (_disks.isNotEmpty) {
        final mountSet = _disks.map((d) => d.mountPoint.toLowerCase()).toSet();
        if (_activeDiskMount == null ||
            !mountSet.contains(_activeDiskMount!.toLowerCase())) {
          _activeDiskMount = _disks.first.mountPoint;
        }
        _selectedScanDrives.removeWhere(
          (m) => !mountSet.contains(m.toLowerCase()),
        );
        if (_selectedScanDrives.isEmpty && _customScanFolders.isEmpty) {
          _selectedScanDrives.add(_disks.first.mountPoint);
        }

        if (!_hasCustomRelocateDest && validRelocateDestDrives.isNotEmpty) {
          final preferredMount = validRelocateDestDrives.first.mountPoint;
          final normalizedMount = preferredMount.endsWith('\\')
              ? preferredMount
              : '$preferredMount\\';
          _relocateDestRoot = '${normalizedMount}RapihMoved';
        }
      }
      notifyListeners();
    } catch (e) {
      _setError(e);
    }
  }

  Future<void> refreshQuarantine() async {
    try {
      _quarantineIndex = await _engine.listQuarantine();
      notifyListeners();
    } catch (e) {
      _setError(e);
    }
  }

  List<String>? _resolveScanTargetsForRun(List<String>? targetsOverride) {
    if (targetsOverride != null) {
      return targetsOverride.isEmpty ? null : targetsOverride;
    }

    if (_customScanFolders.isEmpty) {
      if (_selectedScanDrives.isEmpty) {
        return null;
      }
      if (_selectedScanDrives.length == 1 &&
          _selectedScanDrives.first.toUpperCase().startsWith('C:')) {
        return null;
      }
    }

    final combined = <String>[
      ..._selectedScanDrives,
      ..._customScanFolders,
    ];
    return combined.isEmpty ? null : combined;
  }

  Future<void> runQuickScan({List<String>? targetsOverride}) async {
    if (_isScanning) return;

    _isScanning = true;
    _isCancellingScan = false;
    _lastError = null;
    _activeScanJob = null;
    notifyListeners();

    try {
      final targets = _resolveScanTargetsForRun(targetsOverride);
      final jobId = await _engine.startScan(
        targets: targets,
        includeDuplicates: _includeDuplicatesScan,
      );

      while (!_disposed && _isScanning) {
        final status = await _engine.getScanStatus(jobId);
        _activeScanJob = status;

        if (status.isCompleted) {
          if (status.result != null) {
            _scanResult = status.result;
          }
          break;
        }
        if (status.isCancelled) {
          break;
        }
        if (status.isFailed) {
          _lastError = status.error ?? 'Pemindaian gagal dijalankan.';
          break;
        }

        notifyListeners();
        await Future<void>.delayed(const Duration(milliseconds: 180));
      }
    } catch (e) {
      _lastError = _friendlyError(e);
    } finally {
      _isScanning = false;
      _isCancellingScan = false;
      notifyListeners();
    }
  }

  Future<void> cancelQuickScan() async {
    final job = _activeScanJob;
    if (!_isScanning || job == null || _isCancellingScan) return;

    _isCancellingScan = true;
    notifyListeners();
    try {
      await _engine.cancelScan(job.jobId);
    } catch (e) {
      _lastError = _friendlyError(e);
      notifyListeners();
    }
  }

  Future<void> scanOrganizer([String? customPath]) async {
    if (customPath != null && customPath.trim().isNotEmpty) {
      _organizeTarget = customPath.trim();
    }
    _isOrganizing = true;
    _lastError = null;
    notifyListeners();

    try {
      _organizeResult = await _engine.scanOrganizer(path: _organizeTarget);
    } catch (e) {
      _lastError = _friendlyError(e);
    } finally {
      _isOrganizing = false;
      notifyListeners();
    }
  }

  Future<String?> browseOrganizerFolder() async {
    clearError();
    try {
      final isPreset =
          ['downloads', 'desktop', 'documents'].contains(_organizeTarget);
      final picked = await _engine.pickFolder(
        initialDir: isPreset ? null : _organizeTarget,
      );
      if (picked != null && picked.trim().isNotEmpty) {
        await scanOrganizer(picked.trim());
        return picked.trim();
      }
      return null;
    } catch (e) {
      _setError(e);
      return null;
    }
  }

  void toggleFileSelection(ScannedFile file) {
    file.isSelected = !file.isSelected;
    notifyListeners();
  }

  void toggleAllVisibleFiles(bool select) {
    if (_scanResult == null) return;
    for (final f in filteredFiles) {
      f.isSelected = select;
    }
    notifyListeners();
  }

  void toggleAllFileSelection(bool select) => toggleAllVisibleFiles(select);

  void selectRecommendedFiles() {
    if (_scanResult == null) return;
    for (final f in _scanResult!.items) {
      f.isSelected = f.recommendedForDeletion;
    }
    notifyListeners();
  }

  void clearHiddenSelections() {
    if (_scanResult == null) return;
    final visibleIds = filteredFiles.map((f) => f.id).toSet();
    for (final f in _scanResult!.items) {
      if (!visibleIds.contains(f.id)) {
        f.isSelected = false;
      }
    }
    notifyListeners();
  }

  Future<bool> openFileInOs(String path) => _engine.openFile(path);

  void toggleOrganizeItem(OrganizePlanItem item) {
    item.isSelected = !item.isSelected;
    notifyListeners();
  }

  void toggleQuarantineItem(QuarantineEntry entry) {
    entry.isSelected = !entry.isSelected;
    notifyListeners();
  }

  List<ScannedFile> get filteredFiles {
    if (_scanResult == null) return [];
    final list = _scanResult!.items.where((f) {
      if (_selectedCategoryFilter != null &&
          f.category != _selectedCategoryFilter) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        return f.filename.toLowerCase().contains(_searchQuery) ||
            f.path.toLowerCase().contains(_searchQuery);
      }
      return true;
    }).toList();

    switch (_sortBy) {
      case 'size_desc':
        list.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
        break;
      case 'age_desc':
        list.sort(_compareAgeDesc);
        break;
      case 'name_asc':
        list.sort(
          (a, b) => a.filename.toLowerCase().compareTo(b.filename.toLowerCase()),
        );
        break;
      case 'category':
        list.sort((a, b) => a.category.label.compareTo(b.category.label));
        break;
    }
    return list;
  }

  int _compareAgeDesc(ScannedFile a, ScannedFile b) {
    final aDate = _parseModifiedDate(a.lastModified);
    final bDate = _parseModifiedDate(b.lastModified);
    if (aDate != null && bDate != null) {
      return aDate.compareTo(bDate);
    }
    if (aDate != null) return -1;
    if (bDate != null) return 1;

    final aDays = _extractAgeDays(a.reason);
    final bDays = _extractAgeDays(b.reason);
    if (aDays != null && bDays != null) {
      return bDays.compareTo(aDays);
    }
    if (aDays != null) return -1;
    if (bDays != null) return 1;
    return b.sizeBytes.compareTo(a.sizeBytes);
  }

  DateTime? _parseModifiedDate(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final normalized = raw.trim().replaceFirst(' ', 'T');
    return DateTime.tryParse(normalized);
  }

  int? _extractAgeDays(String reason) {
    final match = RegExp(r'(\d+)\s*hari').firstMatch(reason.toLowerCase());
    if (match == null) return null;
    return int.tryParse(match.group(1) ?? '');
  }

  int get selectedFilesCount =>
      _scanResult?.items.where((f) => f.isSelected).length ?? 0;

  int get visibleSelectedCount =>
      filteredFiles.where((f) => f.isSelected).length;

  bool get areAllVisibleSelected =>
      filteredFiles.isNotEmpty && filteredFiles.every((f) => f.isSelected);

  int get selectedFilesTotalBytes => _scanResult?.items
          .where((f) => f.isSelected)
          .fold<int>(0, (sum, f) => sum + f.sizeBytes) ??
      0;

  String get selectedFilesHumanBytes => formatBytes(selectedFilesTotalBytes);

  Future<void> loadQuarantineVaultsForSelection({
    List<String>? pathsOverride,
  }) async {
    clearError();
    try {
      final paths = pathsOverride ??
          _scanResult?.items
              .where((f) => f.isSelected)
              .map((f) => f.path)
              .toList() ??
          const <String>[];
      final options = await _engine.listQuarantineVaults(
        sourcePaths: paths.isEmpty ? null : paths,
      );
      _quarantineVaultOptions = options;
      if (options.isNotEmpty) {
        final stillValid = _selectedVaultRoot != null &&
            options.any((o) => o.path == _selectedVaultRoot);
        if (!stillValid) {
          QuarantineVaultOption? recommended;
          for (final opt in options) {
            if (opt.recommended) {
              recommended = opt;
              break;
            }
          }
          _selectedVaultRoot = (recommended ?? options.first).path;
        }
      }
      notifyListeners();
    } catch (e) {
      _setError(e);
    }
  }

  void setSelectedVaultRoot(String? root) {
    _selectedVaultRoot = root;
    notifyListeners();
  }

  void _recalculateScanResultAfterRemoval(Set<String> removedPaths) {
    final current = _scanResult;
    if (current == null || removedPaths.isEmpty) return;

    final removedItems =
        current.items.where((f) => removedPaths.contains(f.path)).toList();
    if (removedItems.isEmpty) return;

    final remainingItems =
        current.items.where((f) => !removedPaths.contains(f.path)).toList();
    final removedCount = removedItems.length;
    final removedBytes =
        removedItems.fold<int>(0, (sum, f) => sum + f.sizeBytes);

    final wasTruncated = current.totalCandidates > current.items.length;
    final nextTotalCandidates = wasTruncated
        ? (current.totalCandidates - removedCount)
            .clamp(0, current.totalCandidates)
        : remainingItems.length;
    final nextTotalBytes = wasTruncated
        ? (current.totalReclaimableBytes - removedBytes)
            .clamp(0, current.totalReclaimableBytes)
        : remainingItems.fold<int>(0, (sum, f) => sum + f.sizeBytes);

    List<CategorySummary> nextBreakdown;
    if (wasTruncated && current.categoryBreakdown.isNotEmpty) {
      final removedCountByCat = <FileCategory, int>{};
      final removedBytesByCat = <FileCategory, int>{};
      for (final item in removedItems) {
        removedCountByCat[item.category] =
            (removedCountByCat[item.category] ?? 0) + 1;
        removedBytesByCat[item.category] =
            (removedBytesByCat[item.category] ?? 0) + item.sizeBytes;
      }
      nextBreakdown = current.categoryBreakdown
          .map((summary) {
            final nextCount =
                (summary.count - (removedCountByCat[summary.category] ?? 0))
                    .clamp(0, summary.count);
            final nextCatBytes = (summary.totalBytes -
                    (removedBytesByCat[summary.category] ?? 0))
                .clamp(0, summary.totalBytes);
            return CategorySummary(
              category: summary.category,
              label: summary.label,
              count: nextCount,
              totalBytes: nextCatBytes,
              humanSize: formatBytes(nextCatBytes),
            );
          })
          .where((s) => s.count > 0)
          .toList()
        ..sort((a, b) => b.totalBytes.compareTo(a.totalBytes));
    } else {
      nextBreakdown = buildCategoryBreakdown(remainingItems);
    }

    _scanResult = ScanResult(
      totalScannedFiles: current.totalScannedFiles,
      totalCandidates: nextTotalCandidates,
      totalReclaimableBytes: nextTotalBytes,
      humanReclaimable: formatBytes(nextTotalBytes),
      items: remainingItems,
      scanDurationMs: current.scanDurationMs,
      categoryBreakdown: nextBreakdown,
      workerSummary: current.workerSummary,
      scannedTargets: current.scannedTargets,
    );
  }

  Future<int> quarantineSelectedFiles({String? vaultRoot}) async {
    if (_scanResult == null) return 0;
    final selected = _scanResult!.items.where((f) => f.isSelected).toList();
    if (selected.isEmpty) return 0;

    clearError();
    try {
      final paths = selected.map((f) => f.path).toList();
      final effectiveVaultRoot = vaultRoot ?? _selectedVaultRoot;
      final entries = await _engine.quarantineFiles(
        paths,
        vaultRoot: effectiveVaultRoot,
      );

      final movedSet = entries.map((e) => e.originalPath).toSet();
      if (movedSet.isNotEmpty) {
        _recalculateScanResultAfterRemoval(movedSet);
      } else if (!_engine.isLive) {
        _recalculateScanResultAfterRemoval(paths.toSet());
      }

      await refreshQuarantine();
      await refreshDiskStats();
      notifyListeners();
      return entries.isNotEmpty ? entries.length : (_engine.isLive ? 0 : selected.length);
    } catch (e) {
      _setError(e);
      return 0;
    }
  }

  Future<DirectDeleteResult> deleteSelectedFilesDirectly() async {
    if (_scanResult == null) {
      return DirectDeleteResult(
        deletedCount: 0,
        skippedCount: 0,
        freedBytes: 0,
        humanFreed: '0 B',
        deletedPaths: [],
        errors: [],
      );
    }
    final selected = _scanResult!.items.where((f) => f.isSelected).toList();
    if (selected.isEmpty) {
      return DirectDeleteResult(
        deletedCount: 0,
        skippedCount: 0,
        freedBytes: 0,
        humanFreed: '0 B',
        deletedPaths: [],
        errors: [],
      );
    }

    clearError();
    try {
      final paths = selected.map((f) => f.path).toList();
      final result = await _engine.deleteFilesDirectly(paths);
      final deletedSet = result.deletedPaths.toSet();
      _recalculateScanResultAfterRemoval(deletedSet);

      if (result.errors.isNotEmpty) {
        _lastErrorDetails = List<String>.from(result.errors);
        if (result.deletedCount > 0) {
          _lastError =
              '${result.deletedCount} item dihapus (${result.humanFreed}) · ${result.errors.length} item terkunci aplikasi lain dilewati.';
        } else {
          _lastError =
              '${result.errors.length} item sedang dipakai aplikasi lain dan tidak dapat dihapus.';
        }
      }

      await refreshDiskStats();
      notifyListeners();
      return result;
    } catch (e) {
      final msg = _friendlyError(e);
      _lastError = msg;
      notifyListeners();
      return DirectDeleteResult(
        deletedCount: 0,
        skippedCount: selected.length,
        freedBytes: 0,
        humanFreed: '0 B',
        deletedPaths: [],
        errors: [msg],
      );
    }
  }

  Future<int> executeOrganize() async {
    if (_organizeResult == null) return 0;
    final selected = _organizeResult!.items.where((i) => i.isSelected).toList();
    if (selected.isEmpty) return 0;

    clearError();
    try {
      final count = await _engine.executeOrganize(selected);
      final remaining =
          _organizeResult!.items.where((i) => !i.isSelected).toList();
      _organizeResult = OrganizeResult(
        totalItems: remaining.length,
        items: remaining,
      );
      notifyListeners();
      return count;
    } catch (e) {
      _setError(e);
      return 0;
    }
  }

  Future<int> restoreSelectedQuarantine() async {
    if (_quarantineIndex == null) return 0;
    final selected =
        _quarantineIndex!.entries.where((e) => e.isSelected).toList();
    if (selected.isEmpty) return 0;

    clearError();
    try {
      final ids = selected.map((e) => e.id).toList();
      final count = await _engine.restoreFiles(ids);
      await refreshQuarantine();
      await refreshDiskStats();
      return count;
    } catch (e) {
      _setError(e);
      return 0;
    }
  }

  Future<int> purgeSelectedQuarantine() async {
    if (_quarantineIndex == null) return 0;
    final selected =
        _quarantineIndex!.entries.where((e) => e.isSelected).toList();
    if (selected.isEmpty) return 0;

    clearError();
    try {
      final ids = selected.map((e) => e.id).toList();
      final count = await _engine.purgeFiles(ids);
      await refreshQuarantine();
      await refreshDiskStats();
      return count;
    } catch (e) {
      _setError(e);
      return 0;
    }
  }

  List<DiskStats> get validRelocateDestDrives =>
      _disks.where((d) => d.isFixedNonOsNtfs).toList();

  String? validateRelocateDestination(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) {
      return 'Folder tujuan relokasi tidak boleh kosong.';
    }
    final upper = trimmed.toUpperCase();
    if (upper.startsWith('C:')) {
      return 'Tujuan relokasi tidak boleh berada di drive sistem (C:).';
    }

    for (final disk in _disks) {
      final mountUpper = disk.mountPoint.toUpperCase();
      final matchesMount = mountUpper.isNotEmpty && upper.startsWith(mountUpper);
      final matchesLetter = mountUpper.length >= 2 &&
          upper.length >= 2 &&
          mountUpper[1] == ':' &&
          upper[1] == ':' &&
          mountUpper[0] == upper[0];
      if (matchesMount || matchesLetter) {
        if (disk.isRemovable) {
          return 'Drive ${disk.mountPoint} adalah media lepas-pasang (USB). Relokasi Junction hanya aman ke drive internal NTFS.';
        }
        if (disk.isReadOnly) {
          return 'Drive ${disk.mountPoint} bersifat hanya-baca (read-only).';
        }
        if (disk.fileSystem.toUpperCase() != 'NTFS') {
          return 'Drive ${disk.mountPoint} berformat ${disk.fileSystem}. Relokasi Junction membutuhkan drive NTFS.';
        }
      }
    }
    return null;
  }

  void setAutoLinkPath(bool enabled) {
    _autoLinkPath = enabled;
    notifyListeners();
  }

  void setRelocateFilter(RelocateCategory? category) {
    _relocateFilter = category;
    notifyListeners();
  }

  void setRelocateSearchQuery(String q) {
    _relocateSearchQuery = q.toLowerCase();
    notifyListeners();
  }

  Future<String?> browseRelocateDestFolder() async {
    clearError();
    try {
      final picked = await _engine.pickFolder(initialDir: _relocateDestRoot);
      if (picked == null || picked.trim().isEmpty) return null;
      final clean = picked.trim();
      final validationError = validateRelocateDestination(clean);
      if (validationError != null) {
        _lastError = validationError;
        notifyListeners();
        return null;
      }
      await scanRelocate(clean);
      return clean;
    } catch (e) {
      _setError(e);
      return null;
    }
  }

  Future<void> scanRelocate([String? customDestRoot]) async {
    if (customDestRoot != null && customDestRoot.trim().isNotEmpty) {
      final candidate = customDestRoot.trim();
      final validationError = validateRelocateDestination(candidate);
      if (validationError != null) {
        _lastError = validationError;
        notifyListeners();
        return;
      }
      _relocateDestRoot = candidate;
      _hasCustomRelocateDest = true;
    }
    _isScanningRelocate = true;
    _lastError = null;
    notifyListeners();

    try {
      _relocateResult = await _engine.scanRelocate(destRoot: _relocateDestRoot);
    } catch (e) {
      _lastError = _friendlyError(e);
    } finally {
      _isScanningRelocate = false;
      notifyListeners();
    }
  }

  Future<void> refreshRelocatedHistory() async {
    try {
      _relocatedHistory = await _engine.listRelocated();
      notifyListeners();
    } catch (e) {
      _setError(e);
    }
  }

  void toggleRelocateSelection(RelocateCandidate item) {
    item.isSelected = !item.isSelected;
    notifyListeners();
  }

  void toggleAllRelocateSelection(bool select) {
    if (_relocateResult == null) return;
    for (final item in filteredRelocateItems) {
      if (!select || !item.isRunning) {
        item.isSelected = select;
      }
    }
    notifyListeners();
  }

  List<RelocateCandidate> get filteredRelocateItems {
    if (_relocateResult == null) return [];
    return _relocateResult!.items.where((item) {
      if (_relocateFilter != null && item.category != _relocateFilter) {
        return false;
      }
      if (_relocateSearchQuery.isNotEmpty) {
        return item.name.toLowerCase().contains(_relocateSearchQuery) ||
            item.sourcePath.toLowerCase().contains(_relocateSearchQuery);
      }
      return true;
    }).toList();
  }

  int get selectedRelocateCount =>
      _relocateResult?.items.where((i) => i.isSelected).length ?? 0;

  int get selectedRelocateTotalBytes => _relocateResult?.items
          .where((i) => i.isSelected)
          .fold<int>(0, (sum, i) => sum + i.sizeBytes) ??
      0;

  String get selectedRelocateHumanBytes =>
      formatBytes(selectedRelocateTotalBytes);

  void _recalculateRelocateResultAfterMove(Set<String> movedPaths) {
    final current = _relocateResult;
    if (current == null || movedPaths.isEmpty) return;

    final movedItems =
        current.items.where((i) => movedPaths.contains(i.sourcePath)).toList();
    if (movedItems.isEmpty) return;

    final remaining =
        current.items.where((i) => !movedPaths.contains(i.sourcePath)).toList();
    final nextMovableBytes =
        remaining.fold<int>(0, (sum, i) => sum + i.sizeBytes);

    _relocateResult = RelocateScanResult(
      targetDriveRoot: current.targetDriveRoot,
      targetDriveAvailable: current.targetDriveAvailable,
      targetDriveFreeBytes: current.targetDriveFreeBytes,
      humanTargetFree: current.humanTargetFree,
      totalCandidates: remaining.length,
      totalMovableBytes: nextMovableBytes,
      humanMovable: formatBytes(nextMovableBytes),
      items: remaining,
    );
  }

  Future<RelocateExecuteResult> executeSelectedRelocate() async {
    if (_relocateResult == null) {
      return RelocateExecuteResult(
        movedCount: 0,
        skippedCount: 0,
        freedBytes: 0,
        humanFreed: '0 B',
        updatedPathsCount: 0,
        movedPaths: [],
        errors: [],
      );
    }

    final selected = _relocateResult!.items.where((i) => i.isSelected).toList();
    if (selected.isEmpty) {
      return RelocateExecuteResult(
        movedCount: 0,
        skippedCount: 0,
        freedBytes: 0,
        humanFreed: '0 B',
        updatedPathsCount: 0,
        movedPaths: [],
        errors: [],
      );
    }

    _isMovingRelocate = true;
    clearError();
    notifyListeners();

    try {
      final payload = selected
          .map((item) => RelocateMoveItem(
                sourcePath: item.sourcePath,
                targetPath: item.targetPath,
                isDir: item.isDir,
                autoLinkPath: item.isDir && _autoLinkPath,
                envVarName: item.envVarName,
              ))
          .toList();

      final result = await _engine.executeRelocate(payload);
      final movedSet = result.movedPaths.toSet();
      _recalculateRelocateResultAfterMove(movedSet);

      if (result.errors.isNotEmpty) {
        _lastErrorDetails = List<String>.from(result.errors);
        if (result.movedCount > 0) {
          _lastError =
              '${result.movedCount} item dipindah (${result.humanFreed}) · ${result.errors.length} item dilewati.';
        } else {
          _lastError = result.errors.first;
        }
      }

      await refreshDiskStats();
      await refreshRelocatedHistory();
      return result;
    } catch (e) {
      final msg = _friendlyError(e);
      _lastError = msg;
      return RelocateExecuteResult(
        movedCount: 0,
        skippedCount: selected.length,
        freedBytes: 0,
        humanFreed: '0 B',
        updatedPathsCount: 0,
        movedPaths: [],
        errors: [msg],
      );
    } finally {
      _isMovingRelocate = false;
      notifyListeners();
    }
  }

  Future<int> restoreRelocatedItems(List<String> ids) async {
    if (ids.isEmpty) return 0;
    clearError();
    try {
      final count = await _engine.restoreRelocated(ids);
      await refreshDiskStats();
      await refreshRelocatedHistory();
      await scanRelocate();
      return count;
    } catch (e) {
      _setError(e);
      return 0;
    }
  }
}
