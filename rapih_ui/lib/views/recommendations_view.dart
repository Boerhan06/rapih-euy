import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/engine_models.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/file_candidate_card.dart';
import '../widgets/motion_widgets.dart';
import '../widgets/quarantine_dialog.dart';

class _OverflowCategoryItem {
  final FileCategory category;
  final String label;

  const _OverflowCategoryItem(this.category, this.label);
}

class RecommendationsView extends StatefulWidget {
  const RecommendationsView({super.key});

  @override
  State<RecommendationsView> createState() => _RecommendationsViewState();
}

class _RecommendationsViewState extends State<RecommendationsView> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  bool _isExecuting = false;

  static const List<_OverflowCategoryItem> _overflowGroupPrimary = [
    _OverflowCategoryItem(FileCategory.archives, 'Arsip (ZIP/ISO)'),
    _OverflowCategoryItem(FileCategory.oldInstaller, 'Installer Lama'),
    _OverflowCategoryItem(FileCategory.installers, 'Installer'),
    _OverflowCategoryItem(FileCategory.runtimeCache, 'Runtime AI'),
    _OverflowCategoryItem(FileCategory.emptyFolder, 'Folder Kosong'),
  ];

  static const List<_OverflowCategoryItem> _overflowGroupOther = [
    _OverflowCategoryItem(FileCategory.media, 'Media'),
    _OverflowCategoryItem(FileCategory.documents, 'Dokumen'),
    _OverflowCategoryItem(FileCategory.developer, 'Developer'),
    _OverflowCategoryItem(FileCategory.miscellaneous, 'Lainnya'),
  ];

  static const List<_OverflowCategoryItem> _overflowCategories = [
    ..._overflowGroupPrimary,
    ..._overflowGroupOther,
  ];

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(_onSearchFocusChange);
  }

  void _onSearchFocusChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _searchFocusNode.removeListener(_onSearchFocusChange);
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Map<FileCategory, int> _buildCategoryCounts(ScanResult? scan) {
    final counts = <FileCategory, int>{};
    if (scan == null) return counts;
    if (scan.categoryBreakdown.isNotEmpty) {
      for (final s in scan.categoryBreakdown) {
        counts[s.category] = s.count;
      }
      return counts;
    }
    for (final item in scan.items) {
      counts[item.category] = (counts[item.category] ?? 0) + 1;
    }
    return counts;
  }

  String _shortDriveTag(DiskStats disk) {
    final mount = disk.mountPoint.replaceAll('\\', '').trim();
    final kind = disk.isUsbOrRemovable
        ? 'USB'
        : (disk.kind.toUpperCase() != 'UNKNOWN' ? disk.kind : disk.fileSystem);
    return '$mount · $kind';
  }

  String _shortFolderName(String fullPath) {
    final parts = fullPath
        .split(RegExp(r'[/\\]'))
        .where((s) => s.trim().isNotEmpty)
        .toList();
    if (parts.isEmpty) return fullPath;
    if (parts.length == 1) return parts.first;
    return '${parts.first}\\...\\${parts.last}';
  }

  String? _activeOverflowLabel(FileCategory? filter) {
    if (filter == null) return null;
    for (final item in _overflowCategories) {
      if (item.category == filter) return item.label;
    }
    return null;
  }

  String _normalizeTargetPath(String raw) {
    var s = raw.trim().toLowerCase().replaceAll('/', '\\');
    while (s.endsWith('\\') && s.length > 1) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  bool _areScanTargetsOutOfSync(AppState state, ScanResult? scan) {
    if (scan == null || state.isScanning) return false;
    final selectedNorm = state.selectedScanTargets
        .map(_normalizeTargetPath)
        .where((s) => s.isNotEmpty)
        .toSet();
    final scannedNorm = scan.scannedTargets
        .map(_normalizeTargetPath)
        .where((s) => s.isNotEmpty)
        .toSet();
    final effectiveSelected = selectedNorm.isEmpty ? {'c:'} : selectedNorm;
    final effectiveScanned = scannedNorm.isEmpty ? {'c:'} : scannedNorm;
    if (effectiveSelected.length != effectiveScanned.length) return true;
    return !effectiveSelected.containsAll(effectiveScanned);
  }

  Future<void> _openCleanupDialog(
    BuildContext context,
    AppState state, {
    required bool initialDirectDelete,
  }) async {
    if (_isExecuting) return;
    final loadFuture = state.loadQuarantineVaultsForSelection();

    final decision = await showDialog<QuarantineDialogDecision>(
      context: context,
      builder: (ctx) => FutureBuilder<void>(
        future: loadFuture,
        builder: (ctx, snap) => AnimatedBuilder(
          animation: state,
          builder: (ctx, _) => QuarantineDialog(
            totalCount: state.selectedFilesCount,
            totalHumanSize: state.selectedFilesHumanBytes,
            isDirectDelete: initialDirectDelete,
            allowModeSwitch: true,
            vaultOptions: state.quarantineVaultOptions,
            initialVaultRoot: state.selectedVaultRoot,
            isLoadingVaults:
                snap.connectionState == ConnectionState.waiting &&
                    state.quarantineVaultOptions.isEmpty,
          ),
        ),
      ),
    );

    if (decision == null || !context.mounted) return;

    setState(() => _isExecuting = true);
    try {
      if (decision.isDelete) {
        final res = await state.deleteSelectedFilesDirectly();
        if (!context.mounted) return;
        if (res.deletedCount > 0) {
          final skippedCount =
              res.skippedCount > 0 ? res.skippedCount : res.errors.length;
          final skippedNote = skippedCount > 0
              ? ' · $skippedCount item terkunci dilewati'
              : '';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '${res.deletedCount} item dihapus (${res.humanFreed})$skippedNote.',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              backgroundColor: AppTheme.matchaDark,
              action: state.lastErrorDetails.isNotEmpty
                  ? SnackBarAction(
                      label: 'Detail',
                      textColor: Colors.white,
                      onPressed: () =>
                          _showSkippedDetailsDialog(context, state.lastErrorDetails),
                    )
                  : null,
            ),
          );
        } else if (state.lastError != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                state.lastError!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              backgroundColor: AppTheme.danger,
              action: state.lastErrorDetails.isNotEmpty
                  ? SnackBarAction(
                      label: 'Detail',
                      textColor: Colors.white,
                      onPressed: () =>
                          _showSkippedDetailsDialog(context, state.lastErrorDetails),
                    )
                  : null,
            ),
          );
        }
      } else {
        state.setSelectedVaultRoot(decision.vaultRoot);
        final count = await state.quarantineSelectedFiles(
          vaultRoot: decision.vaultRoot,
        );
        if (!context.mounted) return;
        if (state.lastError == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$count file masuk karantina.'),
              backgroundColor: AppTheme.matchaDark,
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.lastError!),
              backgroundColor: AppTheme.danger,
            ),
          );
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isExecuting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final files = state.filteredFiles;
    final scan = state.scanResult;
    final counts = _buildCategoryCounts(scan);
    final activeOverflow = _activeOverflowLabel(state.selectedCategoryFilter);
    final hiddenSelectedCount =
        (state.selectedFilesCount - state.visibleSelectedCount)
            .clamp(0, state.selectedFilesCount);

    final animDuration = AppMotion.resolve(context, AppMotion.standard);
    final hasError =
        state.lastError != null && state.lastError!.trim().isNotEmpty;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          _searchFocusNode.requestFocus();
        },
      },
      child: Focus(
        autofocus: false,
        child: Column(
          children: [
            _buildHeader(context, state, counts, activeOverflow),
            AnimatedSize(
              duration: animDuration,
              curve: AppMotion.standardCurve,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: animDuration,
                switchInCurve: AppMotion.entranceCurve,
                switchOutCurve: AppMotion.exitCurve,
                child: state.isScanning
                    ? KeyedSubtree(
                        key: const ValueKey('scan_progress'),
                        child: _buildProgressBanner(state),
                      )
                    : const SizedBox.shrink(key: ValueKey('no_progress')),
              ),
            ),
            AnimatedSize(
              duration: animDuration,
              curve: AppMotion.standardCurve,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: animDuration,
                switchInCurve: AppMotion.entranceCurve,
                switchOutCurve: AppMotion.exitCurve,
                child: hasError
                    ? KeyedSubtree(
                        key: ValueKey('err_${state.lastError}'),
                        child: _buildErrorBanner(state),
                      )
                    : const SizedBox.shrink(key: ValueKey('no_err')),
              ),
            ),
            _buildSelectionBar(state, files, scan, hiddenSelectedCount),
            Expanded(
              child: _buildBodyList(state, files),
            ),
            AnimatedSize(
              duration: animDuration,
              curve: AppMotion.standardCurve,
              alignment: Alignment.bottomCenter,
              child: AnimatedSwitcher(
                duration: animDuration,
                switchInCurve: AppMotion.entranceCurve,
                switchOutCurve: AppMotion.exitCurve,
                child: state.selectedFilesCount > 0
                    ? KeyedSubtree(
                        key: const ValueKey('bottom_bar'),
                        child: _buildBottomActionBar(context, state),
                      )
                    : const SizedBox.shrink(key: ValueKey('no_bottom_bar')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    AppState state,
    Map<FileCategory, int> counts,
    String? activeOverflow,
  ) {
    return Container(
      margin: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: AnimatedContainer(
                  duration: AppMotion.resolve(context, AppMotion.quick),
                  curve: AppMotion.standardCurve,
                  height: AppSpacing.minTapHeight,
                  decoration: BoxDecoration(
                    color: AppTheme.background,
                    borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
                    border: Border.all(
                      color: _searchFocusNode.hasFocus
                          ? AppTheme.focusRing
                          : AppTheme.borderLight,
                      width: _searchFocusNode.hasFocus ? 1.5 : 1.0,
                    ),
                  ),
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    onChanged: state.setSearchQuery,
                    decoration: InputDecoration(
                      hintText: 'Cari file atau path... (Ctrl+F)',
                      hintStyle: const TextStyle(
                        fontSize: 13,
                        color: AppTheme.textMuted,
                      ),
                      prefixIcon: const Icon(
                        Icons.search,
                        size: 20,
                        color: AppTheme.textSecondary,
                      ),
                      suffixIcon: state.searchQuery.isNotEmpty
                          ? IconButton(
                              tooltip: 'Bersihkan pencarian',
                              constraints: const BoxConstraints(
                                minWidth: AppSpacing.minTapHeight,
                                minHeight: AppSpacing.minTapHeight,
                              ),
                              onPressed: () {
                                _searchController.clear();
                                state.setSearchQuery('');
                              },
                              icon: const Icon(Icons.close, size: 18),
                            )
                          : null,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Container(
                height: AppSpacing.minTapHeight,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: AppTheme.matchaMist,
                  borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
                  border: Border.all(color: AppTheme.borderLight),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: state.sortBy,
                    icon: const Icon(
                      Icons.arrow_drop_down,
                      color: AppTheme.matchaDark,
                    ),
                    style: const TextStyle(
                      fontFamily: 'PlusJakartaSans',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimary,
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'size_desc',
                        child: Text('Terbesar'),
                      ),
                      DropdownMenuItem(
                        value: 'name_asc',
                        child: Text('Nama A-Z'),
                      ),
                      DropdownMenuItem(
                        value: 'category',
                        child: Text('Kategori'),
                      ),
                      DropdownMenuItem(
                        value: 'age_desc',
                        child: Text('Terlama/Tanggal'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) state.setSortBy(v);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 10),
              if (state.isScanning)
                CrispSecondaryButton(
                  onPressed: state.isCancellingScan
                      ? null
                      : () => state.cancelQuickScan(),
                  isBusy: state.isCancellingScan,
                  icon: Icons.stop_circle_outlined,
                  label: state.isCancellingScan ? 'Membatalkan...' : 'Batal',
                  foregroundColor: AppTheme.danger,
                  borderColor: AppTheme.danger.withValues(alpha: 0.4),
                )
              else
                CrispPrimaryButton(
                  onPressed: () => state.runQuickScan(),
                  icon: Icons.refresh_rounded,
                  label: 'Pindai',
                ),
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (_areScanTargetsOutOfSync(state, state.scanResult))
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Material(
                      color: AppTheme.matchaTint,
                      borderRadius:
                          BorderRadius.circular(AppSpacing.pillRadius),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => state.runQuickScan(),
                        borderRadius:
                            BorderRadius.circular(AppSpacing.pillRadius),
                        child: Container(
                          constraints: const BoxConstraints(
                            minHeight: AppSpacing.minTapHeight,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            borderRadius:
                                BorderRadius.circular(AppSpacing.pillRadius),
                            border: Border.all(
                              color: AppTheme.matchaPrimary.withValues(alpha: 0.45),
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.sync_problem_rounded,
                                size: 14,
                                color: AppTheme.matchaDark,
                              ),
                              SizedBox(width: 6),
                              Text(
                                'Target diubah · Pindai',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.matchaDark,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (state.disks.isEmpty)
                  _buildTargetPill(
                    label: 'Default Sistem (C:)',
                    icon: Icons.storage_rounded,
                    isSelected: true,
                    onTap: () {},
                  )
                else
                  ...state.disks.map((disk) {
                    final isSelected = state.selectedScanDrives.any(
                      (m) => m.toLowerCase() == disk.mountPoint.toLowerCase(),
                    );
                    return _buildTargetPill(
                      label: _shortDriveTag(disk),
                      icon: disk.isUsbOrRemovable
                          ? Icons.usb_rounded
                          : Icons.storage_rounded,
                      isSelected: isSelected,
                      onTap: () => state.toggleScanDrive(disk.mountPoint),
                    );
                  }),
                ...state.customScanFolders.map(
                  (folder) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Container(
                      constraints: const BoxConstraints(
                        minHeight: AppSpacing.minTapHeight,
                      ),
                      padding: const EdgeInsets.only(left: 12),
                      decoration: BoxDecoration(
                        color: AppTheme.matchaTint,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.pillRadius),
                        border: Border.all(color: AppTheme.borderLight),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.folder_outlined,
                            size: 14,
                            color: AppTheme.matchaDark,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _shortFolderName(folder),
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.matchaDark,
                            ),
                          ),
                          Material(
                            color: Colors.transparent,
                            shape: const CircleBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => state.removeCustomScanFolder(folder),
                              customBorder: const CircleBorder(),
                              child: const SizedBox(
                                width: AppSpacing.minTapHeight,
                                height: AppSpacing.minTapHeight,
                                child: Center(
                                  child: Icon(
                                    Icons.close,
                                    size: 15,
                                    color: AppTheme.matchaDark,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Material(
                    color: AppTheme.matchaMist,
                    borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => state.addCustomScanFolder(),
                      borderRadius:
                          BorderRadius.circular(AppSpacing.pillRadius),
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: AppSpacing.minTapHeight,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          borderRadius:
                              BorderRadius.circular(AppSpacing.pillRadius),
                          border: Border.all(color: AppTheme.borderMedium),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.create_new_folder_outlined,
                              size: 14,
                              color: AppTheme.matchaDark,
                            ),
                            SizedBox(width: 5),
                            Text(
                              '+ Folder',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.matchaDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Hick's Law: strictly 7 top-level filter pills (6 primary + 1 overflow)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              key: const Key('pembersih_filter_row'),
              children: [
                _buildFilterChip(
                  label: 'Semua',
                  count: state.scanResult?.totalCandidates,
                  isSelected: state.selectedCategoryFilter == null,
                  onTap: () => state.setCategoryFilter(null),
                ),
                _buildFilterChip(
                  label: 'Temp',
                  count: counts[FileCategory.windowsTemp],
                  isSelected:
                      state.selectedCategoryFilter == FileCategory.windowsTemp,
                  onTap: () =>
                      state.setCategoryFilter(FileCategory.windowsTemp),
                ),
                _buildFilterChip(
                  label: 'Cache App',
                  count: counts[FileCategory.appCache],
                  isSelected:
                      state.selectedCategoryFilter == FileCategory.appCache,
                  onTap: () => state.setCategoryFilter(FileCategory.appCache),
                ),
                _buildFilterChip(
                  label: 'Cache Dev',
                  count: counts[FileCategory.devCache],
                  isSelected:
                      state.selectedCategoryFilter == FileCategory.devCache,
                  onTap: () => state.setCategoryFilter(FileCategory.devCache),
                ),
                _buildFilterChip(
                  label: 'Duplikat',
                  count: counts[FileCategory.duplicate],
                  isSelected:
                      state.selectedCategoryFilter == FileCategory.duplicate,
                  onTap: () => state.setCategoryFilter(FileCategory.duplicate),
                ),
                _buildFilterChip(
                  label: 'File Besar',
                  count: counts[FileCategory.largeForgotten],
                  isSelected: state.selectedCategoryFilter ==
                      FileCategory.largeForgotten,
                  onTap: () =>
                      state.setCategoryFilter(FileCategory.largeForgotten),
                ),
                _buildOverflowFilterChip(
                  state: state,
                  counts: counts,
                  activeOverflow: activeOverflow,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTargetPill({
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final bg = isSelected ? AppTheme.matchaTint : AppTheme.matchaMist;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
          child: Container(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTapHeight,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
              border: Border.all(
                color: isSelected ? AppTheme.matchaPrimary : AppTheme.borderLight,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 14,
                  color: isSelected ? AppTheme.matchaDark : AppTheme.textPrimary,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color:
                        isSelected ? AppTheme.matchaDark : AppTheme.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    int? count,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final bg = isSelected ? AppTheme.matchaPrimary : AppTheme.matchaMist;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
          child: Container(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTapHeight,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
              border: Border.all(
                color: isSelected ? AppTheme.matchaPrimary : AppTheme.borderLight,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isSelected ? Colors.white : AppTheme.textPrimary,
                  ),
                ),
                if (count != null && count > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? Colors.white.withValues(alpha: 0.22)
                          : AppTheme.surface,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: isSelected ? Colors.white : AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  PopupMenuItem<FileCategory> _buildOverflowMenuItem(
    AppState state,
    Map<FileCategory, int> counts,
    _OverflowCategoryItem entry,
  ) {
    final count = counts[entry.category] ?? 0;
    final isSelected = state.selectedCategoryFilter == entry.category;
    return PopupMenuItem<FileCategory>(
      value: entry.category,
      child: Row(
        children: [
          Icon(
            isSelected ? Icons.check_rounded : Icons.label_outline_rounded,
            size: 16,
            color: isSelected ? AppTheme.matchaDark : AppTheme.textSecondary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              entry.label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: AppTheme.matchaMist,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$count',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverflowFilterChip({
    required AppState state,
    required Map<FileCategory, int> counts,
    required String? activeOverflow,
  }) {
    final isActive = activeOverflow != null;
    final overflowTotal = _overflowCategories.fold<int>(
      0,
      (sum, item) => sum + (counts[item.category] ?? 0),
    );
    final bg = isActive ? AppTheme.matchaPrimary : AppTheme.matchaMist;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
      clipBehavior: Clip.antiAlias,
      child: PopupMenuButton<FileCategory>(
        tooltip: 'Kategori lainnya',
        onSelected: (cat) => state.setCategoryFilter(cat),
        color: AppTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        itemBuilder: (ctx) => <PopupMenuEntry<FileCategory>>[
          const PopupMenuItem<FileCategory>(
            enabled: false,
            height: 28,
            child: Text(
              'ARSIP & INSTALLER',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: AppTheme.textMuted,
              ),
            ),
          ),
          ..._overflowGroupPrimary.map(
            (entry) => _buildOverflowMenuItem(state, counts, entry),
          ),
          const PopupMenuDivider(),
          const PopupMenuItem<FileCategory>(
            enabled: false,
            height: 28,
            child: Text(
              'KATEGORI LAIN',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: AppTheme.textMuted,
              ),
            ),
          ),
          ..._overflowGroupOther.map(
            (entry) => _buildOverflowMenuItem(state, counts, entry),
          ),
        ],
        child: Container(
          constraints: const BoxConstraints(
            minHeight: AppSpacing.minTapHeight,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isActive ? 'Lainnya: $activeOverflow' : 'Lainnya',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isActive ? Colors.white : AppTheme.textPrimary,
                ),
              ),
              if (!isActive && overflowTotal > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$overflowTotal',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 2),
              Icon(
                Icons.arrow_drop_down_rounded,
                size: 18,
                color: isActive ? Colors.white : AppTheme.textPrimary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProgressBanner(AppState state) {
    final reducedMotion = AppMotion.isReducedMotion(context);
    final job = state.activeScanJob;
    final hasDeterminate = job != null && job.progress > 0;
    final progress = hasDeterminate
        ? job.progress
        : (reducedMotion ? 0.25 : null);
    final phaseText = (job != null && job.phase.isNotEmpty)
        ? job.phase
        : 'Menyiapkan pemindaian disk...';

    return Container(
      margin: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.borderMedium),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (reducedMotion)
                const Icon(
                  Icons.hourglass_top_rounded,
                  size: 16,
                  color: AppTheme.matchaPrimary,
                )
              else
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.matchaPrimary,
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  phaseText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
              if (job != null && job.workerSummary.isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.matchaTint,
                    borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
                  ),
                  child: Text(
                    job.workerSummary,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.matchaDark,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Text(
                '${job?.scannedFiles ?? 0} file',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: state.isCancellingScan
                    ? null
                    : () => state.cancelQuickScan(),
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.danger,
                  minimumSize: const Size(
                    AppSpacing.minTapHeight,
                    AppSpacing.minTapHeight,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: Text(
                  state.isCancellingScan ? 'Batal...' : 'Batal',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (hasDeterminate)
            AnimatedMatchaBar(
              fraction: job.progress,
              height: 7,
              emphasizeHighUsage: false,
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 7,
                backgroundColor: AppTheme.matchaTint,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  AppTheme.matchaPrimary,
                ),
              ),
            ),
          if (job != null && job.currentTarget.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              job.currentTarget,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showSkippedDetailsDialog(
    BuildContext context,
    List<String> details,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
          ),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.lock_outline_rounded,
                      size: 20,
                      color: AppTheme.matchaDark,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${details.length} Item Terkunci Dilewati',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.matchaDark,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'File di bawah sedang dipakai aplikasi lain (mis. browser/Windows). Tutup aplikasi terkait jika ingin menghapusnya.',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 14),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: details.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.matchaMist,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.borderLight),
                      ),
                      child: Text(
                        details[i],
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: CrispPrimaryButton(
                    label: 'Tutup',
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorBanner(AppState state) {
    final isPartialSkip = state.lastErrorDetails.isNotEmpty &&
        ((state.lastError?.contains('berhasil dihapus') ?? false) ||
            (state.lastError?.contains('item dihapus') ?? false));
    final accent = isPartialSkip ? AppTheme.matchaDark : AppTheme.danger;
    final bg = isPartialSkip
        ? AppTheme.matchaMist
        : AppTheme.danger.withValues(alpha: 0.08);
    final border = isPartialSkip
        ? AppTheme.borderMedium
        : AppTheme.danger.withValues(alpha: 0.3);

    return Container(
      margin: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(
            isPartialSkip
                ? Icons.info_outline_rounded
                : Icons.error_outline_rounded,
            size: 18,
            color: accent,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              state.lastError ?? '',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: accent,
              ),
            ),
          ),
          if (state.lastErrorDetails.isNotEmpty)
            TextButton(
              onPressed: () =>
                  _showSkippedDetailsDialog(context, state.lastErrorDetails),
              style: TextButton.styleFrom(
                foregroundColor: accent,
                minimumSize: const Size(
                  AppSpacing.minTapHeight,
                  AppSpacing.minTapHeight,
                ),
              ),
              child: const Text('Lihat Detail'),
            ),
          if (!isPartialSkip)
            TextButton(
              onPressed: () {
                state.clearError();
                state.runQuickScan();
              },
              style: TextButton.styleFrom(
                foregroundColor: accent,
                minimumSize: const Size(
                  AppSpacing.minTapHeight,
                  AppSpacing.minTapHeight,
                ),
              ),
              child: const Text('Coba Lagi'),
            ),
          IconButton(
            tooltip: 'Tutup pesan',
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTapHeight,
              minHeight: AppSpacing.minTapHeight,
            ),
            onPressed: state.clearError,
            icon: Icon(Icons.close, size: 18, color: accent),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectionBar(
    AppState state,
    List<ScannedFile> files,
    ScanResult? scan,
    int hiddenSelectedCount,
  ) {
    final totalLabel = (scan != null && scan.totalCandidates > files.length && state.selectedCategoryFilter == null && state.searchQuery.isEmpty)
        ? '${files.length} dari ${scan.totalCandidates} file'
        : '${files.length} file';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(
                  totalLabel,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                  ),
                ),
                if (hiddenSelectedCount > 0) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.matchaTint,
                      borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
                      border: Border.all(color: AppTheme.borderLight),
                    ),
                    child: Text(
                      '+$hiddenSelectedCount terpilih di kategori lain',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.matchaDark,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: state.clearHiddenSelections,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(
                        AppSpacing.minTapHeight,
                        AppSpacing.minTapHeight,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      foregroundColor: AppTheme.matchaPrimary,
                    ),
                    child: const Text(
                      'Bersihkan Pilihan Lain',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (files.isNotEmpty) ...[
            TextButton.icon(
              onPressed: state.selectRecommendedFiles,
              icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
              label: const Text('Pilih Saran'),
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.matchaDark,
              ),
            ),
            const SizedBox(width: 4),
            TextButton(
              onPressed: () =>
                  state.toggleAllVisibleFiles(!state.areAllVisibleSelected),
              child: Text(
                state.areAllVisibleSelected ? 'Batal Pilih' : 'Pilih Semua',
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBodyList(AppState state, List<ScannedFile> files) {
    if (state.isScanning && files.isEmpty) {
      return const SkeletonListPlaceholder(itemCount: 5);
    }

    if (files.isEmpty) {
      final hasActiveFilter =
          state.selectedCategoryFilter != null || state.searchQuery.isNotEmpty;
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppTheme.matchaTint,
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.borderLight),
              ),
              child: const Icon(
                Icons.check_circle_outline,
                color: AppTheme.matchaDark,
                size: 38,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Sudah Bersih',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hasActiveFilter
                  ? 'Tidak ada file pada filter atau pencarian ini.'
                  : 'Tekan Pindai untuk memeriksa disk atau folder.',
              style: const TextStyle(
                fontSize: 13,
                color: AppTheme.textSecondary,
              ),
            ),
            if (hasActiveFilter) ...[
              const SizedBox(height: 14),
              CrispSecondaryButton(
                onPressed: () {
                  _searchController.clear();
                  state.setSearchQuery('');
                  state.setCategoryFilter(null);
                },
                label: 'Reset Filter',
                icon: Icons.filter_alt_off_outlined,
              ),
            ],
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 8),
      itemCount: files.length,
      itemBuilder: (context, index) {
        final file = files[index];
        return StaggeredEntrance(
          index: index,
          child: FileCandidateCard(
            file: file,
            onToggle: () => state.toggleFileSelection(file),
          ),
        );
      },
    );
  }

  Widget _buildBottomActionBar(BuildContext context, AppState state) {
    return Container(
      margin: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.borderMedium),
        boxShadow: AppTheme.panelShadow,
      ),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 10,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.matchaDark,
                borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
              ),
              child: Text(
                '${state.selectedFilesCount} item • ${state.selectedFilesHumanBytes}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                CrispSecondaryButton(
                  onPressed: _isExecuting
                      ? null
                      : () => _openCleanupDialog(
                            context,
                            state,
                            initialDirectDelete: true,
                          ),
                  isBusy: _isExecuting,
                  icon: Icons.delete_forever_outlined,
                  label: 'Hapus',
                  foregroundColor: AppTheme.danger,
                  borderColor: AppTheme.danger.withValues(alpha: 0.35),
                ),
                CrispPrimaryButton(
                  onPressed: _isExecuting
                      ? null
                      : () => _openCleanupDialog(
                            context,
                            state,
                            initialDirectDelete: false,
                          ),
                  isBusy: _isExecuting,
                  icon: Icons.shield_outlined,
                  label: 'Karantina',
                  backgroundColor: AppTheme.matchaPrimary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
