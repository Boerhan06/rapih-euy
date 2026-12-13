import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/engine_models.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/quarantine_dialog.dart';

class RelocateView extends StatefulWidget {
  const RelocateView({super.key});

  @override
  State<RelocateView> createState() => _RelocateViewState();
}

class _RelocateViewState extends State<RelocateView> {
  final TextEditingController _destController = TextEditingController();

  @override
  void dispose() {
    _destController.dispose();
    super.dispose();
  }

  void _showDestModal(BuildContext context, AppState state) {
    _destController.text = state.relocateDestRoot;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        child: Container(
          width: 420,
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Folder Tujuan',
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
                ),
                child: TextField(
                  controller: _destController,
                  autofocus: true,
                  style: const TextStyle(fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: r'Contoh: D:\RapihMoved',
                    hintStyle: TextStyle(fontSize: 13, color: AppTheme.textMuted),
                    prefixIcon: Icon(Icons.drive_folder_upload, size: 18, color: AppTheme.textSecondary),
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
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Batal'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: () {
                      final val = _destController.text.trim();
                      if (val.isNotEmpty) {
                        Navigator.pop(ctx);
                        state.scanRelocate(val);
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.charcoal,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    ),
                    child: const Text('Simpan'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showHistoryModal(BuildContext context, AppState state) {
    showDialog(
      context: context,
      builder: (ctx) => Consumer<AppState>(
        builder: (_, liveState, __) {
          final records = liveState.relocatedHistory;
          return Dialog(
            backgroundColor: AppTheme.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
            child: Container(
              width: 480,
              constraints: const BoxConstraints(maxHeight: 500),
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Riwayat Pindah',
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
                  if (records.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Text(
                          'Belum ada file dipindahkan.',
                          style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: records.length,
                        itemBuilder: (_, idx) {
                          final r = records[idx];
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppTheme.background,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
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
                                        r.targetPath,
                                        style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                TextButton(
                                  onPressed: () async {
                                    final count = await liveState.restoreRelocatedItems([r.id]);
                                    if (ctx.mounted) {
                                      ScaffoldMessenger.of(ctx).showSnackBar(
                                        SnackBar(
                                          content: Text(count > 0
                                              ? '${r.name} dikembalikan.'
                                              : 'Gagal mengembalikan file.'),
                                          backgroundColor: AppTheme.charcoal,
                                        ),
                                      );
                                    }
                                  },
                                  child: const Text('Pulihkan'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showItemDetail(BuildContext context, RelocateCandidate item) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        child: Container(
          width: 440,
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
              _detailRow('Status', item.isRunning ? 'Aplikasi aktif' : 'Siap pindah'),
              _detailRow('Asal', item.sourcePath),
              _detailRow('Tujuan', item.targetPath),
            ],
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

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final scan = state.relocateResult;
    final items = state.filteredRelocateItems;

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          decoration: const BoxDecoration(
            color: AppTheme.surface,
            border: Border(bottom: BorderSide(color: AppTheme.borderLight)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Pindah ke D:',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Pindahkan file & aplikasi ke D: dengan path otomatis.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Riwayat Pindah',
                    onPressed: () => _showHistoryModal(context, state),
                    icon: const Icon(Icons.history_rounded, color: AppTheme.charcoal),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton.icon(
                    onPressed: state.isScanningRelocate
                        ? null
                        : () => state.scanRelocate(),
                    icon: state.isScanningRelocate
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(state.isScanningRelocate ? 'Memindai...' : 'Pindai'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.charcoal,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppTheme.background,
                        borderRadius: BorderRadius.circular(21),
                      ),
                      child: TextField(
                        onChanged: state.setRelocateSearchQuery,
                        decoration: const InputDecoration(
                          hintText: 'Cari file atau aplikasi...',
                          prefixIcon: Icon(Icons.search, size: 19, color: AppTheme.textSecondary),
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(vertical: 11),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  InkWell(
                    onTap: () => _showDestModal(context, state),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      height: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceOatmeal,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.folder_outlined, size: 16, color: AppTheme.charcoal),
                          const SizedBox(width: 6),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 110),
                            child: Text(
                              state.relocateDestRoot,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  InkWell(
                    onTap: () => state.setAutoLinkPath(!state.autoLinkPath),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      height: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: state.autoLinkPath ? AppTheme.matchaPastel : AppTheme.surfaceOatmeal,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            state.autoLinkPath ? Icons.link_rounded : Icons.link_off_rounded,
                            size: 16,
                            color: state.autoLinkPath ? AppTheme.matchaDark : AppTheme.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Auto-Path',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: state.autoLinkPath ? AppTheme.matchaDark : AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),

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
                      isSelected: state.relocateFilter == RelocateCategory.app,
                      onTap: () => state.setRelocateFilter(RelocateCategory.app),
                    ),
                    _buildFilterChip(
                      label: 'Cache & Dev',
                      isSelected: state.relocateFilter == RelocateCategory.devCache,
                      onTap: () => state.setRelocateFilter(RelocateCategory.devCache),
                    ),
                    _buildFilterChip(
                      label: 'File Besar',
                      isSelected: state.relocateFilter == RelocateCategory.largeFile,
                      onTap: () => state.setRelocateFilter(RelocateCategory.largeFile),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${items.length} item · Bebas D: ${scan?.humanTargetFree ?? '--'}',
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
                onPressed: () => state.toggleAllRelocateSelection(true),
                child: const Text('Pilih Semua'),
              ),
              const SizedBox(width: 4),
              TextButton(
                onPressed: () => state.toggleAllRelocateSelection(false),
                child: const Text('Batal Pilih'),
              ),
            ],
          ),
        ),

        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: const BoxDecoration(
                          color: AppTheme.matchaPastel,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.check_circle_outline,
                          color: AppTheme.matchaDark,
                          size: 38,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Disk C: Teratur',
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
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 8),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return _buildRelocateCard(context, item, state);
                  },
                ),
        ),

        if (state.selectedRelocateCount > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${state.selectedRelocateCount} dipilih',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppTheme.matchaPastel,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          state.selectedRelocateHumanBytes,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.matchaDark,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  ElevatedButton.icon(
                    onPressed: state.isMovingRelocate
                        ? null
                        : () {
                            showDialog(
                              context: context,
                              builder: (ctx) => QuarantineDialog(
                                totalCount: state.selectedRelocateCount,
                                totalHumanSize: state.selectedRelocateHumanBytes,
                                customTitle: 'Pindah ke D:',
                                customInfo: state.autoLinkPath
                                    ? 'Item dipindah ke D: dengan junction dan sinkronisasi PATH otomatis.'
                                    : 'Item dipindah ke folder tujuan di disk D:.',
                                customConfirmLabel: 'Pindah',
                                customIcon: Icons.drive_file_move_outlined,
                                onConfirm: () async {
                                  final res = await state.executeSelectedRelocate();
                                  if (context.mounted) {
                                    final skip = res.skippedCount > 0
                                        ? ' (${res.skippedCount} dilewati)'
                                        : '';
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          '${res.movedCount} dipindah (${res.humanFreed} lega di C:)$skip.',
                                        ),
                                        backgroundColor: AppTheme.matchaDark,
                                      ),
                                    );
                                  }
                                },
                              ),
                            );
                          },
                    icon: state.isMovingRelocate
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.drive_file_move_outlined, size: 18),
                    label: Text(state.isMovingRelocate ? 'Memindah...' : 'Pindah'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.charcoal,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildRelocateCard(
    BuildContext context,
    RelocateCandidate item,
    AppState state,
  ) {
    final badgeBg = item.category == RelocateCategory.app
        ? AppTheme.butterPastel
        : item.category == RelocateCategory.devCache
            ? AppTheme.matchaPastel
            : AppTheme.surfaceOatmeal;

    final iconData = item.category == RelocateCategory.app
        ? Icons.apps_rounded
        : item.category == RelocateCategory.devCache
            ? Icons.terminal_rounded
            : Icons.insert_drive_file_outlined;

    return InkWell(
      onTap: () => _showItemDetail(context, item),
      borderRadius: BorderRadius.circular(22),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: item.isSelected
                ? AppTheme.charcoal.withValues(alpha: 0.25)
                : AppTheme.borderLight,
            width: item.isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Checkbox(
              value: item.isSelected,
              activeColor: AppTheme.charcoal,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
              onChanged: item.isRunning ? null : (_) => state.toggleRelocateSelection(item),
            ),
            const SizedBox(width: 8),
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(iconData, color: AppTheme.charcoal, size: 22),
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
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: item.isRunning ? AppTheme.peachPastel : badgeBg,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          item.isRunning ? 'Aktif' : item.automationLabel,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: item.isRunning ? Colors.red.shade800 : AppTheme.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${item.sourcePath} → ${item.targetPath}',
                    style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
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

  Widget _buildFilterChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppTheme.charcoal : AppTheme.surfaceOatmeal,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isSelected ? Colors.white : AppTheme.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
