import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/engine_models.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/file_candidate_card.dart';
import '../widgets/quarantine_dialog.dart';

class RecommendationsView extends StatelessWidget {
  const RecommendationsView({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final files = state.filteredFiles;

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          decoration: const BoxDecoration(
            color: AppTheme.surface,
            border: Border(bottom: BorderSide(color: AppTheme.borderLight)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppTheme.background,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: TextField(
                        onChanged: state.setSearchQuery,
                        decoration: const InputDecoration(
                          hintText: 'Cari file...',
                          prefixIcon: Icon(Icons.search, size: 20, color: AppTheme.textSecondary),
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceOatmeal,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: state.sortBy,
                        icon: const Icon(Icons.arrow_drop_down, color: AppTheme.charcoal),
                        items: const [
                          DropdownMenuItem(value: 'size_desc', child: Text('Terbesar')),
                          DropdownMenuItem(value: 'name_asc', child: Text('Nama A-Z')),
                          DropdownMenuItem(value: 'category', child: Text('Kategori')),
                        ],
                        onChanged: (v) {
                          if (v != null) state.setSortBy(v);
                        },
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildFilterChip(
                      label: 'Semua',
                      isSelected: state.selectedCategoryFilter == null,
                      onTap: () => state.setCategoryFilter(null),
                    ),
                    _buildFilterChip(
                      label: 'Cache App',
                      isSelected: state.selectedCategoryFilter == FileCategory.appCache,
                      onTap: () => state.setCategoryFilter(FileCategory.appCache),
                    ),
                    _buildFilterChip(
                      label: 'Cache Dev',
                      isSelected: state.selectedCategoryFilter == FileCategory.devCache,
                      onTap: () => state.setCategoryFilter(FileCategory.devCache),
                    ),
                    _buildFilterChip(
                      label: 'Runtime AI',
                      isSelected: state.selectedCategoryFilter == FileCategory.runtimeCache,
                      onTap: () => state.setCategoryFilter(FileCategory.runtimeCache),
                    ),
                    _buildFilterChip(
                      label: 'Arsip',
                      isSelected: state.selectedCategoryFilter == FileCategory.archives,
                      onTap: () => state.setCategoryFilter(FileCategory.archives),
                    ),
                    _buildFilterChip(
                      label: 'Media',
                      isSelected: state.selectedCategoryFilter == FileCategory.media,
                      onTap: () => state.setCategoryFilter(FileCategory.media),
                    ),
                    _buildFilterChip(
                      label: 'Temp',
                      isSelected: state.selectedCategoryFilter == FileCategory.windowsTemp,
                      onTap: () => state.setCategoryFilter(FileCategory.windowsTemp),
                    ),
                    _buildFilterChip(
                      label: 'Duplikat',
                      isSelected: state.selectedCategoryFilter == FileCategory.duplicate,
                      onTap: () => state.setCategoryFilter(FileCategory.duplicate),
                    ),
                    _buildFilterChip(
                      label: 'File Besar',
                      isSelected: state.selectedCategoryFilter == FileCategory.largeForgotten,
                      onTap: () => state.setCategoryFilter(FileCategory.largeForgotten),
                    ),
                    _buildFilterChip(
                      label: 'Installer',
                      isSelected: state.selectedCategoryFilter == FileCategory.oldInstaller,
                      onTap: () => state.setCategoryFilter(FileCategory.oldInstaller),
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
                  '${files.length} file',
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
                onPressed: () => state.toggleAllFileSelection(true),
                child: const Text('Pilih Semua'),
              ),
              const SizedBox(width: 4),
              TextButton(
                onPressed: () => state.toggleAllFileSelection(false),
                child: const Text('Batal Pilih'),
              ),
            ],
          ),
        ),

        Expanded(
          child: files.isEmpty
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
                        'Sudah Bersih',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Tidak ada file pada kategori ini.',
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
                  itemCount: files.length,
                  itemBuilder: (context, index) {
                    final file = files[index];
                    return FileCandidateCard(
                      file: file,
                      onToggle: () => state.toggleFileSelection(file),
                    );
                  },
                ),
        ),

        if (state.selectedFilesCount > 0)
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
                        '${state.selectedFilesCount} dipilih',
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
                          state.selectedFilesHumanBytes,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.matchaDark,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          showDialog(
                            context: context,
                            builder: (ctx) => QuarantineDialog(
                              totalCount: state.selectedFilesCount,
                              totalHumanSize: state.selectedFilesHumanBytes,
                              isDirectDelete: true,
                              onConfirm: () async {
                                final res = await state.deleteSelectedFilesDirectly();
                                if (context.mounted) {
                                  final skippedNote = res.skippedCount > 0
                                      ? ' (${res.skippedCount} dilewati)'
                                      : '';
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        '${res.deletedCount} file dihapus (${res.humanFreed})$skippedNote.',
                                      ),
                                      backgroundColor: Colors.red.shade700,
                                    ),
                                  );
                                }
                              },
                            ),
                          );
                        },
                        icon: Icon(Icons.delete_forever_outlined, size: 18, color: Colors.red.shade700),
                        label: Text(
                          'Hapus',
                          style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.w600),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: Colors.red.shade200),
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(22),
                          ),
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: () {
                          showDialog(
                            context: context,
                            builder: (ctx) => QuarantineDialog(
                              totalCount: state.selectedFilesCount,
                              totalHumanSize: state.selectedFilesHumanBytes,
                              isDirectDelete: false,
                              onConfirm: () async {
                                final count = await state.quarantineSelectedFiles();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('$count file masuk karantina.'),
                                      backgroundColor: AppTheme.charcoal,
                                    ),
                                  );
                                }
                              },
                            ),
                          );
                        },
                        icon: const Icon(Icons.shield_outlined, size: 18),
                        label: const Text('Karantina'),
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
                ],
              ),
            ),
          ),
      ],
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
