import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/engine_models.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/motion_widgets.dart';
import '../widgets/quarantine_dialog.dart';

class RelocateView extends StatefulWidget {
  const RelocateView({super.key});

  @override
  State<RelocateView> createState() => _RelocateViewState();
}

class _RelocateViewState extends State<RelocateView> {
  final TextEditingController _destController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  static const String _runningTooltip =
      'Aplikasi sedang berjalan — tutup dulu lalu Pindai ulang';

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
    _destController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  String _defaultDestForDrive(DiskStats disk) {
    final mount = disk.mountPoint.endsWith('\\')
        ? disk.mountPoint
        : '${disk.mountPoint}\\';
    return '${mount}RapihMoved';
  }

  bool _isDriveSelected(AppState state, DiskStats disk) {
    final mount = disk.mountPoint.trim().toUpperCase();
    final dest = state.relocateDestRoot.trim().toUpperCase();
    if (mount.length >= 2 && dest.length >= 2) {
      return dest.startsWith(mount.substring(0, 2));
    }
    return dest.startsWith(mount);
  }

  void _showDestModal(BuildContext context, AppState state) {
    _destController.text = state.relocateDestRoot;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.modalRadius),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 440,
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.86,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
              const Text(
                'Folder Tujuan Relokasi',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Pilih folder pada drive internal NTFS selain C:.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondary,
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
                  controller: _destController,
                  autofocus: true,
                  style: const TextStyle(fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: r'Contoh: D:\RapihMoved',
                    hintStyle: TextStyle(fontSize: 13, color: AppTheme.textMuted),
                    prefixIcon: Icon(
                      Icons.drive_folder_upload,
                      size: 18,
                      color: AppTheme.textSecondary,
                    ),
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(vertical: 14),
                  ),
                  onSubmitted: (val) {
                    if (val.trim().isNotEmpty) {
                      Navigator.pop(ctx);
                      state.scanRelocate(val.trim());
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
                      final val = _destController.text.trim();
                      if (val.isNotEmpty) {
                        Navigator.pop(ctx);
                        state.scanRelocate(val);
                      }
                    },
                    label: 'Simpan',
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

  void _showHistoryModal(BuildContext context, AppState state) {
    String? restoringId;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AnimatedBuilder(
          animation: state,
          builder: (ctx, _) {
            final records = state.relocatedHistory;
            return Dialog(
              backgroundColor: AppTheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppSpacing.modalRadius),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 500,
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
                          const Expanded(
                            child: Text(
                              'Riwayat Pindah Disk',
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
                            onPressed: restoringId != null
                                ? null
                                : () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close, size: 20),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (records.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 28),
                          child: Center(
                            child: Text(
                              'Belum ada file dipindahkan.',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ),
                        )
                      else
                        ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: records.length,
                          itemBuilder: (_, idx) {
                            final r = records[idx];
                            final isRestoringThis = restoringId == r.id;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: AppTheme.background,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: AppTheme.borderLight),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${r.name} · ${r.humanSize}',
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.textPrimary,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${r.sourcePath} → ${r.targetPath}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppTheme.textMuted,
                                          ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  CrispSecondaryButton(
                                    isBusy: isRestoringThis,
                                    onPressed: restoringId != null
                                        ? null
                                        : () async {
                                            final decision = await showDialog<
                                                QuarantineDialogDecision>(
                                              context: ctx,
                                              builder: (_) => QuarantineDialog(
                                                totalCount: 1,
                                                totalHumanSize: r.humanSize,
                                                allowModeSwitch: false,
                                                customTitle: 'Pulihkan Relokasi',
                                                customInfo:
                                                    'Item "${r.name}" akan dikembalikan ke lokasi asalnya di ${r.sourcePath}.',
                                                customConfirmLabel: 'Pulihkan',
                                                customIcon:
                                                    Icons.restore_page_outlined,
                                              ),
                                            );
                                            if (decision == null ||
                                                !ctx.mounted) {
                                              return;
                                            }
                                            setModalState(
                                              () => restoringId = r.id,
                                            );
                                            try {
                                              final count = await state
                                                  .restoreRelocatedItems(
                                                [r.id],
                                              );
                                              if (ctx.mounted) {
                                                ScaffoldMessenger.of(ctx)
                                                    .showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                      count > 0
                                                          ? '${r.name} dikembalikan.'
                                                          : (state.lastError ??
                                                              'Gagal mengembalikan item.'),
                                                    ),
                                                    backgroundColor: count > 0
                                                        ? AppTheme.matchaDark
                                                        : AppTheme.danger,
                                                  ),
                                                );
                                              }
                                            } finally {
                                              if (ctx.mounted) {
                                                setModalState(
                                                  () => restoringId = null,
                                                );
                                              }
                                            }
                                          },
                                    label: isRestoringThis
                                        ? 'Memulihkan...'
                                        : 'Pulihkan',
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _showItemDetail(BuildContext context, RelocateCandidate item) {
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
                    const Expanded(
                      child: Text(
                        'Detail Relokasi',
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
                const SizedBox(height: 14),
                _detailRow('Nama', item.name),
                _detailRow('Kategori', item.category.label),
                _detailRow('Ukuran', item.humanSize),
                _detailRow('Otomatisasi', item.automationLabel),
                if (item.envVarName != null) _detailRow('Env Var', item.envVarName!),
                _detailRow(
                  'Status',
                  item.isRunning ? 'Aplikasi aktif (tutup dulu)' : 'Siap pindah',
                ),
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
            width: 88,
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

  Future<void> _confirmAndExecuteRelocate(
    BuildContext context,
    AppState state,
  ) async {
    final decision = await showDialog<QuarantineDialogDecision>(
      context: context,
      builder: (_) => QuarantineDialog(
        totalCount: state.selectedRelocateCount,
        totalHumanSize: state.selectedRelocateHumanBytes,
        allowModeSwitch: false,
        customTitle: 'Pindah Disk',
        customInfo: state.autoLinkPath
            ? 'Item dipindah ke ${state.relocateDestRoot} dengan junction dan sinkronisasi PATH otomatis.'
            : 'Item dipindah ke folder tujuan ${state.relocateDestRoot}.',
        customConfirmLabel: 'Pindah',
        customIcon: Icons.drive_file_move_outlined,
      ),
    );

    if (decision == null || !context.mounted) return;

    final res = await state.executeSelectedRelocate();
    if (!context.mounted) return;

    if (res.errors.isNotEmpty) {
      final errSummary = res.errors.join(' · ');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.movedCount > 0
                ? '${res.movedCount} dipindah (${res.humanFreed}), sebagian gagal: $errSummary'
                : 'Relokasi gagal: $errSummary',
          ),
          backgroundColor: AppTheme.danger,
        ),
      );
      return;
    }

    final skip =
        res.skippedCount > 0 ? ' (${res.skippedCount} dilewati)' : '';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${res.movedCount} item dipindah (${res.humanFreed} lega)$skip.',
        ),
        backgroundColor: AppTheme.matchaDark,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final scan = state.relocateResult;
    final items = state.filteredRelocateItems;
    final validDrives = state.validRelocateDestDrives;
    final destValidationWarning =
        state.validateRelocateDestination(state.relocateDestRoot);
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
                              'Pindah Disk',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Pindahkan file & aplikasi dari drive sistem ke drive internal NTFS lain dengan path otomatis.',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Riwayat Pindah Disk',
                        constraints: const BoxConstraints(
                          minWidth: AppSpacing.minTapHeight,
                          minHeight: AppSpacing.minTapHeight,
                        ),
                        onPressed: () => _showHistoryModal(context, state),
                        icon: const Icon(
                          Icons.history_rounded,
                          color: AppTheme.matchaDark,
                        ),
                      ),
                      const SizedBox(width: 6),
                      CrispPrimaryButton(
                        onPressed: state.isScanningRelocate
                            ? null
                            : () => state.scanRelocate(),
                        isBusy: state.isScanningRelocate,
                        icon: Icons.refresh_rounded,
                        label:
                            state.isScanningRelocate ? 'Memindai...' : 'Pindai',
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: AnimatedContainer(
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
                            onChanged: state.setRelocateSearchQuery,
                            decoration: InputDecoration(
                              hintText: 'Cari file atau aplikasi... (Ctrl+F)',
                              hintStyle: const TextStyle(
                                fontSize: 13,
                                color: AppTheme.textMuted,
                              ),
                              prefixIcon: const Icon(
                                Icons.search,
                                size: 19,
                                color: AppTheme.textSecondary,
                              ),
                              suffixIcon: state.relocateSearchQuery.isNotEmpty
                                  ? IconButton(
                                      tooltip: 'Bersihkan pencarian',
                                      constraints: const BoxConstraints(
                                        minWidth: AppSpacing.minTapHeight,
                                        minHeight: AppSpacing.minTapHeight,
                                      ),
                                      onPressed: () {
                                        _searchController.clear();
                                        state.setRelocateSearchQuery('');
                                      },
                                      icon: const Icon(Icons.close, size: 18),
                                    )
                                  : null,
                              border: InputBorder.none,
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 11),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Material(
                        color: destValidationWarning != null
                            ? AppTheme.danger.withValues(alpha: 0.08)
                            : AppTheme.matchaMist,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.pillRadius),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => _showDestModal(context, state),
                          borderRadius:
                              BorderRadius.circular(AppSpacing.pillRadius),
                          child: Container(
                            constraints: const BoxConstraints(
                              minHeight: AppSpacing.minTapHeight,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                AppSpacing.pillRadius,
                              ),
                              border: Border.all(
                                color: destValidationWarning != null
                                    ? AppTheme.danger
                                    : AppTheme.borderLight,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.folder_outlined,
                                  size: 16,
                                  color: destValidationWarning != null
                                      ? AppTheme.danger
                                      : AppTheme.matchaDark,
                                ),
                                const SizedBox(width: 6),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 140),
                                  child: Text(
                                    state.relocateDestRoot,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: destValidationWarning != null
                                          ? AppTheme.danger
                                          : AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Material(
                        color: state.autoLinkPath
                            ? AppTheme.matchaTint
                            : AppTheme.matchaMist,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.pillRadius),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () =>
                              state.setAutoLinkPath(!state.autoLinkPath),
                          borderRadius:
                              BorderRadius.circular(AppSpacing.pillRadius),
                          child: Container(
                            constraints: const BoxConstraints(
                              minHeight: AppSpacing.minTapHeight,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                AppSpacing.pillRadius,
                              ),
                              border: Border.all(
                                color: state.autoLinkPath
                                    ? AppTheme.matchaPrimary
                                    : AppTheme.borderLight,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  state.autoLinkPath
                                      ? Icons.link_rounded
                                      : Icons.link_off_rounded,
                                  size: 16,
                                  color: state.autoLinkPath
                                      ? AppTheme.matchaDark
                                      : AppTheme.textSecondary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Auto-Path',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: state.autoLinkPath
                                        ? AppTheme.matchaDark
                                        : AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Dynamic valid non-C fixed NTFS destination picker
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        const Text(
                          'Tujuan:',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (validDrives.isEmpty)
                          Container(
                            margin: const EdgeInsets.only(right: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.matchaMist,
                              borderRadius: BorderRadius.circular(
                                AppSpacing.pillRadius,
                              ),
                              border: Border.all(color: AppTheme.borderLight),
                            ),
                            child: const Text(
                              'Belum ada drive internal NTFS non-C: terdeteksi',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.matchaPrimary,
                              ),
                            ),
                          )
                        else
                          ...validDrives.map((disk) {
                            final selected = _isDriveSelected(state, disk);
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Material(
                                color: selected
                                    ? AppTheme.matchaTint
                                    : AppTheme.matchaMist,
                                borderRadius: BorderRadius.circular(
                                  AppSpacing.pillRadius,
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => state.scanRelocate(
                                    _defaultDestForDrive(disk),
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.pillRadius,
                                  ),
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minHeight: AppSpacing.minTapHeight,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(
                                        AppSpacing.pillRadius,
                                      ),
                                      border: Border.all(
                                        color: selected
                                            ? AppTheme.matchaPrimary
                                            : AppTheme.borderLight,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.storage_rounded,
                                          size: 14,
                                          color: selected
                                              ? AppTheme.matchaDark
                                              : AppTheme.textPrimary,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          '${disk.name} · ${disk.humanAvailable}',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: selected
                                                ? AppTheme.matchaDark
                                                : AppTheme.textPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        Material(
                          color: AppTheme.matchaMist,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.pillRadius),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => state.browseRelocateDestFolder(),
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
                                borderRadius: BorderRadius.circular(
                                  AppSpacing.pillRadius,
                                ),
                                border:
                                    Border.all(color: AppTheme.borderMedium),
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
                                    '+ Folder Lain',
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
                      ],
                    ),
                  ),
                  if (destValidationWarning != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.danger.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppTheme.danger.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 16,
                            color: AppTheme.danger,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              destValidationWarning,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildFilterChip(
                          label: 'Semua',
                          isSelected: state.relocateFilter == null,
                          onTap: () => state.setRelocateFilter(null),
                        ),
                        _buildFilterChip(
                          label: 'Aplikasi',
                          isSelected:
                              state.relocateFilter == RelocateCategory.app,
                          onTap: () =>
                              state.setRelocateFilter(RelocateCategory.app),
                        ),
                        _buildFilterChip(
                          label: 'Cache & Dev',
                          isSelected:
                              state.relocateFilter == RelocateCategory.devCache,
                          onTap: () =>
                              state.setRelocateFilter(RelocateCategory.devCache),
                        ),
                        _buildFilterChip(
                          label: 'File Besar',
                          isSelected: state.relocateFilter ==
                              RelocateCategory.largeFile,
                          onTap: () => state.setRelocateFilter(
                            RelocateCategory.largeFile,
                          ),
                        ),
                      ],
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
                        key: ValueKey('rel_err_${state.lastError}'),
                        child: _buildErrorBanner(state),
                      )
                    : const SizedBox.shrink(key: ValueKey('rel_no_err')),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${items.length} item · Ruang bebas tujuan: ${scan?.humanTargetFree ?? '--'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: items.isEmpty
                        ? null
                        : () => state.toggleAllRelocateSelection(true),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(
                        AppSpacing.minTapHeight,
                        AppSpacing.minTapHeight,
                      ),
                    ),
                    child: const Text('Pilih Semua'),
                  ),
                  const SizedBox(width: 4),
                  TextButton(
                    onPressed: items.isEmpty
                        ? null
                        : () => state.toggleAllRelocateSelection(false),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(
                        AppSpacing.minTapHeight,
                        AppSpacing.minTapHeight,
                      ),
                    ),
                    child: const Text('Batal Pilih'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _buildBody(state, items),
            ),
            AnimatedSize(
              duration: animDuration,
              curve: AppMotion.standardCurve,
              alignment: Alignment.bottomCenter,
              child: AnimatedSwitcher(
                duration: animDuration,
                switchInCurve: AppMotion.entranceCurve,
                switchOutCurve: AppMotion.exitCurve,
                child: state.selectedRelocateCount > 0
                    ? Container(
                        key: const ValueKey('rel_bottom_bar'),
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
                                  '${state.selectedRelocateCount} item • ${state.selectedRelocateHumanBytes}',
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
                                onPressed: state.isMovingRelocate ||
                                        destValidationWarning != null
                                    ? null
                                    : () => _confirmAndExecuteRelocate(
                                          context,
                                          state,
                                        ),
                                isBusy: state.isMovingRelocate,
                                icon: Icons.drive_file_move_outlined,
                                label: state.isMovingRelocate
                                    ? 'Memindah...'
                                    : 'Pindah',
                              ),
                            ],
                          ),
                        ),
                      )
                    : const SizedBox.shrink(key: ValueKey('rel_no_bar')),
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

  Widget _buildBody(AppState state, List<RelocateCandidate> items) {
    if (state.isScanningRelocate) {
      return const SkeletonListPlaceholder(itemCount: 4);
    }

    if (items.isEmpty) {
      final hasFilter = state.relocateFilter != null ||
          state.relocateSearchQuery.isNotEmpty;
      if (hasFilter) {
        return Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: AppTheme.matchaMist,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppTheme.borderLight),
                ),
                child: const Icon(
                  Icons.search_off_rounded,
                  color: AppTheme.textSecondary,
                  size: 34,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Tidak ada item cocok',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Ubah kata kunci pencarian atau filter kategori.',
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              CrispSecondaryButton(
                onPressed: () {
                  _searchController.clear();
                  state.setRelocateSearchQuery('');
                  state.setRelocateFilter(null);
                },
                label: 'Reset Filter',
                icon: Icons.filter_alt_off_outlined,
              ),
            ],
          ),
        );
      }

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
              'Drive Sistem Teratur',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Tidak ada kandidat untuk dipindahkan.',
              style: TextStyle(
                fontSize: 13,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 8),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return StaggeredEntrance(
          index: index,
          child: _buildRelocateCard(context, item, state),
        );
      },
    );
  }

  Widget _buildRelocateCard(
    BuildContext context,
    RelocateCandidate item,
    AppState state,
  ) {
    final badgeBg = item.category == RelocateCategory.largeFile
        ? AppTheme.matchaMist
        : AppTheme.matchaTint;
    final badgeFg = item.category == RelocateCategory.largeFile
        ? AppTheme.matchaPrimary
        : AppTheme.matchaDark;

    final iconData = item.category == RelocateCategory.app
        ? Icons.apps_rounded
        : item.category == RelocateCategory.devCache
            ? Icons.terminal_rounded
            : Icons.insert_drive_file_outlined;

    final checkboxWidget = SizedBox(
      width: AppSpacing.minTapHeight,
      height: AppSpacing.minTapHeight,
      child: Center(
        child: Checkbox(
          value: item.isSelected,
          activeColor: AppTheme.matchaPrimary,
          materialTapTargetSize: MaterialTapTargetSize.padded,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          onChanged: item.isRunning
              ? null
              : (_) => state.toggleRelocateSelection(item),
        ),
      ),
    );

    final statusBadge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: item.isRunning
            ? AppTheme.danger.withValues(alpha: 0.10)
            : badgeBg,
        borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
        border: Border.all(
          color: item.isRunning
              ? AppTheme.danger.withValues(alpha: 0.25)
              : AppTheme.borderLight,
        ),
      ),
      child: Text(
        item.isRunning ? 'Aktif' : item.automationLabel,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: item.isRunning ? AppTheme.danger : badgeFg,
        ),
      ),
    );

    return HoverLiftCard(
      onTap: () => _showItemDetail(context, item),
      isSelected: item.isSelected,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      semanticLabel: '${item.name}, ${item.humanSize}',
      child: Row(
        children: [
          if (item.isRunning)
            Tooltip(message: _runningTooltip, child: checkboxWidget)
          else
            checkboxWidget,
          const SizedBox(width: 6),
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.borderLight),
            ),
            child: Icon(iconData, color: badgeFg, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.name,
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
                    if (item.isRunning)
                      Tooltip(message: _runningTooltip, child: statusBadge)
                    else
                      statusBadge,
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${item.sourcePath} → ${item.targetPath}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.textMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Text(
            item.humanSize,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPrimary,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: isSelected ? AppTheme.matchaPrimary : AppTheme.matchaMist,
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
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isSelected ? Colors.white : AppTheme.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
