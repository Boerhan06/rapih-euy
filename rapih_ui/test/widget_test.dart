import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rapih_ui/main.dart';
import 'package:rapih_ui/models/engine_models.dart';
import 'package:rapih_ui/providers/app_state.dart';
import 'package:rapih_ui/services/rust_engine_service.dart';
import 'package:rapih_ui/theme/app_theme.dart';
import 'package:rapih_ui/views/organizer_view.dart';
import 'package:rapih_ui/views/overview_view.dart';
import 'package:rapih_ui/views/quarantine_view.dart';
import 'package:rapih_ui/views/recommendations_view.dart';
import 'package:rapih_ui/views/relocate_view.dart';
import 'package:rapih_ui/widgets/file_candidate_card.dart';
import 'package:rapih_ui/widgets/motion_widgets.dart';
import 'package:rapih_ui/widgets/quarantine_dialog.dart';

class _TestAppState extends AppState {
  List<DiskStats> testDisks;
  ScanResult? testScanResult;
  RelocateScanResult? testRelocateResult;
  OrganizeResult? testOrganizeResult;
  QuarantineIndex? testQuarantineIndex;
  List<QuarantineVaultOption> testVaultOptions;
  String? testSelectedVaultRoot;
  String testRelocateDestRoot = r'D:\RapihMoved';
  String? testLastError;
  bool testIsScanning = false;
  Future<int> Function(String? vaultRoot)? onQuarantineSelectedFiles;
  Future<DirectDeleteResult> Function()? onDeleteSelectedFilesDirectly;

  _TestAppState({
    List<DiskStats>? disks,
    this.testScanResult,
    this.testRelocateResult,
    this.testOrganizeResult,
    this.testQuarantineIndex,
    List<QuarantineVaultOption>? vaultOptions,
    this.testIsScanning = false,
  })  : testDisks = disks ?? _defaultDisks(),
        testVaultOptions = vaultOptions ?? _defaultVaults(),
        super(autoInit: false) {
    if (testDisks.isNotEmpty) {
      selectSingleDrive(testDisks.first.mountPoint);
    }
    testSelectedVaultRoot =
        testVaultOptions.isNotEmpty ? testVaultOptions.first.path : null;
  }

  static List<DiskStats> _defaultDisks() => [
        DiskStats(
          name: 'SSD Internal (C:)',
          mountPoint: r'C:\',
          totalSpaceBytes: 512000000000,
          availableSpaceBytes: 210000000000,
          usedSpaceBytes: 302000000000,
          humanTotal: '476.8 GB',
          humanAvailable: '195.5 GB',
          humanUsed: '281.3 GB',
          usagePercentage: 59.0,
          kind: 'SSD',
          isRemovable: false,
          fileSystem: 'NTFS',
          isReadOnly: false,
          recommendedWorkers: 6,
          driveBadge: 'SSD · NTFS',
        ),
        DiskStats(
          name: 'HDD Internal (D:)',
          mountPoint: r'D:\',
          totalSpaceBytes: 1000202039296,
          availableSpaceBytes: 557808861184,
          usedSpaceBytes: 442393178112,
          humanTotal: '931.5 GB',
          humanAvailable: '519.5 GB',
          humanUsed: '412.0 GB',
          usagePercentage: 44.2,
          kind: 'HDD',
          isRemovable: false,
          fileSystem: 'NTFS',
          isReadOnly: false,
          recommendedWorkers: 2,
          driveBadge: 'HDD · NTFS',
        ),
        DiskStats(
          name: 'USB Flashdisk (E:)',
          mountPoint: r'E:\',
          totalSpaceBytes: 62914560000,
          availableSpaceBytes: 43164408064,
          usedSpaceBytes: 19750151936,
          humanTotal: '58.6 GB',
          humanAvailable: '40.2 GB',
          humanUsed: '18.4 GB',
          usagePercentage: 31.4,
          kind: 'Unknown',
          isRemovable: true,
          fileSystem: 'exFAT',
          isReadOnly: false,
          recommendedWorkers: 1,
          driveBadge: 'USB · exFAT',
        ),
      ];

  static List<QuarantineVaultOption> _defaultVaults() => const [
        QuarantineVaultOption(
          id: 'vault_d',
          label: 'Vault Drive D:',
          path: r'D:\.rapih_quarantine',
          mountPoint: r'D:\',
          availableBytes: 557808861184,
          humanAvailable: '519.5 GB',
          isRemovable: false,
          freesSourceSpace: true,
          recommended: true,
        ),
        QuarantineVaultOption(
          id: 'vault_c',
          label: 'Vault AppData C:',
          path: r'C:\Users\Burhan\AppData\Local\RapihEuy\Quarantine',
          mountPoint: r'C:\',
          availableBytes: 210000000000,
          humanAvailable: '195.5 GB',
          isRemovable: false,
          freesSourceSpace: false,
          recommended: false,
        ),
      ];

  static ScanResult buildRichScanResult() {
    final items = [
      ScannedFile(
        id: 'large_1',
        path: r'C:\Users\Test\Downloads\Ubuntu.iso',
        filename: 'Ubuntu.iso',
        sizeBytes: 3200000000,
        humanSize: '2.98 GB',
        category: FileCategory.largeForgotten,
        reason: '110 hari tak dibuka',
        lastModified: '2026-08-08 14:02',
        recommendedForDeletion: false,
        isSelected: false,
      ),
      ScannedFile(
        id: 'dev_1',
        path: r'C:\Users\Test\AppData\Local\Pub\Cache',
        filename: 'Pub Cache',
        sizeBytes: 1120000000,
        humanSize: '1.04 GB',
        category: FileCategory.devCache,
        reason: 'Cache paket dev aman dibersihkan',
        lastModified: '2026-10-20 09:30',
        recommendedForDeletion: true,
        isDir: true,
        isSelected: true,
      ),
      ScannedFile(
        id: 'dup_1',
        path: r'C:\Users\Test\Downloads\Asset(1).zip',
        filename: 'Asset(1).zip',
        sizeBytes: 850000000,
        humanSize: '810.62 MB',
        category: FileCategory.duplicate,
        reason: 'Duplikat identik',
        lastModified: '2026-11-02 16:40',
        hash: 'c8a3f9e21',
        recommendedForDeletion: true,
        isSelected: true,
      ),
      ScannedFile(
        id: 'app_1',
        path: r'C:\Users\Test\AppData\Local\Chrome\Cache',
        filename: 'Chrome Cache',
        sizeBytes: 340000000,
        humanSize: '324.25 MB',
        category: FileCategory.appCache,
        reason: 'Cache browser aman',
        lastModified: '2026-12-01 08:15',
        recommendedForDeletion: true,
        isDir: true,
        isSelected: true,
      ),
      ScannedFile(
        id: 'temp_1',
        path: r'C:\Users\Test\AppData\Local\Temp\old.tmp',
        filename: 'old.tmp',
        sizeBytes: 145000000,
        humanSize: '138.28 MB',
        category: FileCategory.windowsTemp,
        reason: 'Usia 45 hari',
        lastModified: '2026-10-12 11:20',
        recommendedForDeletion: true,
        isSelected: true,
      ),
      ScannedFile(
        id: 'arc_1',
        path: r'C:\Users\Test\Downloads\Bundle_2025.zip',
        filename: 'Bundle_2025.zip',
        sizeBytes: 220000000,
        humanSize: '209.8 MB',
        category: FileCategory.archives,
        reason: 'Arsip lama 80 hari',
        lastModified: '2026-09-10 10:00',
        recommendedForDeletion: false,
        isSelected: false,
      ),
      ScannedFile(
        id: 'ai_1',
        path: r'C:\Users\Test\.cache\huggingface\model.bin',
        filename: 'model.bin',
        sizeBytes: 640000000,
        humanSize: '610.35 MB',
        category: FileCategory.runtimeCache,
        reason: 'Cache runtime AI',
        lastModified: '2026-10-01 12:00',
        recommendedForDeletion: false,
        isSelected: false,
      ),
      ScannedFile(
        id: 'inst_1',
        path: r'C:\Users\Test\Downloads\VSCodeSetup.exe',
        filename: 'VSCodeSetup.exe',
        sizeBytes: 102400000,
        humanSize: '97.66 MB',
        category: FileCategory.oldInstaller,
        reason: 'Diunduh 62 hari lalu',
        lastModified: '2026-09-25 09:14',
        recommendedForDeletion: true,
        isSelected: true,
      ),
    ];

    final totalBytes = items.fold<int>(0, (sum, f) => sum + f.sizeBytes);
    return ScanResult(
      totalScannedFiles: 1420,
      totalCandidates: items.length,
      totalReclaimableBytes: totalBytes,
      humanReclaimable: formatBytes(totalBytes),
      items: items,
      scanDurationMs: 620,
      categoryBreakdown: buildCategoryBreakdown(items),
      workerSummary: 'SSD 6 worker · HDD 2 worker',
      scannedTargets: const [r'C:\'],
    );
  }

  static RelocateScanResult buildRelocateResult({String dest = r'D:\RapihMoved'}) {
    final items = [
      RelocateCandidate(
        id: 'dev_rustup',
        name: 'Rustup Toolchains',
        sourcePath: r'C:\Users\Test\.rustup',
        targetPath: '$dest\\DevCache\\Rustup',
        isDir: true,
        sizeBytes: 1549795328,
        humanSize: '1.44 GB',
        category: RelocateCategory.devCache,
        automationLabel: 'Junction + Env',
        envVarName: 'RUSTUP_HOME',
        isRunning: false,
      ),
      RelocateCandidate(
        id: 'app_vscode',
        name: 'Microsoft VS Code',
        sourcePath: r'C:\Users\Test\AppData\Local\Programs\Microsoft VS Code',
        targetPath: '$dest\\Apps\\Microsoft VS Code',
        isDir: true,
        sizeBytes: 419430400,
        humanSize: '400.0 MB',
        category: RelocateCategory.app,
        automationLabel: 'Junction + PATH',
        isRunning: true,
      ),
    ];
    final total = items.fold<int>(0, (s, i) => s + i.sizeBytes);
    return RelocateScanResult(
      targetDriveRoot: dest,
      targetDriveAvailable: true,
      targetDriveFreeBytes: 557808861184,
      humanTargetFree: '519.5 GB',
      totalCandidates: items.length,
      totalMovableBytes: total,
      humanMovable: formatBytes(total),
      items: items,
    );
  }

  @override
  List<DiskStats> get disks => testDisks;

  @override
  DiskStats? get activeDisk {
    if (testDisks.isEmpty) return null;
    final mount = selectedScanDrives.isNotEmpty ? selectedScanDrives.first : null;
    if (mount != null) {
      for (final d in testDisks) {
        if (d.mountPoint.toLowerCase() == mount.toLowerCase()) return d;
      }
    }
    return testDisks.first;
  }

  @override
  ScanResult? get scanResult => testScanResult;

  @override
  RelocateScanResult? get relocateResult => testRelocateResult;

  @override
  OrganizeResult? get organizeResult => testOrganizeResult;

  @override
  QuarantineIndex? get quarantineIndex => testQuarantineIndex;

  @override
  List<QuarantineVaultOption> get quarantineVaultOptions =>
      List.unmodifiable(testVaultOptions);

  @override
  String? get selectedVaultRoot => testSelectedVaultRoot;

  @override
  String get relocateDestRoot => testRelocateDestRoot;

  @override
  String? get lastError => testLastError;

  @override
  bool get isScanning => testIsScanning;

  @override
  void clearError() {
    if (testLastError != null) {
      testLastError = null;
      notifyListeners();
    }
  }

  @override
  List<DiskStats> get validRelocateDestDrives =>
      testDisks.where((d) => d.isFixedNonOsNtfs).toList();

  @override
  String? validateRelocateDestination(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) {
      return 'Folder tujuan relokasi tidak boleh kosong.';
    }
    final upper = trimmed.toUpperCase();
    if (upper.startsWith('C:')) {
      return 'Tujuan relokasi tidak boleh berada di drive sistem (C:).';
    }
    for (final disk in testDisks) {
      final mountUpper = disk.mountPoint.toUpperCase();
      final matchesLetter = mountUpper.length >= 2 &&
          upper.length >= 2 &&
          mountUpper[0] == upper[0] &&
          upper[1] == ':';
      if (matchesLetter) {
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

  @override
  List<ScannedFile> get filteredFiles {
    final scan = testScanResult;
    if (scan == null) return [];
    final list = scan.items.where((f) {
      if (selectedCategoryFilter != null &&
          f.category != selectedCategoryFilter) {
        return false;
      }
      if (searchQuery.isNotEmpty) {
        return f.filename.toLowerCase().contains(searchQuery) ||
            f.path.toLowerCase().contains(searchQuery);
      }
      return true;
    }).toList();

    switch (sortBy) {
      case 'size_desc':
        list.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
        break;
      case 'name_asc':
        list.sort(
          (a, b) => a.filename.toLowerCase().compareTo(b.filename.toLowerCase()),
        );
        break;
      case 'category':
        list.sort((a, b) => a.category.label.compareTo(b.category.label));
        break;
      case 'age_desc':
        list.sort((a, b) => (a.lastModified ?? '').compareTo(b.lastModified ?? ''));
        break;
    }
    return list;
  }

  @override
  int get selectedFilesCount =>
      testScanResult?.items.where((f) => f.isSelected).length ?? 0;

  @override
  int get visibleSelectedCount =>
      filteredFiles.where((f) => f.isSelected).length;

  @override
  bool get areAllVisibleSelected =>
      filteredFiles.isNotEmpty && filteredFiles.every((f) => f.isSelected);

  @override
  int get selectedFilesTotalBytes => testScanResult?.items
          .where((f) => f.isSelected)
          .fold<int>(0, (sum, f) => sum + f.sizeBytes) ??
      0;

  @override
  String get selectedFilesHumanBytes => formatBytes(selectedFilesTotalBytes);

  @override
  void toggleAllVisibleFiles(bool select) {
    for (final f in filteredFiles) {
      f.isSelected = select;
    }
    notifyListeners();
  }

  @override
  void selectRecommendedFiles() {
    if (testScanResult == null) return;
    for (final f in testScanResult!.items) {
      f.isSelected = f.recommendedForDeletion;
    }
    notifyListeners();
  }

  @override
  void clearHiddenSelections() {
    if (testScanResult == null) return;
    final visibleIds = filteredFiles.map((f) => f.id).toSet();
    for (final f in testScanResult!.items) {
      if (!visibleIds.contains(f.id)) {
        f.isSelected = false;
      }
    }
    notifyListeners();
  }

  @override
  List<RelocateCandidate> get filteredRelocateItems {
    final scan = testRelocateResult;
    if (scan == null) return [];
    return scan.items.where((item) {
      if (relocateFilter != null && item.category != relocateFilter) {
        return false;
      }
      if (relocateSearchQuery.isNotEmpty) {
        return item.name.toLowerCase().contains(relocateSearchQuery) ||
            item.sourcePath.toLowerCase().contains(relocateSearchQuery);
      }
      return true;
    }).toList();
  }

  @override
  int get selectedRelocateCount =>
      testRelocateResult?.items.where((i) => i.isSelected).length ?? 0;

  @override
  int get selectedRelocateTotalBytes => testRelocateResult?.items
          .where((i) => i.isSelected)
          .fold<int>(0, (sum, i) => sum + i.sizeBytes) ??
      0;

  @override
  String get selectedRelocateHumanBytes =>
      formatBytes(selectedRelocateTotalBytes);

  @override
  void toggleAllRelocateSelection(bool select) {
    for (final item in filteredRelocateItems) {
      if (!select || !item.isRunning) {
        item.isSelected = select;
      }
    }
    notifyListeners();
  }

  @override
  Future<void> runQuickScan({List<String>? targetsOverride}) async {}

  @override
  Future<void> refreshDiskStats() async {}

  @override
  Future<void> refreshQuarantine() async {}

  @override
  Future<void> scanOrganizer([String? customPath]) async {}

  @override
  Future<void> refreshRelocatedHistory() async {}

  @override
  Future<void> loadQuarantineVaultsForSelection({
    List<String>? pathsOverride,
  }) async {}

  @override
  void setSelectedVaultRoot(String? root) {
    testSelectedVaultRoot = root;
    notifyListeners();
  }

  @override
  Future<int> quarantineSelectedFiles({String? vaultRoot}) async {
    if (onQuarantineSelectedFiles != null) {
      return onQuarantineSelectedFiles!(vaultRoot);
    }
    return 0;
  }

  @override
  Future<DirectDeleteResult> deleteSelectedFilesDirectly() async {
    if (onDeleteSelectedFilesDirectly != null) {
      return onDeleteSelectedFilesDirectly!();
    }
    return DirectDeleteResult(
      deletedCount: 0,
      skippedCount: 0,
      freedBytes: 0,
      humanFreed: '0 B',
      deletedPaths: const [],
    );
  }

  @override
  Future<void> scanRelocate([String? customDestRoot]) async {
    if (customDestRoot != null && customDestRoot.trim().isNotEmpty) {
      final err = validateRelocateDestination(customDestRoot);
      if (err != null) {
        testLastError = err;
        notifyListeners();
        return;
      }
      testLastError = null;
      testRelocateDestRoot = customDestRoot.trim();
      testRelocateResult = buildRelocateResult(dest: testRelocateDestRoot);
      notifyListeners();
    }
  }
}

void _setDesktopSurface(WidgetTester tester, [Size size = const Size(1440, 900)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  testWidgets(
    'All 5 PC Manager tabs load and navigate cleanly without overflow',
    (WidgetTester tester) async {
      _setDesktopSurface(tester);
      final state = _TestAppState(
        testScanResult: _TestAppState.buildRichScanResult(),
        testRelocateResult: _TestAppState.buildRelocateResult(),
        testQuarantineIndex: QuarantineIndex(
          entries: [],
          totalSizeBytes: 0,
          humanTotalSize: '0 B',
        ),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AppState>.value(value: state),
          ],
          child: const RapihEuyApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Verify all 5 sidebar tabs and Alt 3 DRIVE TERPASANG tray exist
      expect(find.byType(RapihEuyApp), findsOneWidget);
      expect(find.text('Ringkasan'), findsWidgets);
      expect(find.text('Pembersih'), findsOneWidget);
      expect(find.text('Auto-Rapih'), findsWidgets);
      expect(find.text('Pindah Disk'), findsWidgets);
      expect(find.text('Karantina'), findsWidgets);
      expect(find.text('DRIVE TERPASANG'), findsOneWidget);

      // Tab 0: Ringkasan
      expect(find.byType(OverviewView), findsOneWidget);
      expect(find.text('Target Pemindaian'), findsNothing);
      expect(find.textContaining('Status Drive Aktif'), findsOneWidget);

      // Tab 1: Pembersih
      await tester.tap(find.text('Pembersih').first);
      await tester.pumpAndSettle();
      expect(state.currentNavIndex, 1);
      expect(find.text('Semua'), findsOneWidget);

      // Tab 2: Auto-Rapih
      await tester.tap(find.text('Auto-Rapih').first);
      await tester.pumpAndSettle();
      expect(state.currentNavIndex, 2);
      expect(find.text('+ Folder OS'), findsOneWidget);
      expect(find.text('Siap Merapikan'), findsOneWidget);

      // Tab 3: Pindah Disk
      await tester.tap(find.text('Pindah Disk').first);
      await tester.pumpAndSettle();
      expect(state.currentNavIndex, 3);
      expect(find.text('Auto-Path'), findsOneWidget);

      // Tab 4: Karantina (sidebar nav destination is last because DiskSummaryCard has a Karantina shortcut)
      await tester.tap(find.text('Karantina').last);
      await tester.pumpAndSettle();
      expect(state.currentNavIndex, 4);
      expect(find.text('Karantina Kosong'), findsOneWidget);

      // Responsive check: compact width (800x600) renders without overflow errors
      _setDesktopSurface(tester, const Size(800, 600));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'OverviewView renders multi-disk cards and Pareto category breakdown',
    (WidgetTester tester) async {
      _setDesktopSurface(tester);
      final state = _TestAppState(
        testScanResult: _TestAppState.buildRichScanResult(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const Scaffold(body: OverviewView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Multi-disk target cards & Alt 3 active drive status panel
      expect(find.textContaining('Status Drive Aktif'), findsOneWidget);
      expect(find.text('SSD Internal (C:)'), findsWidgets);
      expect(find.text('HDD Internal (D:)'), findsOneWidget);
      expect(find.text('USB Flashdisk (E:)'), findsOneWidget);

      // Pareto category breakdown
      expect(find.text('Distribusi Sampah'), findsOneWidget);
      expect(find.text('File Besar'), findsWidgets);
      expect(find.text('Cache Dev'), findsWidgets);
      expect(find.text('Duplikat'), findsWidgets);
      expect(find.text('Runtime AI'), findsWidgets);

      // Clicking a Pareto row filters Pembersih and navigates to tab 1
      await tester.ensureVisible(find.text('Cache Dev').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cache Dev').first);
      await tester.pumpAndSettle();
      expect(state.selectedCategoryFilter, FileCategory.devCache);
      expect(state.currentNavIndex, 1);
    },
  );

  testWidgets(
    'Pembersih shows <= 7 top filter chips and expands overflow menu items',
    (WidgetTester tester) async {
      _setDesktopSurface(tester);
      final state = _TestAppState(
        testScanResult: _TestAppState.buildRichScanResult(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const Scaffold(body: RecommendationsView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final filterRowFinder = find.byKey(const Key('pembersih_filter_row'));
      expect(filterRowFinder, findsOneWidget);
      final filterRow = tester.widget<Row>(filterRowFinder);
      expect(filterRow.children.length, lessThanOrEqualTo(7));
      expect(filterRow.children.length, 7);

      // Top 7 pills: Semua, Temp, Cache App, Cache Dev, Duplikat, File Besar, Lainnya
      for (final label in [
        'Semua',
        'Temp',
        'Cache App',
        'Cache Dev',
        'Duplikat',
        'File Besar',
        'Lainnya',
      ]) {
        expect(
          find.descendant(of: filterRowFinder, matching: find.text(label)),
          findsOneWidget,
        );
      }

      // Overflow-only categories should NOT appear as top filter chips before opening menu
      expect(
        find.descendant(of: filterRowFinder, matching: find.text('Arsip (ZIP/ISO)')),
        findsNothing,
      );
      expect(
        find.descendant(of: filterRowFinder, matching: find.text('Runtime AI')),
        findsNothing,
      );
      expect(
        find.descendant(of: filterRowFinder, matching: find.text('Installer Lama')),
        findsNothing,
      );

      // Open overflow menu ("Lainnya")
      await tester.tap(find.descendant(of: filterRowFinder, matching: find.text('Lainnya')));
      await tester.pumpAndSettle();

      expect(find.byType(PopupMenuDivider), findsOneWidget);
      expect(find.text('Arsip (ZIP/ISO)'), findsOneWidget);
      expect(find.text('Runtime AI'), findsWidgets);
      expect(find.text('Installer Lama'), findsWidgets);
      expect(find.text('Folder Kosong'), findsOneWidget);
      expect(find.text('Media'), findsOneWidget);

      // Select Runtime AI from overflow menu (the PopupMenuItem is last in overlay)
      await tester.tap(find.text('Runtime AI').last);
      await tester.pumpAndSettle();

      expect(state.selectedCategoryFilter, FileCategory.runtimeCache);
      expect(find.text('Lainnya: Runtime AI'), findsOneWidget);
      expect(find.text('model.bin'), findsOneWidget);
      expect(find.text('Ubuntu.iso'), findsNothing);
    },
  );

  testWidgets(
    'Media FileCandidateCard renders thumbnail widget cleanly',
    (WidgetTester tester) async {
      final videoFile = ScannedFile(
        id: 'm1',
        path: r'C:\Users\Test\Videos\clip.mp4',
        filename: 'clip.mp4',
        sizeBytes: 12000000,
        humanSize: '11.4 MB',
        category: FileCategory.media,
        reason: 'Video · 10 hari',
        recommendedForDeletion: false,
        mediaType: 'video',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            body: FileCandidateCard(file: videoFile, onToggle: () {}),
          ),
        ),
      );

      expect(find.text('clip.mp4'), findsOneWidget);
      expect(find.text('Media'), findsOneWidget);
      expect(find.text('Video · 10 hari'), findsOneWidget);
      // Full path is hidden from card surface (Chunking & Pragnanz) and inside detail modal
      expect(find.textContaining(r'C:\Users\Test\Videos'), findsNothing);

      await tester.tap(find.text('clip.mp4'));
      await tester.pumpAndSettle();
      expect(find.text('Preview Media'), findsOneWidget);
      expect(find.text(r'C:\Users\Test\Videos\clip.mp4'), findsOneWidget);
    },
  );

  testWidgets(
    'QuarantineDialog renders Vault choice selector & Permanent Delete switch cleanly',
    (WidgetTester tester) async {
      _setDesktopSurface(tester);
      QuarantineDialogDecision? capturedDecision;

      final vaults = [
        const QuarantineVaultOption(
          id: 'vault_d',
          label: 'Vault Drive D:',
          path: r'D:\.rapih_quarantine',
          mountPoint: r'D:\',
          availableBytes: 557808861184,
          humanAvailable: '519.5 GB',
          isRemovable: false,
          freesSourceSpace: true,
          recommended: true,
        ),
        const QuarantineVaultOption(
          id: 'vault_c',
          label: 'Vault AppData C:',
          path: r'C:\Users\Burhan\AppData\Local\RapihEuy\Quarantine',
          mountPoint: r'C:\',
          availableBytes: 210000000000,
          humanAvailable: '195.5 GB',
          isRemovable: false,
          freesSourceSpace: false,
          recommended: false,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    capturedDecision =
                        await showDialog<QuarantineDialogDecision>(
                      context: context,
                      builder: (_) => QuarantineDialog(
                        totalCount: 3,
                        totalHumanSize: '1.25 GB',
                        isDirectDelete: false,
                        vaultOptions: vaults,
                        initialVaultRoot: vaults.first.path,
                      ),
                    );
                  },
                  child: const Text('Buka Dialog'),
                ),
              ),
            ),
          ),
        ),
      );

      // Open dialog in Quarantine mode
      await tester.tap(find.text('Buka Dialog'));
      await tester.pumpAndSettle();

      expect(find.text('Mode Karantina'), findsOneWidget);
      expect(find.text('Hapus Permanen'), findsOneWidget);
      expect(find.text('Vault Drive D:'), findsOneWidget);
      expect(find.text('Disarankan'), findsOneWidget);
      expect(find.text('519.5 GB bebas'), findsOneWidget);
      expect(find.text('Menambah ruang disk sumber'), findsOneWidget);
      expect(find.text('Vault AppData C:'), findsOneWidget);
      expect(find.text('Drive sama (tidak nambah ruang)'), findsOneWidget);

      // Select non-recommended C: vault and confirm
      await tester.tap(find.text('Vault AppData C:'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Karantina'));
      await tester.pumpAndSettle();

      expect(capturedDecision?.isQuarantine, isTrue);
      expect(
        capturedDecision?.vaultRoot,
        r'C:\Users\Burhan\AppData\Local\RapihEuy\Quarantine',
      );

      // Reopen dialog and switch to Permanent Delete mode
      capturedDecision = null;
      await tester.tap(find.text('Buka Dialog'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Hapus Permanen'));
      await tester.pumpAndSettle();

      expect(
        find.text('File dihapus permanen dari disk dan tidak dapat dipulihkan.'),
        findsOneWidget,
      );
      expect(find.text('Vault Drive D:'), findsNothing);

      // Confirm Permanent Delete (button label also says 'Hapus Permanen')
      await tester.tap(find.widgetWithText(ElevatedButton, 'Hapus Permanen'));
      await tester.pumpAndSettle();

      expect(capturedDecision?.isDelete, isTrue);
      expect(capturedDecision?.vaultRoot, isNull);
    },
  );

  testWidgets(
    'RelocateView renders dynamic non-C fixed destination selector and blocks USB',
    (WidgetTester tester) async {
      _setDesktopSurface(tester);
      final state = _TestAppState(
        testRelocateResult: _TestAppState.buildRelocateResult(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const Scaffold(body: RelocateView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Dynamic Pindah Disk header & valid fixed non-C NTFS drive chip
      expect(find.text('Pindah Disk'), findsOneWidget);
      expect(find.textContaining('HDD Internal (D:)'), findsOneWidget);
      expect(find.text('+ Folder Lain'), findsOneWidget);

      // System C: and removable USB E: must be blocked from valid target chips
      expect(find.textContaining('SSD Internal (C:)'), findsNothing);
      expect(find.textContaining('USB Flashdisk (E:)'), findsNothing);

      // Validation helper rejects USB & C: while allowing fixed NTFS non-C:
      expect(state.validateRelocateDestination(r'E:\RapihMoved'), isNotNull);
      expect(state.validateRelocateDestination(r'C:\RapihMoved'), isNotNull);
      expect(state.validateRelocateDestination(r'D:\RapihMoved'), isNull);

      // Running app displays Aktif badge with tooltip
      expect(find.text('Aktif'), findsOneWidget);
      expect(
        find.byTooltip('Aplikasi sedang berjalan — tutup dulu lalu Pindai ulang'),
        findsWidgets,
      );
    },
  );

  testWidgets(
    'RecommendationsView shows skeleton placeholder while scanning and opens vault dialog',
    (WidgetTester tester) async {
      _setDesktopSurface(tester);
      final scanningState = _TestAppState(testIsScanning: true);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: ChangeNotifierProvider<AppState>.value(
            value: scanningState,
            child: const Scaffold(body: RecommendationsView()),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(SkeletonListPlaceholder), findsOneWidget);
      expect(find.text('Sudah Bersih'), findsNothing);

      final readyState = _TestAppState(
        testScanResult: _TestAppState.buildRichScanResult(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: ChangeNotifierProvider<AppState>.value(
            value: readyState,
            child: const Scaffold(body: RecommendationsView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Bottom bar shows selected count + bytes and opens QuarantineDialog with Vault selector
      expect(find.text('Karantina'), findsOneWidget);
      await tester.tap(find.text('Karantina'));
      await tester.pumpAndSettle();

      expect(find.text('Mode Karantina'), findsOneWidget);
      expect(find.text('Vault Drive D:'), findsOneWidget);
      expect(find.text('Menambah ruang disk sumber'), findsOneWidget);
    },
  );

  testWidgets(
    'OrganizerView and QuarantineView render items, detail modal, and confirmations cleanly',
    (WidgetTester tester) async {
      _setDesktopSurface(tester);
      final state = _TestAppState(
        testOrganizeResult: OrganizeResult(
          totalItems: 1,
          items: [
            OrganizePlanItem(
              sourcePath: r'C:\Users\Test\Downloads\Laporan.pdf',
              filename: 'Laporan.pdf',
              targetFolderName: 'Documents',
              targetPath: r'C:\Users\Test\Downloads\Documents\Laporan.pdf',
              category: 'Dokumen',
              sizeBytes: 2400000,
              humanSize: '2.29 MB',
            ),
          ],
        ),
        testQuarantineIndex: QuarantineIndex(
          entries: [
            QuarantineEntry(
              id: 'q1',
              originalPath: r'C:\Users\Test\Downloads\old.zip',
              quarantinePath: r'D:\.rapih_quarantine\q1_old.zip',
              filename: 'old.zip',
              sizeBytes: 5242880,
              humanSize: '5.0 MB',
              quarantinedAt: '2026-12-20 10:00',
              reason: 'Arsip lama',
              hash: 'deadbeef',
              isSelected: true,
            ),
          ],
          totalSizeBytes: 5242880,
          humanTotalSize: '5.0 MB',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const Scaffold(body: OrganizerView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Laporan.pdf'), findsOneWidget);
      expect(find.text('Dokumen'), findsOneWidget);
      expect(find.text('1 item • 2.29 MB'), findsOneWidget);

      await tester.tap(find.text('Laporan.pdf'));
      await tester.pumpAndSettle();
      expect(find.text('Detail Penataan File'), findsOneWidget);
      await tester.tap(find.byTooltip('Tutup'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Rapihkan'));
      await tester.pumpAndSettle();
      expect(find.text('Konfirmasi Auto-Rapih'), findsOneWidget);
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const Scaffold(body: QuarantineView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('old.zip'), findsOneWidget);
      expect(find.text('1 item • 5.00 MB'), findsOneWidget);

      await tester.tap(find.text('old.zip'));
      await tester.pumpAndSettle();
      expect(find.text('Detail Item Karantina'), findsOneWidget);
      expect(find.text('deadbeef'), findsOneWidget);
      await tester.tap(find.byTooltip('Tutup'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pulihkan'));
      await tester.pumpAndSettle();
      expect(find.text('Pulihkan dari Karantina'), findsOneWidget);
    },
  );

  testWidgets(
    'OverviewView renders without overflow at 960x640 with empty scanResult',
    (WidgetTester tester) async {
      _setDesktopSurface(tester, const Size(960, 640));
      final state = _TestAppState(testScanResult: null);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const MediaQuery(
              data: MediaQueryData(size: Size(960, 640)),
              child: Scaffold(body: OverviewView()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Ringkasan'), findsOneWidget);
      expect(find.text('Target Pemindaian'), findsNothing);
      expect(find.text('Rekomendasi Pembersihan Teratas'), findsOneWidget);
    },
  );

  testWidgets(
    'RelocateView shows Reset Filter empty state and resets filter cleanly',
    (WidgetTester tester) async {
      _setDesktopSurface(tester);
      final state = _TestAppState(
        testRelocateResult: _TestAppState.buildRelocateResult(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const Scaffold(body: RelocateView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // buildRelocateResult has only devCache and app, so File Besar yields 0 items
      await tester.tap(find.text('File Besar'));
      await tester.pumpAndSettle();

      expect(find.text('Tidak ada item cocok'), findsOneWidget);
      expect(find.text('Reset Filter'), findsOneWidget);

      await tester.tap(find.text('Reset Filter'));
      await tester.pumpAndSettle();

      expect(state.relocateFilter, isNull);
      expect(find.text('Rustup Toolchains'), findsOneWidget);
    },
  );

  testWidgets(
    'RecommendationsView enforces busy state, error-guarded SnackBar, and target sync cue',
    (WidgetTester tester) async {
      _setDesktopSurface(tester);
      final completer = Completer<int>();
      final state = _TestAppState(
        testScanResult: _TestAppState.buildRichScanResult(),
      );
      state.onQuarantineSelectedFiles = (_) => completer.future;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const Scaffold(body: RecommendationsView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Target sync cue appears only after changing scan targets
      expect(find.text('Target diubah · Pindai'), findsNothing);
      await tester.tap(find.textContaining('D: · HDD'));
      await tester.pumpAndSettle();
      expect(find.text('Target diubah · Pindai'), findsOneWidget);

      // Open cleanup dialog and confirm Quarantine
      await tester.tap(find.widgetWithText(ElevatedButton, 'Karantina'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(QuarantineDialog),
          matching: find.widgetWithText(ElevatedButton, 'Karantina'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Buttons show busy spinner and block double-click while pending
      final viewFinder = find.byType(RecommendationsView);
      final quarantineBtn = tester.widget<ElevatedButton>(
        find.descendant(
          of: viewFinder,
          matching: find.widgetWithText(ElevatedButton, 'Karantina'),
        ),
      );
      final deleteBtn = tester.widget<OutlinedButton>(
        find.descendant(
          of: viewFinder,
          matching: find.widgetWithText(OutlinedButton, 'Hapus'),
        ),
      );
      expect(quarantineBtn.onPressed, isNull);
      expect(deleteBtn.onPressed, isNull);
      expect(
        find.descendant(
          of: viewFinder,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNWidgets(2),
      );

      // Complete with an engine error and confirm danger SnackBar instead of '0 file...'
      state.testLastError = 'Akses vault ditolak';
      completer.complete(0);
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Akses vault ditolak'),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
        AppTheme.danger,
      );
      expect(find.text('0 file masuk karantina.'), findsNothing);
    },
  );

  testWidgets(
    'QuarantineView shows skeleton placeholder before quarantineIndex resolves',
    (WidgetTester tester) async {
      _setDesktopSurface(tester);
      final state = _TestAppState(testQuarantineIndex: null);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const Scaffold(body: QuarantineView()),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(SkeletonListPlaceholder), findsOneWidget);
      expect(find.text('Karantina Kosong'), findsNothing);
    },
  );

  testWidgets(
    'Sidebar MCP status button opens Engine & MCP Server modal cleanly',
    (WidgetTester tester) async {
      _setDesktopSurface(tester);
      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map?)?['text'] as String?;
        }
        return null;
      });
      final engine = RustEngineService();
      engine.useDemoMode = true;
      addTearDown(() {
        engine.useDemoMode = false;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final state = _TestAppState(
        testScanResult: _TestAppState.buildRichScanResult(),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AppState>.value(value: state),
          ],
          child: const RapihEuyApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Sidebar footer shows compact MCP pill badge
      expect(find.text('MCP'), findsOneWidget);

      await tester.tap(find.text('MCP'));
      await tester.pumpAndSettle();

      // Engine & MCP Server modal renders core actions cleanly without overflow
      expect(find.text('Engine & MCP Server'), findsOneWidget);
      expect(find.text('Integrasi MCP Server'), findsOneWidget);
      expect(find.text('Pasang ke Antigravity'), findsOneWidget);
      expect(find.text('Salin Config'), findsOneWidget);
      expect(find.text('disk_info'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Copy config feedback works
      await tester.tap(find.text('Salin Config'));
      await tester.pumpAndSettle();
      expect(find.text('Config MCP disalin'), findsOneWidget);
      expect(copiedText, contains('rapih-euy'));

      // Install & uninstall round-trip in Demo Mode updates status cleanly
      await tester.tap(find.text('Pasang ke Antigravity'));
      await tester.pumpAndSettle();
      expect(find.text('Terpasang di Antigravity'), findsOneWidget);
      expect(find.text('Lepas'), findsOneWidget);

      await tester.tap(find.text('Lepas'));
      await tester.pumpAndSettle();
      expect(find.text('Belum Terpasang'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'OpeningSplashOverlay renders skip button and transitions cleanly to MainLayout',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final state = _TestAppState(
        testScanResult: _TestAppState.buildRichScanResult(),
      );
      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: state,
          child: const RapihEuyApp(showOpeningSplash: true),
        ),
      );
      await tester.pump();

      expect(find.text('Lewati'), findsOneWidget);
      await tester.tap(find.text('Lewati'));
      await tester.pumpAndSettle();

      expect(find.text('Lewati'), findsNothing);
      expect(find.text('Ringkasan'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}
