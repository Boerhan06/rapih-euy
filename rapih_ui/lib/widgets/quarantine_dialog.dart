import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class QuarantineDialog extends StatelessWidget {
  final int totalCount;
  final String totalHumanSize;
  final bool isDirectDelete;
  final String? customTitle;
  final String? customInfo;
  final String? customConfirmLabel;
  final IconData? customIcon;
  final VoidCallback onConfirm;

  const QuarantineDialog({
    super.key,
    required this.totalCount,
    required this.totalHumanSize,
    this.isDirectDelete = false,
    this.customTitle,
    this.customInfo,
    this.customConfirmLabel,
    this.customIcon,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final badgeBg = isDirectDelete ? AppTheme.peachPastel : AppTheme.matchaPastel;
    final badgeIconColor = isDirectDelete ? Colors.red.shade700 : AppTheme.matchaDark;
    final title = customTitle ?? (isDirectDelete ? 'Hapus Permanen' : 'Karantina File');
    final infoText = customInfo ??
        (isDirectDelete
            ? 'File dihapus permanen dari disk dan tidak dapat dipulihkan.'
            : 'File dipindahkan ke karantina dan dapat dipulihkan kapan saja.');
    final buttonLabel = customConfirmLabel ?? (isDirectDelete ? 'Hapus' : 'Karantina');
    final buttonColor = isDirectDelete ? Colors.red.shade700 : AppTheme.charcoal;
    final iconData = customIcon ??
        (isDirectDelete ? Icons.delete_forever_outlined : Icons.shield_outlined);

    return Dialog(
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
      ),
      child: Container(
        width: 400,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    iconData,
                    color: badgeIconColor,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceOatmeal,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '$totalCount file · $totalHumanSize',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 18),

            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDirectDelete
                    ? AppTheme.peachPastel.withValues(alpha: 0.45)
                    : AppTheme.surfaceOatmeal,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    isDirectDelete ? Icons.warning_amber_rounded : Icons.info_outline,
                    color: isDirectDelete ? Colors.red.shade700 : AppTheme.charcoal,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      infoText,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppTheme.textPrimary,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.textSecondary,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  child: const Text('Batal'),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    onConfirm();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: buttonColor,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  child: Text(buttonLabel),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
