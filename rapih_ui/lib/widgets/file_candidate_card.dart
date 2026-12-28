import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/engine_models.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import 'media_preview_widget.dart';
import 'motion_widgets.dart';

class FileCandidateCard extends StatelessWidget {
  final ScannedFile file;
  final VoidCallback onToggle;
  final VoidCallback? onOpenExternal;

  const FileCandidateCard({
    super.key,
    required this.file,
    required this.onToggle,
    this.onOpenExternal,
  });

  AppState? _maybeReadState(BuildContext context) {
    try {
      return Provider.of<AppState>(context, listen: false);
    } on ProviderNotFoundException {
      return null;
    }
  }

  Future<void> _openFile(BuildContext context) async {
    if (onOpenExternal != null) {
      onOpenExternal!();
      return;
    }
    final state = _maybeReadState(context);
    if (state != null) {
      await state.openFileInOs(file.path);
    }
  }

  IconData _getCategoryIcon() {
    switch (file.category) {
      case FileCategory.windowsTemp:
        return Icons.auto_delete_outlined;
      case FileCategory.duplicate:
        return Icons.copy_rounded;
      case FileCategory.largeForgotten:
        return Icons.inventory_2_outlined;
      case FileCategory.oldInstaller:
      case FileCategory.installers:
        return Icons.download_done_rounded;
      case FileCategory.emptyFolder:
        return Icons.folder_open_outlined;
      case FileCategory.appCache:
        return Icons.web_asset_outlined;
      case FileCategory.devCache:
      case FileCategory.developer:
        return Icons.terminal_rounded;
      case FileCategory.runtimeCache:
        return Icons.memory_rounded;
      case FileCategory.archives:
        return Icons.folder_zip_outlined;
      case FileCategory.documents:
        return Icons.description_outlined;
      case FileCategory.media:
        return file.isVideo ? Icons.videocam_outlined : Icons.image_outlined;
      case FileCategory.miscellaneous:
        return Icons.insert_drive_file_outlined;
    }
  }

  Color _getBadgeBg() {
    switch (file.category) {
      case FileCategory.windowsTemp:
      case FileCategory.devCache:
      case FileCategory.developer:
      case FileCategory.duplicate:
      case FileCategory.archives:
        return AppTheme.matchaTint;
      default:
        return AppTheme.matchaMist;
    }
  }

  Color _getBadgeFg() {
    switch (file.category) {
      case FileCategory.windowsTemp:
      case FileCategory.devCache:
      case FileCategory.developer:
      case FileCategory.duplicate:
      case FileCategory.archives:
        return AppTheme.matchaDark;
      default:
        return AppTheme.matchaPrimary;
    }
  }

  void _showDetailModal(BuildContext context) {
    final appState = _maybeReadState(context);
    showDialog(
      context: context,
      builder: (ctx) {
        if (appState == null) {
          return StatefulBuilder(
            builder: (ctx, setModalState) => _buildDetailDialogContent(
              ctx,
              onToggleSelection: () {
                onToggle();
                setModalState(() {});
              },
              onOpen: () => _openFile(context),
            ),
          );
        }
        return Consumer<AppState>(
          builder: (_, state, __) => _buildDetailDialogContent(
            ctx,
            onToggleSelection: () => state.toggleFileSelection(file),
            onOpen: () => state.openFileInOs(file.path),
          ),
        );
      },
    );
  }

  Widget _buildDetailDialogContent(
    BuildContext ctx, {
    required VoidCallback onToggleSelection,
    required VoidCallback onOpen,
  }) {
    final isMedia = file.isMedia;
    final fallbackBox = Container(
      height: 180,
      decoration: BoxDecoration(
        color: _getBadgeBg(),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.borderLight),
      ),
      child: Center(
        child: Icon(_getCategoryIcon(), size: 48, color: _getBadgeFg()),
      ),
    );

    return Dialog(
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.modalRadius),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isMedia ? 520 : 440,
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
                      color: _getBadgeBg(),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.borderLight),
                    ),
                    child: Icon(
                      _getCategoryIcon(),
                      color: _getBadgeFg(),
                      size: 20,
                    ),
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
                    tooltip: 'Tutup',
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              if (isMedia) ...[
                const SizedBox(height: 16),
                buildMediaFullPreview(file, onOpen, fallbackBox),
              ],
              const SizedBox(height: 16),
              _detailRow('Nama', file.filename),
              _detailRow('Kategori', file.category.label),
              _detailRow('Ukuran', file.humanSize),
              _detailRow('Alasan', file.reason),
              if (file.lastModified != null)
                _detailRow('Diubah', file.lastModified!),
              _detailRow('Lokasi', file.path),
              if (file.hash != null) _detailRow('Hash', file.hash!),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  CrispSecondaryButton(
                    onPressed: onOpen,
                    icon: Icons.open_in_new_rounded,
                    label: 'Buka',
                  ),
                  const SizedBox(width: 10),
                  CrispPrimaryButton(
                    onPressed: onToggleSelection,
                    icon: file.isSelected
                        ? Icons.check_box
                        : Icons.check_box_outline_blank,
                    label: file.isSelected ? 'Terpilih' : 'Pilih',
                    backgroundColor: file.isSelected
                        ? AppTheme.matchaDark
                        : AppTheme.matchaPrimary,
                  ),
                ],
              ),
            ],
          ),
        ),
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
              maxLines: 3,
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
        border: Border.all(color: AppTheme.borderLight),
      ),
      child: Icon(
        _getCategoryIcon(),
        color: _getBadgeFg(),
        size: 22,
      ),
    );

    return HoverLiftCard(
      onTap: () => _showDetailModal(context),
      isSelected: file.isSelected,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      semanticLabel: '${file.filename}, ${file.category.label}, ${file.humanSize}',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: AppSpacing.minTapHeight,
            height: AppSpacing.minTapHeight,
            child: Center(
              child: Checkbox(
                value: file.isSelected,
                activeColor: AppTheme.matchaPrimary,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
                onChanged: (_) => onToggle(),
              ),
            ),
          ),
          const SizedBox(width: 6),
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _getBadgeBg(),
                        borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
                        border: Border.all(color: AppTheme.borderLight),
                      ),
                      child: Text(
                        file.category.label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: _getBadgeFg(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.matchaMist,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.borderLight),
                  ),
                  child: Text(
                    file.reason,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            file.humanSize,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPrimary,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Buka lokasi / file',
            onPressed: () => _openFile(context),
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTapHeight,
              minHeight: AppSpacing.minTapHeight,
            ),
            icon: const Icon(
              Icons.open_in_new_rounded,
              size: 18,
              color: AppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
