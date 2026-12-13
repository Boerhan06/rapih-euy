import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/engine_models.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import 'media_preview_widget.dart';

class FileCandidateCard extends StatelessWidget {
  final ScannedFile file;
  final VoidCallback onToggle;

  const FileCandidateCard({
    super.key,
    required this.file,
    required this.onToggle,
  });

  IconData _getCategoryIcon() {
    switch (file.category) {
      case FileCategory.windowsTemp:
        return Icons.auto_delete_outlined;
      case FileCategory.duplicate:
        return Icons.copy_rounded;
      case FileCategory.largeForgotten:
        return Icons.inventory_2_outlined;
      case FileCategory.oldInstaller:
        return Icons.download_done_rounded;
      case FileCategory.emptyFolder:
        return Icons.folder_open_outlined;
      case FileCategory.appCache:
        return Icons.web_asset_outlined;
      case FileCategory.devCache:
        return Icons.terminal_rounded;
      case FileCategory.runtimeCache:
        return Icons.memory_rounded;
      case FileCategory.archives:
        return Icons.folder_zip_outlined;
      case FileCategory.media:
        return file.isVideo ? Icons.videocam_outlined : Icons.image_outlined;
      default:
        return Icons.insert_drive_file_outlined;
    }
  }

  Color _getBadgeBg() {
    switch (file.category) {
      case FileCategory.windowsTemp:
      case FileCategory.devCache:
        return AppTheme.matchaPastel;
      case FileCategory.duplicate:
      case FileCategory.archives:
        return AppTheme.butterPastel;
      case FileCategory.largeForgotten:
      case FileCategory.runtimeCache:
        return AppTheme.peachPastel;
      default:
        return AppTheme.surfaceOatmeal;
    }
  }

  void _showDetailModal(BuildContext context) {
    final appState = context.read<AppState>();
    showDialog(
      context: context,
      builder: (ctx) => Consumer<AppState>(
        builder: (_, state, __) {
          final isMedia = file.isMedia;
          final fallbackBox = Container(
            height: 180,
            decoration: BoxDecoration(
              color: _getBadgeBg(),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Center(
              child: Icon(_getCategoryIcon(), size: 48, color: AppTheme.charcoal),
            ),
          );

          return Dialog(
            backgroundColor: AppTheme.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
            child: Container(
              width: isMedia ? 520 : 440,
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
                          color: _getBadgeBg(),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(_getCategoryIcon(), color: AppTheme.charcoal, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          isMedia ? 'Preview Media' : 'Detail File',
                          style: const TextStyle(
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
                  if (isMedia) ...[
                    const SizedBox(height: 16),
                    buildMediaFullPreview(
                      file,
                      () => appState.openFileInOs(file.path),
                      fallbackBox,
                    ),
                  ],
                  const SizedBox(height: 16),
                  _detailRow('Nama', file.filename),
                  _detailRow('Kategori', file.category.label),
                  _detailRow('Ukuran', file.humanSize),
                  _detailRow('Keterangan', file.reason),
                  if (file.lastModified != null) _detailRow('Diubah', file.lastModified!),
                  _detailRow('Lokasi', file.path),
                  if (file.hash != null) _detailRow('Hash', file.hash!),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => appState.openFileInOs(file.path),
                        icon: const Icon(Icons.open_in_new_rounded, size: 16),
                        label: const Text('Buka'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.textPrimary,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      ElevatedButton.icon(
                        onPressed: () {
                          state.toggleFileSelection(file);
                        },
                        icon: Icon(
                          file.isSelected ? Icons.check_box : Icons.check_box_outline_blank,
                          size: 18,
                        ),
                        label: Text(file.isSelected ? 'Terpilih' : 'Pilih'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: file.isSelected ? AppTheme.matchaDark : AppTheme.charcoal,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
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
              maxLines: 2,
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

  @override
  Widget build(BuildContext context) {
    final fallbackIconBox = Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        color: _getBadgeBg(),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(
        _getCategoryIcon(),
        color: AppTheme.charcoal,
        size: 22,
      ),
    );

    return InkWell(
      onTap: () => _showDetailModal(context),
      borderRadius: BorderRadius.circular(22),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: file.isSelected
                ? AppTheme.charcoal.withValues(alpha: 0.25)
                : AppTheme.borderLight,
            width: file.isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Checkbox(
              value: file.isSelected,
              activeColor: AppTheme.charcoal,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
              onChanged: (_) => onToggle(),
            ),
            const SizedBox(width: 8),
            file.isMedia
                ? buildMediaThumbnail(file, 46, fallbackIconBox)
                : fallbackIconBox,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          file.filename,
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
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: _getBadgeBg(),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          file.category.label,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${file.reason} · ${file.path}',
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
              file.humanSize,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
