import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/engine_models.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/motion_widgets.dart';

/// Home dashboard ("Ringkasan") implemented with the Alternatif 3 Matcha Split
/// layout: Center Workspace (drive cards + top cleanup recommendations) paired
/// with a fixed 336px Right Summary Inspector panel on wide screens, stacking
/// cleanly on narrower viewports.
class OverviewView extends StatelessWidget {
  const OverviewView({super.key});

  static const double _splitBreakpoint = 860.0;
  static const double _inspectorWidth = 336.0;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final activeDisk = state.activeDisk;
    final scanResult = state.scanResult;
    final activeJob = state.activeScanJob;
    final showLiveBanner = state.isScanning || (activeJob?.isRunning ?? false);

    return ColoredBox(
      color: Colors.transparent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isSplit = constraints.maxWidth >= _splitBreakpoint;
          final horizontalPad = constraints.maxWidth >= 600 ? 28.0 : 18.0;

          final centerWorkspace = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _OverviewTopBar(state: state),
              if (state.customScanFolders.isNotEmpty) ...[
                const SizedBox(height: 12),
                _CustomFoldersRow(state: state),
              ],
              _ErrorBannerSlot(state: state),
              _LiveScanBannerSlot(
                visible: showLiveBanner,
                state: state,
                job: activeJob,
              ),
              const SizedBox(height: 20),
              StaggeredEntrance(
                index: 0,
                child: _DriveCardsSection(state: state),
              ),
              const SizedBox(height: 22),
              StaggeredEntrance(
                index: 1,
                child: _TopRecommendationsCard(
                  state: state,
                  scanResult: scanResult,
                ),
              ),
            ],
          );

          final rightInspector = StaggeredEntrance(
            index: 2,
            child: _RightSummaryInspectorPanel(
              state: state,
              activeDisk: activeDisk,
              scanResult: scanResult,
            ),
          );

          return Scrollbar(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                horizontalPad,
                24,
                horizontalPad,
                32,
              ),
              child: isSplit
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: centerWorkspace),
                        const SizedBox(width: AppSpacing.lg),
                        SizedBox(
                          width: _inspectorWidth,
                          child: rightInspector,
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        centerWorkspace,
                        const SizedBox(height: AppSpacing.lg),
                        rightInspector,
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }
}

class _OverviewTopBar extends StatelessWidget {
  final AppState state;

  const _OverviewTopBar({required this.state});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.sm,
      children: [
        const Text(
          'Ringkasan',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            color: AppTheme.matchaDark,
            letterSpacing: -0.5,
          ),
        ),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _DuplicateTogglePill(
              enabled: state.includeDuplicatesScan,
              onToggle: () => state.setIncludeDuplicatesScan(
                !state.includeDuplicatesScan,
              ),
            ),
            _AddFolderPill(
              onPressed: () => state.addCustomScanFolder(),
            ),
          ],
        ),
      ],
    );
  }
}

class _DuplicateTogglePill extends StatelessWidget {
  final bool enabled;
  final VoidCallback onToggle;

  const _DuplicateTogglePill({
    required this.enabled,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final duration = AppMotion.resolve(context, AppMotion.quick);

    return Tooltip(
      message: 'Sertakan deteksi file duplikat (hash BLAKE3)',
      child: Semantics(
        button: true,
        toggled: enabled,
        label: 'Duplikat',
        child: AnimatedContainer(
          duration: duration,
          curve: AppMotion.standardCurve,
          decoration: BoxDecoration(
            color: enabled ? AppTheme.matchaTint : AppTheme.surface,
            borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
            border: Border.all(
              color: enabled ? AppTheme.matchaSoft : AppTheme.borderLight,
            ),
            boxShadow: AppTheme.softShadow,
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onToggle,
              borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
              child: Container(
                constraints: const BoxConstraints(
                  minHeight: AppSpacing.minTapHeight,
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      enabled
                          ? Icons.check_rounded
                          : Icons.check_box_outline_blank_rounded,
                      size: 16,
                      color: enabled
                          ? AppTheme.matchaPrimary
                          : AppTheme.textSecondary,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      'Duplikat',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: enabled
                            ? AppTheme.matchaDark
                            : AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AddFolderPill extends StatelessWidget {
  final VoidCallback onPressed;

  const _AddFolderPill({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Tambahkan folder kustom ke target pemindaian',
      child: Semantics(
        button: true,
        label: 'Tambah Folder Target',
        child: Container(
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
            border: Border.all(color: AppTheme.borderLight),
            boxShadow: AppTheme.softShadow,
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
              child: Container(
                constraints: const BoxConstraints(
                  minHeight: AppSpacing.minTapHeight,
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.add_rounded,
                      size: 17,
                      color: AppTheme.matchaPrimary,
                    ),
                    SizedBox(width: 6),
                    Text(
                      'Folder',
                      style: TextStyle(
                        fontSize: 12.5,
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
      ),
    );
  }
}

class _CustomFoldersRow extends StatelessWidget {
  final AppState state;

  const _CustomFoldersRow({required this.state});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final folder in state.customScanFolders)
          _CustomFolderChip(
            path: folder,
            onRemove: () => state.removeCustomScanFolder(folder),
          ),
        TextButton.icon(
          onPressed: state.clearCustomScanTargets,
          icon: const Icon(Icons.restart_alt_rounded, size: 16),
          label: const Text('Reset'),
          style: TextButton.styleFrom(
            foregroundColor: AppTheme.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _CustomFolderChip extends StatelessWidget {
  final String path;
  final VoidCallback onRemove;

  const _CustomFolderChip({
    required this.path,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: path,
      child: Container(
        constraints: const BoxConstraints(
          minHeight: AppSpacing.minTapHeight,
          maxWidth: 260,
        ),
        padding: const EdgeInsets.only(left: 12, right: 2),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
          border: Border.all(color: AppTheme.borderLight),
          boxShadow: AppTheme.softShadow,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.folder_outlined,
              size: 16,
              color: AppTheme.matchaPrimary,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                _compactFolderLabel(path),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPrimary,
                ),
              ),
            ),
            IconButton(
              onPressed: onRemove,
              tooltip: 'Hapus folder target',
              icon: const Icon(Icons.close_rounded, size: 16),
              color: AppTheme.textSecondary,
              constraints: const BoxConstraints(
                minWidth: AppSpacing.minTapHeight,
                minHeight: AppSpacing.minTapHeight,
              ),
              padding: EdgeInsets.zero,
            ),
          ],
        ),
      ),
    );
  }

  String _compactFolderLabel(String raw) {
    final normalized = raw.replaceAll('/', '\\');
    final parts = normalized.split('\\').where((p) => p.isNotEmpty).toList();
    if (parts.length <= 2) return raw;
    return '${parts.first}\\...\\${parts.last}';
  }
}

class _ErrorBannerSlot extends StatelessWidget {
  final AppState state;

  const _ErrorBannerSlot({required this.state});

  @override
  Widget build(BuildContext context) {
    final error = state.lastError;
    final duration = AppMotion.resolve(context, AppMotion.standard);

    return AnimatedSize(
      duration: duration,
      curve: AppMotion.standardCurve,
      alignment: Alignment.topCenter,
      child: error == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: AppTheme.danger.withValues(alpha: 0.35),
                  ),
                  boxShadow: AppTheme.softShadow,
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          color: AppTheme.danger,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 420),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Pemindaian Terkendala',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.danger,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  error,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: state.clearError,
                          style: TextButton.styleFrom(
                            foregroundColor: AppTheme.textSecondary,
                          ),
                          child: const Text('Tutup'),
                        ),
                        const SizedBox(width: 6),
                        CrispSecondaryButton(
                          label: 'Coba Lagi',
                          icon: Icons.refresh_rounded,
                          foregroundColor: AppTheme.matchaDark,
                          onPressed: state.isScanning
                              ? null
                              : () => state.runQuickScan(),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _LiveScanBannerSlot extends StatelessWidget {
  final bool visible;
  final AppState state;
  final ScanJobStatus? job;

  const _LiveScanBannerSlot({
    required this.visible,
    required this.state,
    required this.job,
  });

  @override
  Widget build(BuildContext context) {
    final duration = AppMotion.resolve(context, AppMotion.standard);
    final reduced = AppMotion.isReducedMotion(context);
    final progress = job?.progress;
    final phaseText = (job != null && job!.phase.isNotEmpty)
        ? job!.phase
        : 'Menyiapkan pemindaian...';
    final workerText = (job != null && job!.workerSummary.isNotEmpty)
        ? job!.workerSummary
        : _deriveWorkerHint(state);

    return AnimatedSize(
      duration: duration,
      curve: AppMotion.standardCurve,
      alignment: Alignment.topCenter,
      child: !visible
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: AppTheme.matchaPrimary.withValues(alpha: 0.35),
                    width: 1.5,
                  ),
                  boxShadow: AppTheme.cardShadow,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _MatchaPill(
                              icon: Icons.radar_rounded,
                              label: phaseText,
                              backgroundColor: AppTheme.matchaTint,
                              foregroundColor: AppTheme.matchaDark,
                            ),
                            if (workerText.isNotEmpty)
                              _MatchaPill(
                                icon: Icons.tune_rounded,
                                label: workerText,
                                backgroundColor: AppTheme.matchaMist,
                                foregroundColor: AppTheme.textSecondary,
                              ),
                            if (job != null)
                              _MatchaPill(
                                icon: Icons.insert_drive_file_outlined,
                                label:
                                    '${job!.scannedFiles} file · ${job!.humanReclaimable}',
                                backgroundColor: AppTheme.matchaMist,
                                foregroundColor: AppTheme.matchaDark,
                              ),
                          ],
                        ),
                        CrispSecondaryButton(
                          label: state.isCancellingScan
                              ? 'Membatalkan'
                              : 'Batal',
                          icon: Icons.stop_rounded,
                          isBusy: state.isCancellingScan,
                          foregroundColor: AppTheme.matchaDark,
                          onPressed: state.isCancellingScan
                              ? null
                              : () => state.cancelQuickScan(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (progress != null)
                      AnimatedMatchaBar(
                        fraction: progress.clamp(0.0, 1.0),
                        height: 8,
                        emphasizeHighUsage: false,
                      )
                    else
                      ClipRRect(
                        borderRadius:
                            BorderRadius.circular(AppSpacing.pillRadius),
                        child: LinearProgressIndicator(
                          value: reduced ? 0.3 : null,
                          minHeight: 8,
                          backgroundColor: AppTheme.matchaTint,
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            AppTheme.matchaPrimary,
                          ),
                        ),
                      ),
                    if (job != null && job!.currentTarget.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Tooltip(
                        message: job!.currentTarget,
                        child: Text(
                          job!.currentTarget,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }

  String _deriveWorkerHint(AppState state) {
    final selected = state.disks
        .where((d) => state.selectedScanDrives
            .any((m) => m.toLowerCase() == d.mountPoint.toLowerCase()))
        .toList();
    final targetDisks = selected.isNotEmpty
        ? selected
        : (state.activeDisk != null ? [state.activeDisk!] : <DiskStats>[]);
    if (targetDisks.isEmpty) return '';
    return targetDisks
        .take(2)
        .map(
          (d) => '${_shortMountLabel(d.mountPoint)} ${d.recommendedWorkers}x worker',
        )
        .join(' · ');
  }
}

class _DriveCardsSection extends StatelessWidget {
  final AppState state;

  const _DriveCardsSection({required this.state});

  @override
  Widget build(BuildContext context) {
    final disks = state.disks;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (disks.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.borderLight),
              boxShadow: AppTheme.cardShadow,
            ),
            child: const Text(
              'Belum ada disk terdeteksi.',
              style: TextStyle(
                fontSize: 13,
                color: AppTheme.textSecondary,
              ),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final maxW = constraints.maxWidth;
              final cols = maxW >= 460 ? 2 : 1;
              const gap = 14.0;
              final cardWidth = (maxW - (gap * (cols - 1))) / cols;

              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: disks.map((disk) {
                  final isSelected = state.selectedScanDrives.any(
                    (m) => m.toLowerCase() == disk.mountPoint.toLowerCase(),
                  );
                  final isActive = state.activeDisk?.mountPoint.toLowerCase() ==
                      disk.mountPoint.toLowerCase();

                  return SizedBox(
                    width: cardWidth,
                    child: _DriveCard(
                      disk: disk,
                      isSelected: isSelected,
                      isActive: isActive,
                      onTap: () {
                        state.setActiveDisk(disk.mountPoint);
                        state.toggleScanDrive(disk.mountPoint);
                      },
                    ),
                  );
                }).toList(),
              );
            },
          ),
      ],
    );
  }
}

class _DriveCard extends StatelessWidget {
  final DiskStats disk;
  final bool isSelected;
  final bool isActive;
  final VoidCallback onTap;

  const _DriveCard({
    required this.disk,
    required this.isSelected,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final mediaLabel = _driveMediaLabel(disk);
    final usageFraction = (disk.usagePercentage / 100.0).clamp(0.0, 1.0);

    return HoverLiftCard(
      onTap: onTap,
      isSelected: isSelected,
      borderRadius: 20,
      padding: const EdgeInsets.all(18),
      color: AppTheme.surface,
      borderColor: isSelected
          ? AppTheme.matchaPrimary.withValues(alpha: 0.65)
          : (isActive ? AppTheme.matchaSoft : AppTheme.borderLight),
      semanticLabel:
          '${disk.name}, $mediaLabel, ${disk.humanAvailable} bebas dari ${disk.humanTotal}, ${isSelected ? 'dipilih' : 'tidak dipilih'}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color:
                      isSelected ? AppTheme.matchaTint : AppTheme.matchaMist,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  _driveIcon(disk),
                  size: 19,
                  color: isSelected
                      ? AppTheme.matchaPrimary
                      : AppTheme.matchaDark,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      disk.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$mediaLabel · ${disk.recommendedWorkers}x worker',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppTheme.matchaPrimary
                      : AppTheme.matchaMist,
                  borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
                ),
                child: Text(
                  isSelected ? 'Dipilih' : 'Pilih',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isSelected ? Colors.white : AppTheme.matchaDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AnimatedMatchaBar(
            fraction: usageFraction,
            height: 8,
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  '${disk.humanAvailable} bebas dari ${disk.humanTotal}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${disk.usagePercentage.round()}%',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.matchaDark,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _driveMediaLabel(DiskStats disk) {
    if (disk.isUsbOrRemovable) {
      return disk.isHdd ? 'HDD Eksternal' : 'USB Flash';
    }
    if (disk.isSsd) return 'SSD Internal';
    if (disk.isHdd) return 'HDD Internal';
    return disk.displayBadge;
  }
}

class _TopRecommendationsCard extends StatelessWidget {
  final AppState state;
  final ScanResult? scanResult;

  const _TopRecommendationsCard({
    required this.state,
    required this.scanResult,
  });

  @override
  Widget build(BuildContext context) {
    final breakdown =
        scanResult?.categoryBreakdown ?? const <CategorySummary>[];
    final topCategories = breakdown.take(5).toList();
    final totalBytes = breakdown.fold<int>(0, (sum, c) => sum + c.totalBytes);

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 6,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Rekomendasi Pembersihan Teratas',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.matchaDark,
                      letterSpacing: -0.2,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Distribusi Sampah',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
              TextButton(
                onPressed: () {
                  state.setCategoryFilter(null);
                  state.setNavIndex(1);
                },
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.matchaPrimary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                ),
                child: const Text(
                  'Lihat semua →',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (scanResult == null && state.isScanning)
            const SkeletonListPlaceholder(
              itemCount: 4,
              shrinkWrap: true,
              padding: EdgeInsets.zero,
            )
          else if (scanResult == null)
            _BreakdownEmptyState(
              icon: Icons.analytics_outlined,
              message:
                  'Belum ada data pemindaian. Jalankan Pindai Cepat untuk melihat kategori file terbesar.',
              actionLabel: 'Pindai Cepat',
              onAction: state.isScanning ? null : () => state.runQuickScan(),
            )
          else if (breakdown.isEmpty)
            _BreakdownEmptyState(
              icon: Icons.check_circle_outline_rounded,
              message:
                  'Tidak ditemukan file kandidat sampah pada target yang dipilih.',
              actionLabel: 'Pindai Ulang',
              onAction: state.isScanning ? null : () => state.runQuickScan(),
            )
          else
            Column(
              children: [
                for (var i = 0; i < topCategories.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _RecommendationRow(
                    summary: topCategories[i],
                    shareFraction: totalBytes > 0
                        ? (topCategories[i].totalBytes / totalBytes)
                            .clamp(0.0, 1.0)
                        : 0.0,
                    onTap: () {
                      state.setCategoryFilter(topCategories[i].category);
                      state.setNavIndex(1);
                    },
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _RecommendationRow extends StatelessWidget {
  final CategorySummary summary;
  final double shareFraction;
  final VoidCallback onTap;

  const _RecommendationRow({
    required this.summary,
    required this.shareFraction,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pct = shareFraction * 100.0;
    final pctLabel = pct >= 1.0 ? '${pct.round()}%' : '<1%';

    return Semantics(
      button: true,
      label:
          'Buka kategori ${summary.label}, ${summary.count} item, ${summary.humanSize}',
      child: Material(
        color: AppTheme.matchaMist,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            constraints: const BoxConstraints(minHeight: 60),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.borderLight),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: AppTheme.borderLight),
                      ),
                      child: Icon(
                        _categoryIcon(summary.category),
                        size: 18,
                        color: AppTheme.matchaPrimary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            summary.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${summary.count} item · $pctLabel dari total',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: AppTheme.textSecondary,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${summary.humanSize} →',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.matchaDark,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                AnimatedMatchaBar(
                  fraction: shareFraction,
                  height: 5,
                  trackColor: AppTheme.matchaTint,
                  fillColor: AppTheme.matchaPrimary,
                  emphasizeHighUsage: false,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RightSummaryInspectorPanel extends StatelessWidget {
  final AppState state;
  final DiskStats? activeDisk;
  final ScanResult? scanResult;

  const _RightSummaryInspectorPanel({
    required this.state,
    required this.activeDisk,
    required this.scanResult,
  });

  @override
  Widget build(BuildContext context) {
    final reclaimablePct = (activeDisk != null &&
            activeDisk!.totalSpaceBytes > 0 &&
            scanResult != null)
        ? ((scanResult!.totalReclaimableBytes / activeDisk!.totalSpaceBytes) *
                100.0)
            .clamp(0.0, 100.0)
        : 0.0;

    final mountLabel = activeDisk?.mountPoint ?? r'C:\';
    final candidates = scanResult?.totalCandidates ?? 0;
    final inspectedValue = scanResult != null
        ? _formatCompactInt(scanResult!.totalScannedFiles)
        : '${state.selectedScanTargets.length} target';

    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.panelShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppTheme.matchaTint,
              borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.storage_rounded,
                  size: 14,
                  color: AppTheme.matchaPrimary,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Status Drive Aktif · $mountLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.matchaDark,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          RadialStorageGauge(
            percentage: activeDisk?.usagePercentage ?? 0.0,
            secondaryPercentage: reclaimablePct > 0 ? reclaimablePct : null,
            centerValue: activeDisk != null
                ? '${activeDisk!.usagePercentage.round()}%'
                : '--',
            subtitle: 'Terpakai',
            size: 172,
            strokeWidth: 14,
            isPulsing: state.isScanning,
          ),
          const SizedBox(height: 22),
          Text(
            scanResult?.humanReclaimable ?? '0 B',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: AppTheme.matchaDark,
              letterSpacing: -0.6,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Potensi ruang lega dari $candidates item',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _InspectorKpiTile(
                  label: 'Ruang Bebas',
                  value: activeDisk?.humanAvailable ?? '-',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _InspectorKpiTile(
                  label: 'File Diperiksa',
                  value: inspectedValue,
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            child: CrispPrimaryButton(
              label: state.isScanning
                  ? (state.isCancellingScan ? 'Membatalkan' : 'Batal')
                  : 'Pindai Cepat',
              icon: state.isScanning
                  ? Icons.stop_rounded
                  : Icons.search_rounded,
              isBusy: state.isCancellingScan,
              backgroundColor: state.isScanning
                  ? AppTheme.matchaDark
                  : AppTheme.matchaPrimary,
              onPressed: state.isScanning
                  ? (state.isCancellingScan
                      ? null
                      : () => state.cancelQuickScan())
                  : () => state.runQuickScan(),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: CrispSecondaryButton(
              label: 'Buka Karantina',
              icon: Icons.shield_outlined,
              foregroundColor: AppTheme.matchaDark,
              onPressed: () => state.setNavIndex(4),
            ),
          ),
        ],
      ),
    );
  }
}

class _InspectorKpiTile extends StatelessWidget {
  final String label;
  final String value;

  const _InspectorKpiTile({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.matchaMist,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppTheme.textMuted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: AppTheme.matchaDark,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _BreakdownEmptyState extends StatelessWidget {
  final IconData icon;
  final String message;
  final String actionLabel;
  final VoidCallback? onAction;

  const _BreakdownEmptyState({
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.matchaMist,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.borderLight),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 12,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 22, color: AppTheme.matchaPrimary),
              const SizedBox(width: 12),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Text(
                    message,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          CrispSecondaryButton(
            label: actionLabel,
            icon: Icons.search_rounded,
            foregroundColor: AppTheme.matchaDark,
            onPressed: onAction,
          ),
        ],
      ),
    );
  }
}

class _MatchaPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  const _MatchaPill({
    required this.icon,
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: foregroundColor),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: foregroundColor,
            ),
          ),
        ],
      ),
    );
  }
}

IconData _driveIcon(DiskStats disk) {
  if (disk.isUsbOrRemovable) return Icons.usb_rounded;
  if (disk.isHdd) return Icons.album_outlined;
  return Icons.storage_rounded;
}

IconData _categoryIcon(FileCategory category) {
  switch (category) {
    case FileCategory.windowsTemp:
      return Icons.cleaning_services_outlined;
    case FileCategory.duplicate:
      return Icons.content_copy_rounded;
    case FileCategory.largeForgotten:
      return Icons.inventory_2_outlined;
    case FileCategory.oldInstaller:
    case FileCategory.installers:
      return Icons.install_desktop_rounded;
    case FileCategory.emptyFolder:
      return Icons.folder_off_outlined;
    case FileCategory.appCache:
      return Icons.cached_rounded;
    case FileCategory.devCache:
    case FileCategory.developer:
      return Icons.code_rounded;
    case FileCategory.runtimeCache:
      return Icons.memory_rounded;
    case FileCategory.documents:
      return Icons.description_outlined;
    case FileCategory.media:
      return Icons.perm_media_outlined;
    case FileCategory.archives:
      return Icons.archive_outlined;
    case FileCategory.miscellaneous:
      return Icons.insert_drive_file_outlined;
  }
}

String _shortMountLabel(String mountPoint) {
  final trimmed = mountPoint.trim();
  if (trimmed.length >= 2 && trimmed[1] == ':') {
    return '${trimmed[0].toUpperCase()}:';
  }
  return trimmed;
}

String _formatCompactInt(int value) {
  final s = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final posFromRight = s.length - i;
    if (i > 0 && posFromRight % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(s[i]);
  }
  return buffer.toString();
}
