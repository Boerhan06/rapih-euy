import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/engine_models.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/motion_widgets.dart';
import '../widgets/quarantine_dialog.dart';

class OrganizerView extends StatefulWidget {
  const OrganizerView({super.key});

  @override
  State<OrganizerView> createState() => _OrganizerViewState();
}

class _OrganizerViewState extends State<OrganizerView> {
  final TextEditingController _customPathController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  String _searchQuery = '';
  bool _isExecuting = false;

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
    _customPathController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  List<OrganizePlanItem> _filteredItems(OrganizeResult? plan) {
    if (plan == null) return const [];
    if (_searchQuery.isEmpty) return plan.items;
    final q = _searchQuery.toLowerCase();
    return plan.items.where((item) {
      return item.filename.toLowerCase().contains(q) ||
          item.targetFolderName.toLowerCase().contains(q) ||
          item.category.toLowerCase().contains(q) ||
          item.sourcePath.toLowerCase().contains(q);
    }).toList();
  }

  void _toggleVisibleSelection(
    AppState state,
    List<OrganizePlanItem> visibleItems,
    bool select,
  ) {
    for (final item in visibleItems) {
      if (item.isSelected != select) {
        state.toggleOrganizeItem(item);
      }
    }
  }

  void _showCustomPathModal(BuildContext context, AppState state) {
    final isPreset =
        ['downloads', 'desktop', 'documents'].contains(state.organizeTarget);
    _customPathController.text = isPreset ? '' : state.organizeTarget;

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.modalRadius),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 420,
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.86,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
              const Text(
                'Folder Kustom',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              Container(
                decoration: BoxDecoration(
                  color: AppTheme.background,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppTheme.borderLight),
                ),
                child: TextField(
                  controller: _customPathController,
                  autofocus: true,
                  style: const TextStyle(fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: r'Contoh: D:\Downloads',
                    hintStyle: TextStyle(fontSize: 13, color: AppTheme.textMuted),
                    prefixIcon: Icon(
                      Icons.folder_open,
                      size: 18,
                      color: AppTheme.textSecondary,
                    ),
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(vertical: 14),
                  ),
                  onSubmitted: (val) {
                    if (val.trim().isNotEmpty) {
                      Navigator.pop(ctx);
                      state.scanOrganizer(val.trim());
                    }
                  },
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  CrispSecondaryButton(
                    onPressed: () => Navigator.pop(ctx),
                    label: 'Batal',
                    foregroundColor: AppTheme.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  CrispPrimaryButton(
                    onPressed: () {
                      final val = _customPathController.text.trim();
                      if (val.isNotEmpty) {
                        Navigator.pop(ctx);
                        state.scanOrganizer(val);
                      }
                    },
                    label: 'Analisis',
                  ),
                ],
              ),
            ],
          ),
          ),
        ),
      ),
    );
  }

  void _showItemDetail(BuildContext context, OrganizePlanItem item) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.modalRadius),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 460,
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.86,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppTheme.matchaTint,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.borderLight),
                      ),
                      child: const Icon(
                        Icons.drive_file_move_outlined,
                        size: 20,
                        color: AppTheme.matchaDark,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'Detail Penataan File',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tutup',
                      constraints: const BoxConstraints(
                        minWidth: AppSpacing.minTapHeight,
                        minHeight: AppSpacing.minTapHeight,
                      ),
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _detailRow('Nama', item.filename),
                _detailRow('Kategori', item.category),
                _detailRow('Ukuran', item.humanSize),
                _detailRow('Subfolder', item.targetFolderName),
                _detailRow('Asal', item.sourcePath),
                _detailRow('Tujuan', item.targetPath),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmAndExecute(
    BuildContext context,
    AppState state,
    int selectedCount,
    String selectedHumanSize,
  ) async {
    final decision = await showDialog<QuarantineDialogDecision>(
      context: context,
      builder: (_) => QuarantineDialog(
        totalCount: selectedCount,
        totalHumanSize: selectedHumanSize,
        allowModeSwitch: false,
        customTitle: 'Konfirmasi Auto-Rapih',
        customInfo:
            'File terpilih akan dipindahkan ke subfolder kategori masing-masing di dalam folder target.',
        customConfirmLabel: 'Rapihkan',
        customIcon: Icons.drive_file_move_outlined,
      ),
    );
    if (decision == null || !context.mounted) return;

    setState(() => _isExecuting = true);
    try {
      final count = await state.executeOrganize();
      if (!context.mounted) return;
      if (state.lastError == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$count file dirapihkan.'),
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
    } finally {
      if (mounted) {
        setState(() => _isExecuting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final plan = state.organizeResult;
    final visibleItems = _filteredItems(plan);
    final allSelected =
        visibleItems.isNotEmpty && visibleItems.every((i) => i.isSelected);
    final selectedItems =
        plan?.items.where((i) => i.isSelected).toList() ?? const [];
    final selectedBytes = selectedItems.fold<int>(
      0,
      (sum, item) => sum + item.sizeBytes,
    );
    final isCustomPath =
        !['downloads', 'desktop', 'documents'].contains(state.organizeTarget);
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
            Container(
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
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Auto-Rapih',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Kelompokkan file otomatis ke subfolder kategori.',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      CrispPrimaryButton(
                        onPressed: state.isOrganizing
                            ? null
                            : () => state.scanOrganizer(state.organizeTarget),
                        isBusy: state.isOrganizing,
                        icon: Icons.folder_copy_outlined,
                        label: state.isOrganizing ? 'Memindai...' : 'Analisis',
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _buildFolderPill(state, 'downloads', 'Downloads'),
                      _buildFolderPill(state, 'desktop', 'Desktop'),
                      _buildFolderPill(state, 'documents', 'Documents'),
                      Material(
                        color: AppTheme.matchaMist,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.pillRadius),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: state.isOrganizing
                              ? null
                              : () => state.browseOrganizerFolder(),
                          borderRadius:
                              BorderRadius.circular(AppSpacing.pillRadius),
                          child: Container(
                            constraints: const BoxConstraints(
                              minHeight: AppSpacing.minTapHeight,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                AppSpacing.pillRadius,
                              ),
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
                                SizedBox(width: 6),
                                Text(
                                  '+ Folder OS',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.matchaDark,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Material(
                        color: isCustomPath
                            ? AppTheme.matchaTint
                            : AppTheme.matchaMist,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.pillRadius),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => _showCustomPathModal(context, state),
                          borderRadius:
                              BorderRadius.circular(AppSpacing.pillRadius),
                          child: Container(
                            constraints: const BoxConstraints(
                              minHeight: AppSpacing.minTapHeight,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                AppSpacing.pillRadius,
                              ),
                              border: Border.all(
                                color: isCustomPath
                                    ? AppTheme.matchaPrimary
                                    : AppTheme.borderLight,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.folder_open,
                                  size: 14,
                                  color: isCustomPath
                                      ? AppTheme.matchaDark
                                      : AppTheme.textPrimary,
                                ),
                                const SizedBox(width: 6),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 200),
                                  child: Text(
                                    isCustomPath
                                        ? state.organizeTarget
                                        : 'Path Kustom',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: isCustomPath
                                          ? AppTheme.matchaDark
                                          : AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  AnimatedContainer(
                    duration: AppMotion.resolve(context, AppMotion.quick),
                    curve: AppMotion.standardCurve,
                    height: AppSpacing.minTapHeight,
                    decoration: BoxDecoration(
                      color: AppTheme.background,
                      borderRadius:
                          BorderRadius.circular(AppSpacing.pillRadius),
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
                      onChanged: (val) => setState(() => _searchQuery = val),
                      decoration: InputDecoration(
                        hintText: 'Cari file atau kategori... (Ctrl+F)',
                        hintStyle: const TextStyle(
                          fontSize: 13,
                          color: AppTheme.textMuted,
                        ),
                        prefixIcon: const Icon(
                          Icons.search,
                          size: 19,
                          color: AppTheme.textSecondary,
                        ),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                tooltip: 'Bersihkan pencarian',
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                                icon: const Icon(Icons.close, size: 18),
                              )
                            : null,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                    ),
                  ),
                ],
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
                        key: ValueKey('org_err_${state.lastError}'),
                        child: _buildErrorBanner(state),
                      )
                    : const SizedBox.shrink(key: ValueKey('org_no_err')),
              ),
            ),
            if (!state.isOrganizing && plan != null && plan.items.isNotEmpty)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 28, vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${visibleItems.length} file ditemukan',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: visibleItems.isEmpty
                          ? null
                          : () => _toggleVisibleSelection(
                                state,
                                visibleItems,
                                !allSelected,
                              ),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(
                          AppSpacing.minTapHeight,
                          AppSpacing.minTapHeight,
                        ),
                      ),
                      child: Text(allSelected ? 'Batal Pilih' : 'Pilih Semua'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: _buildBody(state, plan, visibleItems),
            ),
            AnimatedSize(
              duration: animDuration,
              curve: AppMotion.standardCurve,
              alignment: Alignment.bottomCenter,
              child: AnimatedSwitcher(
                duration: animDuration,
                switchInCurve: AppMotion.entranceCurve,
                switchOutCurve: AppMotion.exitCurve,
                child: selectedItems.isNotEmpty
                    ? Container(
                        key: const ValueKey('org_bottom_bar'),
                        margin: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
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
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.matchaDark,
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.pillRadius,
                                  ),
                                ),
                                child: Text(
                                  '${selectedItems.length} item • ${formatBytes(selectedBytes)}',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              CrispPrimaryButton(
                                onPressed: _isExecuting
                                    ? null
                                    : () => _confirmAndExecute(
                                          context,
                                          state,
                                          selectedItems.length,
                                          formatBytes(selectedBytes),
                                        ),
                                isBusy: _isExecuting,
                                icon: Icons.drive_file_move_outlined,
                                label:
                                    _isExecuting ? 'Memproses...' : 'Rapihkan',
                                backgroundColor: AppTheme.matchaPrimary,
                              ),
                            ],
                          ),
                        ),
                      )
                    : const SizedBox.shrink(key: ValueKey('org_no_bar')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorBanner(AppState state) {
    return Container(
      margin: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.danger.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.danger.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: AppTheme.danger,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              state.lastError ?? '',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.danger,
              ),
            ),
          ),
          TextButton(
            onPressed: () {
              state.clearError();
              state.scanOrganizer(state.organizeTarget);
            },
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.danger,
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
            icon: const Icon(Icons.close, size: 18, color: AppTheme.danger),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    AppState state,
    OrganizeResult? plan,
    List<OrganizePlanItem> visibleItems,
  ) {
    if (state.isOrganizing) {
      return const SkeletonListPlaceholder(itemCount: 4);
    }

    if (plan == null || plan.items.isEmpty) {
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
                Icons.auto_awesome,
                color: AppTheme.matchaPrimary,
                size: 34,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Siap Merapikan',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Pilih folder lalu tekan Analisis.',
              style: TextStyle(
                fontSize: 13,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    if (visibleItems.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text(
              'Tidak ada file yang cocok',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            CrispSecondaryButton(
              onPressed: () {
                _searchController.clear();
                setState(() => _searchQuery = '');
              },
              label: 'Reset Pencarian',
              icon: Icons.filter_alt_off_outlined,
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 8),
      itemCount: visibleItems.length,
      itemBuilder: (context, index) {
        final item = visibleItems[index];
        return StaggeredEntrance(
          index: index,
          child: _buildOrganizeCard(context, item, state),
        );
      },
    );
  }

  Widget _buildFolderPill(AppState state, String key, String label) {
    final isSelected = state.organizeTarget == key;
    return Material(
      color: isSelected ? AppTheme.matchaTint : AppTheme.matchaMist,
      borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => state.scanOrganizer(key),
        borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
        child: Container(
          constraints: const BoxConstraints(minHeight: AppSpacing.minTapHeight),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
            border: Border.all(
              color: isSelected ? AppTheme.matchaPrimary : AppTheme.borderLight,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isSelected ? AppTheme.matchaDark : AppTheme.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOrganizeCard(
    BuildContext context,
    OrganizePlanItem item,
    AppState state,
  ) {
    return HoverLiftCard(
      onTap: () => _showItemDetail(context, item),
      isSelected: item.isSelected,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      semanticLabel: '${item.filename}, ${item.category}, ${item.humanSize}',
      child: Row(
        children: [
          SizedBox(
            width: AppSpacing.minTapHeight,
            height: AppSpacing.minTapHeight,
            child: Center(
              child: Checkbox(
                value: item.isSelected,
                activeColor: AppTheme.matchaPrimary,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
                onChanged: (_) => state.toggleOrganizeItem(item),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.filename,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.matchaMist,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.pillRadius),
                        border: Border.all(color: AppTheme.borderLight),
                      ),
                      child: Text(
                        item.category,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.matchaPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      item.humanSize,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(
                      Icons.arrow_forward_rounded,
                      size: 14,
                      color: AppTheme.textMuted,
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.matchaTint,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.pillRadius),
                        border: Border.all(color: AppTheme.borderLight),
                      ),
                      child: Text(
                        item.targetFolderName,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.matchaDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
