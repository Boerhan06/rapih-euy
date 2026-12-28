import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/engine_models.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import 'motion_widgets.dart';

/// Compact White & Matcha multi-disk status card.
/// Supports both expanded and compact 80px rail presentation.
class DiskSummaryCard extends StatelessWidget {
  final bool isCompact;
  final VoidCallback? onToggleCompact;

  const DiskSummaryCard({
    super.key,
    this.isCompact = false,
    this.onToggleCompact,
  });

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final disk = state.activeDisk;
    final reclaimable = state.scanResult?.humanReclaimable ?? '0 B';

    if (isCompact) {
      return _CompactDiskRailCard(
        state: state,
        disk: disk,
        reclaimable: reclaimable,
        onToggleCompact: onToggleCompact,
      );
    }

    final candidatesCount = state.scanResult?.totalCandidates ?? 0;
    final reclaimableBytes = state.scanResult?.totalReclaimableBytes ?? 0;
    final reclaimablePct = (disk != null && disk.totalSpaceBytes > 0)
        ? ((reclaimableBytes / disk.totalSpaceBytes) * 100.0).clamp(0.0, 100.0)
        : 0.0;
    final usageFraction =
        ((disk?.usagePercentage ?? 0.0) / 100.0).clamp(0.0, 1.0);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _AppBrandLogo(size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Rapih Euy',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.matchaDark,
                        letterSpacing: -0.2,
                      ),
                    ),
                    Text(
                      state.isEngineLive ? 'Storage Manager' : 'Mode Demo',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: AppTheme.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (onToggleCompact != null)
                IconButton(
                  onPressed: onToggleCompact,
                  tooltip: 'Ciutkan Sidebar',
                  icon: const Icon(Icons.chevron_left_rounded, size: 20),
                  color: AppTheme.textSecondary,
                  constraints: const BoxConstraints(
                    minWidth: AppSpacing.minTapHeight,
                    minHeight: AppSpacing.minTapHeight,
                  ),
                ),
            ],
          ),

          const SizedBox(height: 14),

          Row(
            children: [
              Expanded(
                child: Text(
                  disk?.name ?? 'Disk Utama',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
              if (disk != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.matchaMist,
                    borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
                  ),
                  child: Text(
                    disk.displayBadge,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.matchaDark,
                    ),
                  ),
                ),
              ],
            ],
          ),

          if (state.disks.length > 1) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: state.disks.take(4).map((d) {
                final isActive =
                    disk?.mountPoint.toLowerCase() == d.mountPoint.toLowerCase();
                return _DriveSwitchPill(
                  label: _shortDriveLabel(d.mountPoint),
                  tooltip: '${d.name} (${d.displayBadge})',
                  isActive: isActive,
                  onTap: () => state.setActiveDisk(d.mountPoint),
                );
              }).toList(),
            ),
          ],

          const SizedBox(height: 14),

          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              RadialStorageGauge(
                percentage: disk?.usagePercentage ?? 0.0,
                secondaryPercentage: reclaimablePct > 0 ? reclaimablePct : null,
                centerValue:
                    disk != null ? '${disk.usagePercentage.round()}%' : '--',
                subtitle: 'Terpakai',
                size: 74,
                strokeWidth: 7.5,
                isPulsing: state.isScanning,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _CompactStatLine(
                      label: 'Terpakai',
                      value: disk?.humanUsed ?? '--',
                      sublabel: 'dari ${disk?.humanTotal ?? '--'}',
                    ),
                    const SizedBox(height: 8),
                    _CompactStatLine(
                      label: 'Siap Bersih',
                      value: reclaimable,
                      valueColor: AppTheme.matchaPrimary,
                      sublabel: '$candidatesCount file',
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          AnimatedMatchaBar(
            fraction: usageFraction,
            height: 7,
          ),

          const SizedBox(height: 16),

          Row(
            children: [
              Expanded(
                child: CrispPrimaryButton(
                  label: state.isScanning
                      ? (state.isCancellingScan ? 'Batal...' : 'Batal')
                      : 'Pindai',
                  icon: state.isScanning
                      ? Icons.stop_rounded
                      : Icons.search_rounded,
                  isBusy: state.isCancellingScan,
                  backgroundColor: state.isScanning
                      ? AppTheme.matchaDark
                      : AppTheme.matchaPrimary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  onPressed: state.isScanning
                      ? (state.isCancellingScan
                          ? null
                          : () => state.cancelQuickScan())
                      : () => state.runQuickScan(),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: CrispSecondaryButton(
                  label: 'Karantina',
                  icon: Icons.shield_outlined,
                  foregroundColor: AppTheme.matchaDark,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  onPressed: () => state.setNavIndex(4),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CompactDiskRailCard extends StatelessWidget {
  final AppState state;
  final DiskStats? disk;
  final String reclaimable;
  final VoidCallback? onToggleCompact;

  const _CompactDiskRailCard({
    required this.state,
    required this.disk,
    required this.reclaimable,
    required this.onToggleCompact,
  });

  @override
  Widget build(BuildContext context) {
    final activeDisk = disk;
    final tooltipText = activeDisk != null
        ? '${activeDisk.name} (${activeDisk.displayBadge})\nTerpakai: ${activeDisk.humanUsed} / ${activeDisk.humanTotal}\nSiap bersih: $reclaimable'
        : 'Rapih Euy · Memuat info disk';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.cardShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Tooltip(
            message: 'Rapih Euy',
            child: _AppBrandLogo(size: 38),
          ),
          if (onToggleCompact != null) ...[
            const SizedBox(height: 6),
            IconButton(
              onPressed: onToggleCompact,
              tooltip: 'Lebarkan Sidebar',
              icon: const Icon(Icons.chevron_right_rounded, size: 20),
              color: AppTheme.textSecondary,
              constraints: const BoxConstraints(
                minWidth: AppSpacing.minTapHeight,
                minHeight: AppSpacing.minTapHeight,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Tooltip(
            message: tooltipText,
            child: RadialStorageGauge(
              percentage: activeDisk?.usagePercentage ?? 0.0,
              centerValue: activeDisk != null
                  ? '${activeDisk.usagePercentage.round()}%'
                  : '--',
              subtitle: '',
              size: 44,
              strokeWidth: 5,
              isPulsing: state.isScanning,
            ),
          ),
          const SizedBox(height: 8),
          Tooltip(
            message: state.isScanning ? 'Batalkan Pemindaian' : 'Pindai Cepat',
            child: Material(
              color: state.isScanning
                  ? AppTheme.matchaDark
                  : AppTheme.matchaPrimary,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                onTap: state.isScanning
                    ? (state.isCancellingScan
                        ? null
                        : () => state.cancelQuickScan())
                    : () => state.runQuickScan(),
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: AppSpacing.minTapHeight,
                  height: AppSpacing.minTapHeight,
                  child: Center(
                    child: state.isCancellingScan
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            state.isScanning
                                ? Icons.stop_rounded
                                : Icons.search_rounded,
                            size: 19,
                            color: Colors.white,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AppBrandLogo extends StatelessWidget {
  final double size;

  const _AppBrandLogo({required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppTheme.matchaTint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderLight),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        'assets/images/app_logo.png',
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const ColoredBox(
          color: AppTheme.matchaTint,
          child: Icon(
            Icons.cleaning_services_rounded,
            color: AppTheme.matchaDark,
            size: 20,
          ),
        ),
      ),
    );
  }
}

class _DriveSwitchPill extends StatelessWidget {
  final String label;
  final String tooltip;
  final bool isActive;
  final VoidCallback onTap;

  const _DriveSwitchPill({
    required this.label,
    required this.tooltip,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: isActive,
        label: 'Pilih disk $label',
        child: Material(
          color: isActive ? AppTheme.matchaPrimary : AppTheme.matchaMist,
          borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
            child: Container(
              constraints: const BoxConstraints(
                minWidth: 48,
                minHeight: AppSpacing.minTapHeight,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              alignment: Alignment.center,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: isActive ? Colors.white : AppTheme.matchaDark,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactStatLine extends StatelessWidget {
  final String label;
  final String value;
  final String sublabel;
  final Color? valueColor;

  const _CompactStatLine({
    required this.label,
    required this.value,
    required this.sublabel,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: AppTheme.textSecondary,
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: valueColor ?? AppTheme.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                sublabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppTheme.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

String _shortDriveLabel(String mountPoint) {
  final trimmed = mountPoint.trim();
  if (trimmed.length >= 2 && trimmed[1] == ':') {
    return '${trimmed[0].toUpperCase()}:';
  }
  return trimmed;
}
