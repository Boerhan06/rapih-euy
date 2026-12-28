import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/engine_models.dart';
import '../providers/app_state.dart';
import '../services/rust_engine_service.dart';
import '../theme/app_theme.dart';
import '../widgets/background_graphics.dart';
import '../widgets/motion_widgets.dart';
import 'organizer_view.dart';
import 'overview_view.dart';
import 'quarantine_view.dart';
import 'recommendations_view.dart';
import 'relocate_view.dart';

class _NavDestination {
  final int index;
  final IconData icon;
  final IconData activeIcon;
  final String title;
  final int? badgeCount;

  const _NavDestination({
    required this.index,
    required this.icon,
    required this.activeIcon,
    required this.title,
    this.badgeCount,
  });
}

/// Top-level Alt 3 Matcha Split shell with clean 228px pure white sidebar,
/// 80px compact rail, 5-tab navigation, clickable mounted drive list, live
/// status modal, and desktop keyboard shortcuts.
class MainLayout extends StatefulWidget {
  const MainLayout({super.key});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> {
  static const double _expandedWidth = 228.0;
  static const double _compactWidth = 80.0;
  static const double _collapseBreakpoint = 1060.0;
  static const double _hardCompactBreakpoint = 720.0;

  bool? _userCompactOverride;

  void _handleRefreshShortcut(AppState state) {
    switch (state.currentNavIndex) {
      case 0:
      case 1:
        if (!state.isScanning) {
          state.runQuickScan();
        }
        break;
      case 2:
        if (!state.isOrganizing) {
          state.scanOrganizer();
        }
        break;
      case 3:
        if (!state.isScanningRelocate) {
          state.scanRelocate();
        }
        break;
      case 4:
        state.refreshQuarantine();
        break;
    }
  }

  void _handleEscapeShortcut(AppState state) {
    if (state.isScanning) {
      state.cancelQuickScan();
      return;
    }
    if (state.lastError != null) {
      state.clearError();
    }
    if (state.searchQuery.isNotEmpty) {
      state.setSearchQuery('');
    }
    if (state.relocateSearchQuery.isNotEmpty) {
      state.setRelocateSearchQuery('');
    }
  }

  void _showStatusModal(BuildContext context, AppState state) {
    final workerSummary = _resolveWorkerSummary(state);

    showDialog<void>(
      context: context,
      builder: (ctx) => _EngineMcpModal(
        state: state,
        workerSummary: workerSummary,
      ),
    );
  }

  String _resolveWorkerSummary(AppState state) {
    final scanSummary = state.scanResult?.workerSummary ?? '';
    if (scanSummary.isNotEmpty) return scanSummary;

    final jobSummary = state.activeScanJob?.workerSummary ?? '';
    if (jobSummary.isNotEmpty) return jobSummary;

    if (state.disks.isEmpty) return 'Menunggu info disk';
    return state.disks
        .take(2)
        .map((d) => '${_shortMount(d.mountPoint)} ${d.recommendedWorkers}x')
        .join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final activeIndex = state.currentNavIndex.clamp(0, 4);

    final destinations = <_NavDestination>[
      const _NavDestination(
        index: 0,
        icon: Icons.dashboard_outlined,
        activeIcon: Icons.dashboard_rounded,
        title: 'Ringkasan',
      ),
      _NavDestination(
        index: 1,
        icon: Icons.cleaning_services_outlined,
        activeIcon: Icons.cleaning_services_rounded,
        title: 'Pembersih',
        badgeCount: state.scanResult?.totalCandidates,
      ),
      _NavDestination(
        index: 2,
        icon: Icons.auto_fix_high_outlined,
        activeIcon: Icons.auto_fix_high_rounded,
        title: 'Auto-Rapih',
        badgeCount: state.organizeResult?.totalItems,
      ),
      _NavDestination(
        index: 3,
        icon: Icons.drive_file_move_outlined,
        activeIcon: Icons.drive_file_move_rounded,
        title: 'Pindah Disk',
        badgeCount: state.relocateResult?.totalCandidates,
      ),
      _NavDestination(
        index: 4,
        icon: Icons.shield_outlined,
        activeIcon: Icons.shield_rounded,
        title: 'Karantina',
        badgeCount: state.quarantineIndex?.entries.length,
      ),
    ];

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyR, control: true): () =>
            _handleRefreshShortcut(state),
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
            state.setNavIndex(0),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
            state.setNavIndex(1),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
            state.setNavIndex(2),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
            state.setNavIndex(3),
        const SingleActivator(LogicalKeyboardKey.digit5, control: true): () =>
            state.setNavIndex(4),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            _handleEscapeShortcut(state),
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        child: Scaffold(
          backgroundColor: AppTheme.background,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final forceCompact = constraints.maxWidth < _hardCompactBreakpoint;
              final autoCompact = constraints.maxWidth < _collapseBreakpoint;
              final isCompact =
                  forceCompact || (_userCompactOverride ?? autoCompact);
              final sidebarWidth = isCompact ? _compactWidth : _expandedWidth;
              final animDuration =
                  AppMotion.resolve(context, AppMotion.standard);

              return Row(
                children: [
                  AnimatedContainer(
                    duration: animDuration,
                    curve: AppMotion.standardCurve,
                    width: sidebarWidth,
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      border: const Border(
                        right: BorderSide(
                          color: AppTheme.borderLight,
                          width: 1,
                        ),
                      ),
                      boxShadow: AppTheme.softShadow,
                    ),
                    padding: EdgeInsets.symmetric(
                      horizontal: isCompact ? 10 : 14,
                      vertical: 18,
                    ),
                    child: LayoutBuilder(
                      builder: (context, innerConstraints) {
                        final renderCompact = innerConstraints.maxWidth < 180;

                        return Column(
                          crossAxisAlignment: renderCompact
                              ? CrossAxisAlignment.center
                              : CrossAxisAlignment.start,
                          children: [
                            _buildBrandHeader(
                              context,
                              isCompact: renderCompact,
                              canToggle: !forceCompact,
                              onToggle: () {
                                setState(() {
                                  _userCompactOverride = !isCompact;
                                });
                              },
                            ),
                            const SizedBox(height: 18),
                            Expanded(
                              child: SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment: renderCompact
                                      ? CrossAxisAlignment.center
                                      : CrossAxisAlignment.start,
                                  children: [
                                    for (var i = 0;
                                        i < destinations.length;
                                        i++) ...[
                                      if (i > 0) const SizedBox(height: 4),
                                      _buildNavItem(
                                        context,
                                        destination: destinations[i],
                                        isActive: activeIndex ==
                                            destinations[i].index,
                                        isCompact: renderCompact,
                                        onTap: () => state
                                            .setNavIndex(destinations[i].index),
                                      ),
                                    ],
                                    if (state.disks.isNotEmpty) ...[
                                      const SizedBox(height: 18),
                                      const Divider(
                                        height: 1,
                                        color: AppTheme.borderLight,
                                      ),
                                      const SizedBox(height: 14),
                                      _buildMountedDrivesSection(
                                        context,
                                        state: state,
                                        isCompact: renderCompact,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            _buildStatusButton(
                              context,
                              state: state,
                              isCompact: renderCompact,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      children: [
                        const Positioned.fill(
                          child: BackgroundGraphics(),
                        ),
                        _AnimatedTabHost(
                          activeIndex: activeIndex,
                          children: const [
                            OverviewView(),
                            RecommendationsView(),
                            OrganizerView(),
                            RelocateView(),
                            QuarantineView(),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildBrandHeader(
    BuildContext context, {
    required bool isCompact,
    required bool canToggle,
    required VoidCallback onToggle,
  }) {
    if (isCompact) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Tooltip(
            message: 'Rapih Euy · Storage Manager',
            child: _SidebarBrandLogo(size: 38),
          ),
          if (canToggle) ...[
            const SizedBox(height: 8),
            IconButton(
              onPressed: onToggle,
              tooltip: 'Lebarkan Sidebar',
              icon: const Icon(Icons.chevron_right_rounded, size: 20),
              color: AppTheme.textSecondary,
              constraints: const BoxConstraints(
                minWidth: AppSpacing.minTapHeight,
                minHeight: AppSpacing.minTapHeight,
              ),
            ),
          ],
        ],
      );
    }

    return Row(
      children: [
        const _SidebarBrandLogo(size: 38),
        const SizedBox(width: 10),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Rapih Euy',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.matchaDark,
                  letterSpacing: -0.3,
                ),
              ),
              Text(
                'Storage Manager',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.textMuted,
                ),
              ),
            ],
          ),
        ),
        if (canToggle)
          IconButton(
            onPressed: onToggle,
            tooltip: 'Ciutkan Sidebar',
            icon: const Icon(Icons.chevron_left_rounded, size: 20),
            color: AppTheme.textSecondary,
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTapHeight,
              minHeight: AppSpacing.minTapHeight,
            ),
            padding: EdgeInsets.zero,
          ),
      ],
    );
  }

  Widget _buildNavItem(
    BuildContext context, {
    required _NavDestination destination,
    required bool isActive,
    required bool isCompact,
    required VoidCallback onTap,
  }) {
    final badgeCount = destination.badgeCount ?? 0;
    final animDuration = AppMotion.resolve(context, AppMotion.standard);

    if (isCompact) {
      final tooltipLabel = badgeCount > 0
          ? '${destination.title} ($badgeCount)'
          : destination.title;

      return Tooltip(
        message: tooltipLabel,
        child: Semantics(
          button: true,
          selected: isActive,
          label: tooltipLabel,
          child: AnimatedContainer(
            duration: animDuration,
            curve: AppMotion.standardCurve,
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: isActive ? AppTheme.matchaTint : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(14),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(
                      isActive ? destination.activeIcon : destination.icon,
                      color: isActive
                          ? AppTheme.matchaDark
                          : AppTheme.textSecondary,
                      size: 20,
                    ),
                    if (badgeCount > 0)
                      Positioned(
                        right: 9,
                        top: 9,
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            color: AppTheme.matchaPrimary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Semantics(
      button: true,
      selected: isActive,
      label: destination.title,
      child: AnimatedContainer(
        duration: animDuration,
        curve: AppMotion.standardCurve,
        decoration: BoxDecoration(
          color: isActive ? AppTheme.matchaTint : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              constraints: const BoxConstraints(
                minHeight: AppSpacing.minTapHeight,
              ),
              padding: const EdgeInsets.only(
                left: 6,
                right: 12,
                top: 10,
                bottom: 10,
              ),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: animDuration,
                    curve: AppMotion.standardCurve,
                    width: 3,
                    height: isActive ? 20 : 0,
                    decoration: BoxDecoration(
                      color: AppTheme.matchaPrimary,
                      borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Icon(
                    isActive ? destination.activeIcon : destination.icon,
                    color: isActive
                        ? AppTheme.matchaDark
                        : AppTheme.textSecondary,
                    size: 19,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      destination.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight:
                            isActive ? FontWeight.w700 : FontWeight.w600,
                        color: isActive
                            ? AppTheme.matchaDark
                            : AppTheme.textSecondary,
                      ),
                    ),
                  ),
                  if (badgeCount > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isActive
                            ? AppTheme.matchaPrimary
                            : AppTheme.matchaMist,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.pillRadius),
                      ),
                      child: Text(
                        badgeCount.toString(),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: isActive ? Colors.white : AppTheme.matchaDark,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMountedDrivesSection(
    BuildContext context, {
    required AppState state,
    required bool isCompact,
  }) {
    final activeMount = state.activeDisk?.mountPoint.toLowerCase();

    if (isCompact) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final disk in state.disks.take(3)) ...[
            Tooltip(
              message:
                  '${disk.mountPoint} ${disk.name} · ${disk.humanAvailable} bebas',
              child: Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Material(
                  color: disk.mountPoint.toLowerCase() == activeMount
                      ? AppTheme.matchaMist
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    onTap: () => state.setActiveDisk(disk.mountPoint),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 48,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: disk.mountPoint.toLowerCase() == activeMount
                              ? AppTheme.matchaSoft
                              : AppTheme.borderLight,
                        ),
                      ),
                      child: Text(
                        _shortMount(disk.mountPoint),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: disk.mountPoint.toLowerCase() == activeMount
                              ? AppTheme.matchaDark
                              : AppTheme.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 6, bottom: 8),
          child: Text(
            'DRIVE TERPASANG',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppTheme.textMuted,
              letterSpacing: 0.6,
            ),
          ),
        ),
        for (final disk in state.disks) ...[
          _buildMiniDriveItem(
            disk: disk,
            isActive: disk.mountPoint.toLowerCase() == activeMount,
            onTap: () => state.setActiveDisk(disk.mountPoint),
          ),
          const SizedBox(height: 4),
        ],
      ],
    );
  }

  Widget _buildMiniDriveItem({
    required DiskStats disk,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    final label = _formatMiniDriveLabel(disk);

    return Tooltip(
      message: '${disk.name} (${disk.mountPoint}) · ${disk.humanAvailable} bebas dari ${disk.humanTotal}',
      child: Semantics(
        button: true,
        selected: isActive,
        label: 'Pilih drive $label',
        child: Material(
          color: isActive ? AppTheme.matchaMist : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isActive ? AppTheme.matchaSoft : Colors.transparent,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _driveIcon(disk),
                    size: 15,
                    color: isActive
                        ? AppTheme.matchaPrimary
                        : AppTheme.textMuted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight:
                            isActive ? FontWeight.w700 : FontWeight.w500,
                        color: isActive
                            ? AppTheme.matchaDark
                            : AppTheme.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusButton(
    BuildContext context, {
    required AppState state,
    required bool isCompact,
  }) {
    final statusColor =
        state.isEngineLive ? AppTheme.matchaPrimary : AppTheme.matchaSoft;
    final statusLabel = state.isEngineLive ? 'Engine Aktif' : 'Mode Demo';

    if (isCompact) {
      return Tooltip(
        message: 'Status Engine & MCP Server',
        child: Material(
          color: AppTheme.matchaMist,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: () => _showStatusModal(context, state),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              width: 48,
              height: AppSpacing.minTapHeight,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.borderLight),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const Text(
                    'MCP',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.matchaDark,
                      letterSpacing: 0.3,
                    ),
                  ),
                  Positioned(
                    right: 8,
                    top: 8,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Tooltip(
      message: 'Status Engine & MCP Server',
      child: Material(
        color: AppTheme.matchaMist,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: () => _showStatusModal(context, state),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            constraints: const BoxConstraints(minHeight: AppSpacing.minTapHeight),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.borderLight),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    statusLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.matchaDark,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.matchaTint,
                    borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
                    border: Border.all(color: AppTheme.matchaSoft),
                  ),
                  child: const Text(
                    'MCP',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.matchaDark,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  IconData _driveIcon(DiskStats disk) {
    if (disk.isUsbOrRemovable) return Icons.usb_rounded;
    if (disk.isHdd) return Icons.album_outlined;
    return Icons.storage_rounded;
  }

  String _formatMiniDriveLabel(DiskStats disk) {
    final mount = disk.mountPoint.trim();
    final shortName = disk.name
        .replaceAll(RegExp(r'\s*\([A-Za-z]:\\?\)'), '')
        .trim();
    final title = shortName.isNotEmpty ? '$mount $shortName' : mount;
    return '$title · ${disk.humanAvailable} bebas';
  }

  String _shortMount(String mountPoint) {
    final trimmed = mountPoint.trim();
    if (trimmed.length >= 2 && trimmed[1] == ':') {
      return '${trimmed[0].toUpperCase()}:';
    }
    return trimmed;
  }
}

class _EngineMcpModal extends StatefulWidget {
  final AppState state;
  final String workerSummary;

  const _EngineMcpModal({
    required this.state,
    required this.workerSummary,
  });

  @override
  State<_EngineMcpModal> createState() => _EngineMcpModalState();
}

class _EngineMcpModalState extends State<_EngineMcpModal> {
  final RustEngineService _engine = RustEngineService();
  Map<String, dynamic>? _mcpStatus;
  bool _isLoading = true;
  String? _busyAction;
  String? _feedbackMessage;
  bool _feedbackIsError = false;
  bool _toolsExpanded = true;

  @override
  void initState() {
    super.initState();
    _loadMcpStatus();
  }

  Future<void> _loadMcpStatus() async {
    try {
      final status = await _engine.getMcpStatus();
      if (!mounted) return;
      setState(() {
        _mcpStatus = status;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _feedbackMessage = 'Gagal memuat status MCP: $e';
        _feedbackIsError = true;
      });
    }
  }

  Future<void> _installMcp() async {
    if (_busyAction != null) return;
    setState(() {
      _busyAction = 'install';
      _feedbackMessage = null;
      _feedbackIsError = false;
    });
    try {
      final updated = await _engine.installMcpAntigravity();
      if (!mounted) return;
      setState(() {
        _mcpStatus = updated;
        _busyAction = null;
        _feedbackMessage =
            'MCP Server rapih-euy berhasil dipasang ke Antigravity.';
        _feedbackIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busyAction = null;
        _feedbackMessage = 'Gagal memasang MCP: $e';
        _feedbackIsError = true;
      });
    }
  }

  Future<void> _uninstallMcp() async {
    if (_busyAction != null) return;
    setState(() {
      _busyAction = 'uninstall';
      _feedbackMessage = null;
      _feedbackIsError = false;
    });
    try {
      final updated = await _engine.uninstallMcpAntigravity();
      if (!mounted) return;
      setState(() {
        _mcpStatus = updated;
        _busyAction = null;
        _feedbackMessage = 'MCP Server rapih-euy dilepas dari Antigravity.';
        _feedbackIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busyAction = null;
        _feedbackMessage = 'Gagal melepas MCP: $e';
        _feedbackIsError = true;
      });
    }
  }

  Future<void> _copyConfig(String snippet) async {
    if (snippet.trim().isEmpty) return;
    try {
      await Clipboard.setData(ClipboardData(text: snippet));
    } catch (_) {
      // Ignore platform clipboard errors in headless environments
    }
    if (!mounted) return;
    setState(() {
      _feedbackMessage = 'Config MCP disalin';
      _feedbackIsError = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final installed = _mcpStatus?['installed_in_antigravity'] == true;
    final pathMatches = _mcpStatus?['path_matches_current'] == true;
    final configPath = (_mcpStatus?['config_path'] as String?) ?? '';
    final configSnippet = (_mcpStatus?['config_snippet'] as String?) ?? '';
    final rawTools = (_mcpStatus?['tools'] as List<dynamic>?) ?? const [];
    final tools = rawTools.whereType<Map>().map((t) {
      return (
        name: (t['name'] ?? '').toString(),
        description: (t['description'] ?? '').toString(),
        readOnly: t['read_only'] == true,
        destructive: t['destructive'] == true,
      );
    }).toList();

    final statusChipLabel = _isLoading
        ? 'Memuat...'
        : installed
            ? (pathMatches ? 'Terpasang di Antigravity' : 'Path Perlu Diperbarui')
            : 'Belum Terpasang';

    return Dialog(
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.modalRadius),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(AppSpacing.modalRadius),
            boxShadow: AppTheme.panelShadow,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const _SidebarBrandLogo(size: 36),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Engine & MCP Server',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.matchaDark,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: installed && pathMatches
                                  ? AppTheme.matchaTint
                                  : AppTheme.matchaMist,
                              borderRadius: BorderRadius.circular(
                                AppSpacing.pillRadius,
                              ),
                              border: Border.all(
                                color: installed
                                    ? AppTheme.matchaSoft
                                    : AppTheme.borderLight,
                              ),
                            ),
                            child: Text(
                              statusChipLabel,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: installed
                                    ? AppTheme.matchaDark
                                    : AppTheme.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      tooltip: 'Tutup',
                      icon: const Icon(Icons.close_rounded, size: 20),
                      color: AppTheme.textSecondary,
                      constraints: const BoxConstraints(
                        minWidth: AppSpacing.minTapHeight,
                        minHeight: AppSpacing.minTapHeight,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _buildEngineSummaryStrip(),
                const SizedBox(height: 18),
                const Divider(height: 1, color: AppTheme.borderLight),
                const SizedBox(height: 16),
                const Text(
                  'Integrasi MCP Server',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.matchaDark,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Kontrol Rapih Euy langsung dari Antigravity, Claude Desktop, atau Cursor via stdio MCP.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: AppTheme.matchaPrimary,
                        ),
                      ),
                    ),
                  )
                else ...[
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      if (!installed || !pathMatches)
                        CrispPrimaryButton(
                          label: installed
                              ? 'Perbarui Path'
                              : 'Pasang ke Antigravity',
                          icon: installed
                              ? Icons.sync_rounded
                              : Icons.extension_rounded,
                          isBusy: _busyAction == 'install',
                          onPressed: _busyAction != null ? null : _installMcp,
                        ),
                      if (installed)
                        CrispSecondaryButton(
                          label: 'Lepas',
                          icon: Icons.link_off_rounded,
                          isBusy: _busyAction == 'uninstall',
                          foregroundColor: AppTheme.danger,
                          borderColor: AppTheme.danger.withValues(alpha: 0.35),
                          onPressed: _busyAction != null ? null : _uninstallMcp,
                        ),
                      CrispSecondaryButton(
                        label: 'Salin Config',
                        icon: Icons.copy_rounded,
                        onPressed: configSnippet.isEmpty
                            ? null
                            : () => _copyConfig(configSnippet),
                      ),
                    ],
                  ),
                  if (_feedbackMessage != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: _feedbackIsError
                            ? AppTheme.danger.withValues(alpha: 0.08)
                            : AppTheme.matchaTint,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _feedbackIsError
                              ? AppTheme.danger.withValues(alpha: 0.3)
                              : AppTheme.matchaSoft,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _feedbackIsError
                                ? Icons.error_outline_rounded
                                : Icons.check_circle_outline_rounded,
                            size: 16,
                            color: _feedbackIsError
                                ? AppTheme.danger
                                : AppTheme.matchaPrimary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _feedbackMessage!,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: _feedbackIsError
                                    ? AppTheme.danger
                                    : AppTheme.matchaDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Konfigurasi JSON',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.matchaDark,
                        ),
                      ),
                      if (configPath.isNotEmpty)
                        Flexible(
                          child: Text(
                            configPath,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.textMuted,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.matchaMist,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.borderLight),
                    ),
                    child: SelectableText(
                      configSnippet.isNotEmpty
                          ? configSnippet
                          : '{ "mcpServers": {} }',
                      style: const TextStyle(
                        fontFamily: 'Consolas',
                        fontFamilyFallback: ['monospace'],
                        fontSize: 11.5,
                        height: 1.45,
                        color: AppTheme.matchaDark,
                      ),
                    ),
                  ),
                  if (tools.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    InkWell(
                      onTap: () =>
                          setState(() => _toolsExpanded = !_toolsExpanded),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: AppSpacing.minTapHeight,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Row(
                          children: [
                            Text(
                              'Tools MCP Tersedia (${tools.length})',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.matchaDark,
                              ),
                            ),
                            const Spacer(),
                            Icon(
                              _toolsExpanded
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              size: 20,
                              color: AppTheme.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_toolsExpanded) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final tool in tools)
                            Tooltip(
                              message: tool.description.isNotEmpty
                                  ? tool.description
                                  : tool.name,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: tool.readOnly
                                      ? AppTheme.matchaMist
                                      : AppTheme.surface,
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.pillRadius,
                                  ),
                                  border: Border.all(
                                    color: tool.destructive
                                        ? AppTheme.danger.withValues(alpha: 0.4)
                                        : tool.readOnly
                                            ? AppTheme.borderLight
                                            : AppTheme.matchaSoft,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      tool.name,
                                      style: const TextStyle(
                                        fontFamily: 'Consolas',
                                        fontFamilyFallback: ['monospace'],
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.matchaDark,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tool.destructive
                                            ? AppTheme.danger
                                                .withValues(alpha: 0.1)
                                            : tool.readOnly
                                                ? AppTheme.matchaTint
                                                : AppTheme.matchaPrimary
                                                    .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(
                                          AppSpacing.pillRadius,
                                        ),
                                      ),
                                      child: Text(
                                        tool.readOnly ? 'Baca' : 'Aksi',
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w700,
                                          color: tool.destructive
                                              ? AppTheme.danger
                                              : AppTheme.matchaDark,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEngineSummaryStrip() {
    final modeText = widget.state.isEngineLive
        ? 'Engine Aktif (Rust)'
        : 'Mode Demo (Offline)';
    final items = <(String, String)>[
      ('Mode Engine', modeText),
      ('Disk Terdeteksi', '${widget.state.disks.length} drive'),
      ('Worker Adaptif', widget.workerSummary),
      ('Pintasan', 'Ctrl+1..5, Ctrl+R, Esc'),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.matchaMist,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.cardShadow,
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 10,
        children: [
          for (final item in items)
            SizedBox(
              width: 224,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.$1,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.textMuted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.matchaDark,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SidebarBrandLogo extends StatelessWidget {
  final double size;

  const _SidebarBrandLogo({required this.size});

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
        errorBuilder: (_, __, ___) => const Icon(
          Icons.cleaning_services_rounded,
          color: AppTheme.matchaDark,
          size: 20,
        ),
      ),
    );
  }
}

/// Preserves scroll and input state across all tabs with [IndexedStack] while
/// playing a crisp opacity fade + 10px vertical glide when [activeIndex] changes.
class _AnimatedTabHost extends StatefulWidget {
  final int activeIndex;
  final List<Widget> children;

  const _AnimatedTabHost({
    required this.activeIndex,
    required this.children,
  });

  @override
  State<_AnimatedTabHost> createState() => _AnimatedTabHostState();
}

class _AnimatedTabHostState extends State<_AnimatedTabHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  CurvedAnimation? _curvedAnim;
  late Animation<double> _opacity;
  late Animation<double> _offsetY;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.standard,
      value: 1.0,
    );
    final curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotion.entranceCurve,
    );
    _curvedAnim = curved;
    _opacity = Tween<double>(begin: 0.84, end: 1.0).animate(curved);
    _offsetY = Tween<double>(begin: 10.0, end: 0.0).animate(curved);
  }

  @override
  void didUpdateWidget(covariant _AnimatedTabHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeIndex != widget.activeIndex) {
      final duration = AppMotion.resolve(context, AppMotion.standard);
      _controller.duration = duration;
      if (duration == Duration.zero) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _curvedAnim?.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final indexedStack = IndexedStack(
      index: widget.activeIndex,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          TickerMode(
            enabled: i == widget.activeIndex,
            child: widget.children[i],
          ),
      ],
    );

    if (AppMotion.isReducedMotion(context)) {
      return indexedStack;
    }

    return AnimatedBuilder(
      animation: _controller,
      child: indexedStack,
      builder: (context, child) {
        return Opacity(
          opacity: _opacity.value.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, _offsetY.value),
            child: child,
          ),
        );
      },
    );
  }
}
