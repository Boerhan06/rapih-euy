import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/disk_summary_card.dart';
import 'organizer_view.dart';
import 'quarantine_view.dart';
import 'recommendations_view.dart';
import 'relocate_view.dart';

class MainLayout extends StatelessWidget {
  const MainLayout({super.key});

  void _showStatusModal(BuildContext context, AppState state) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        child: Container(
          width: 360,
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset(
                      'assets/images/app_logo.png',
                      width: 32,
                      height: 32,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox(width: 32, height: 32),
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Rapih Euy',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _statusRow('Status', state.isEngineLive ? 'Engine Aktif' : 'Mode Demo'),
              _statusRow('Versi', 'v1.0.0 Desktop'),
              _statusRow('Karantina', '${state.quarantineIndex?.entries.length ?? 0} file'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Row(
        children: [
          Container(
            width: 340,
            decoration: const BoxDecoration(
              color: AppTheme.background,
              border: Border(
                right: BorderSide(color: AppTheme.borderLight, width: 1),
              ),
            ),
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const DiskSummaryCard(),
                        const SizedBox(height: 24),
                        _buildNavItem(
                          context,
                          index: 0,
                          icon: Icons.cleaning_services_outlined,
                          activeIcon: Icons.cleaning_services_rounded,
                          title: 'Pembersih',
                          badgeCount: state.scanResult?.totalCandidates,
                          isActive: state.currentNavIndex == 0,
                          onTap: () => state.setNavIndex(0),
                        ),
                        const SizedBox(height: 8),
                        _buildNavItem(
                          context,
                          index: 1,
                          icon: Icons.auto_awesome_mosaic_outlined,
                          activeIcon: Icons.auto_awesome_mosaic_rounded,
                          title: 'Auto-Rapih',
                          isActive: state.currentNavIndex == 1,
                          onTap: () => state.setNavIndex(1),
                        ),
                        const SizedBox(height: 8),
                        _buildNavItem(
                          context,
                          index: 2,
                          icon: Icons.drive_file_move_outlined,
                          activeIcon: Icons.drive_file_move_rounded,
                          title: 'Pindah D:',
                          badgeCount: state.relocateResult?.totalCandidates,
                          isActive: state.currentNavIndex == 2,
                          onTap: () => state.setNavIndex(2),
                        ),
                        const SizedBox(height: 8),
                        _buildNavItem(
                          context,
                          index: 3,
                          icon: Icons.shield_outlined,
                          activeIcon: Icons.shield_rounded,
                          title: 'Karantina',
                          badgeCount: state.quarantineIndex?.entries.length,
                          isActive: state.currentNavIndex == 3,
                          onTap: () => state.setNavIndex(3),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                InkWell(
                  onTap: () => _showStatusModal(context, state),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.borderLight),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: state.isEngineLive
                                ? const Color(0xFF22C55E)
                                : const Color(0xFFF59E0B),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            state.isEngineLive ? 'Engine Aktif' : 'Mode Demo',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ),
                        const Icon(Icons.info_outline, size: 15, color: AppTheme.textMuted),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: IndexedStack(
              index: state.currentNavIndex,
              children: const [
                RecommendationsView(),
                OrganizerView(),
                RelocateView(),
                QuarantineView(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem(
    BuildContext context, {
    required int index,
    required IconData icon,
    required IconData activeIcon,
    required String title,
    int? badgeCount,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isActive ? AppTheme.charcoal : Colors.transparent,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: [
            Icon(
              isActive ? activeIcon : icon,
              color: isActive ? Colors.white : AppTheme.charcoal,
              size: 20,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                  color: isActive ? Colors.white : AppTheme.textPrimary,
                ),
              ),
            ),
            if (badgeCount != null && badgeCount > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: isActive ? AppTheme.matchaPastel : AppTheme.charcoal,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  badgeCount.toString(),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isActive ? AppTheme.charcoal : Colors.white,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
