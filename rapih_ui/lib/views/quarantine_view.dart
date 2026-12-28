import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/engine_models.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/motion_widgets.dart';
import '../widgets/quarantine_dialog.dart';

class QuarantineView extends StatefulWidget {
  const QuarantineView({super.key});

  @override
  State<QuarantineView> createState() => _QuarantineViewState();
}

class _QuarantineViewState extends State<QuarantineView> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  String _searchQuery = '';
  String _sortBy = 'newest'; // 'newest' | 'size_desc' | 'name_asc'
  bool _isBusy = false;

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
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  List<QuarantineEntry> _filteredAndSorted(List<QuarantineEntry> entries) {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = entries.where((e) {
      if (q.isEmpty) return true;
      return e.filename.toLowerCase().contains(q) ||
          e.originalPath.toLowerCase().contains(q) ||
          e.reason.toLowerCase().contains(q);
    }).toList();

    switch (_sortBy) {
      case 'size_desc':
        filtered.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
        break;
      case 'name_asc':
        filtered.sort(
          (a, b) => a.filename.toLowerCase().compareTo(b.filename.toLowerCase()),
        );
        break;
      case 'newest':
      default:
        filtered.sort((a, b) {
          final da = DateTime.tryParse(a.quarantinedAt.replaceFirst(' ', 'T'));
          final db = DateTime.tryParse(b.quarantinedAt.replaceFirst(' ', 'T'));
          if (da != null && db != null) return db.compareTo(da);
          return b.quarantinedAt.compareTo(a.quarantinedAt);
        });
        break;
    }
    return filtered;
  }

  void _toggleVisibleSelection(
    AppState state,
    List<QuarantineEntry> visible,
    bool select,
  ) {
    for (final entry in visible) {
      if (entry.isSelected != select) {
        state.toggleQuarantineItem(entry);
      }
    }
  }

  Future<void> _confirmAndRestore(
    BuildContext context,
    AppState state,
    int selectedCount,
    String selectedHumanSize,
  ) async {
    final decision = await showDialog<QuarantineDialogDecision>(
      context: context,
      builder: (_) => QuarantineDialog(
        totalCount: selectedCount,
        totalHumanSize: selectedHumanSize,
        allowModeSwitch: false,
        customTitle: 'Pulihkan dari Karantina',
        customInfo:
            'File terpilih akan dikembalikan ke lokasi asalnya masing-masing.',
        customConfirmLabel: 'Pulihkan',
        customIcon: Icons.restore_page_outlined,
      ),
    );
    if (decision == null || !context.mounted) return;

    setState(() => _isBusy = true);
    try {
      final count = await state.restoreSelectedQuarantine();
      if (!context.mounted) return;
      if (state.lastError == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$count file dipulihkan.'),
            backgroundColor: AppTheme.matchaDark,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(state.lastError!),
            backgroundColor: AppTheme.danger,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _confirmAndPurge(
    BuildContext context,
    AppState state,
    int selectedCount,
    String selectedHumanSize,
  ) async {
    final decision = await showDialog<QuarantineDialogDecision>(
      context: context,
      builder: (_) => QuarantineDialog(
        totalCount: selectedCount,
        totalHumanSize: selectedHumanSize,
        isDirectDelete: true,
        allowModeSwitch: false,
        customTitle: 'Hapus Permanen dari Karantina',
        customInfo:
            'File di dalam vault karantina akan dihapus permanen dan tidak bisa dipulihkan.',
        customConfirmLabel: 'Hapus',
        customIcon: Icons.delete_forever_outlined,
      ),
    );
    if (decision == null || !context.mounted) return;

    setState(() => _isBusy = true);
    try {
      final count = await state.purgeSelectedQuarantine();
      if (!context.mounted) return;
      if (state.lastError == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$count file dihapus permanen.'),
            backgroundColor: AppTheme.matchaDark,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(state.lastError!),
            backgroundColor: AppTheme.danger,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  void _showEntryDetail(
    BuildContext context,
    QuarantineEntry entry,
    AppState state,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.modalRadius),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 480,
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
                        color: AppTheme.matchaTint,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.borderLight),
                      ),
                      child: const Icon(
                        Icons.shield_outlined,
                        size: 20,
                        color: AppTheme.matchaDark,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'Detail Item Karantina',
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
                const SizedBox(height: 16),
                _detailRow('Nama', entry.filename),
                _detailRow('Ukuran', entry.humanSize),
                _detailRow('Alasan', entry.reason),
                _detailRow('Dikirim', entry.quarantinedAt),
                _detailRow('Lokasi Asal', entry.originalPath),
                _detailRow('Lokasi Vault', entry.quarantinePath),
                if (entry.hash != null) _detailRow('Hash', entry.hash!),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    CrispSecondaryButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        if (!entry.isSelected) {
                          state.toggleQuarantineItem(entry);
                        }
                        _confirmAndRestore(
                          context,
                          state,
                          1,
                          entry.humanSize,
                        );
                      },
                      icon: Icons.restore_page_outlined,
                      label: 'Pulihkan',
                    ),
                    CrispPrimaryButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        if (!entry.isSelected) {
                          state.toggleQuarantineItem(entry);
                        }
                        _confirmAndPurge(
                          context,
                          state,
                          1,
                          entry.humanSize,
                        );
                      },
                      icon: Icons.delete_forever_outlined,
                      label: 'Hapus',
                      backgroundColor: AppTheme.danger,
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

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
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
    final index = state.quarantineIndex;
    final entries = index?.entries ?? const <QuarantineEntry>[];
    final visibleEntries = _filteredAndSorted(entries);
    final selectedEntries = entries.where((e) => e.isSelected).toList();
    final selectedCount = selectedEntries.length;
    final selectedBytes = selectedEntries.fold<int>(
      0,
      (sum, e) => sum + e.sizeBytes,
    );
    final selectedHumanSize = formatBytes(selectedBytes);
    final allVisibleSelected =
        visibleEntries.isNotEmpty && visibleEntries.every((e) => e.isSelected);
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
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Karantina',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              children: index == null
                                  ? [_statBadge('Memuat...')]
                                  : [
                                      _statBadge('${entries.length} file'),
                                      _statBadge(index.humanTotalSize),
                                    ],
                            ),
                          ],
                        ),
                      ),
                      CrispSecondaryButton(
                        onPressed: () => state.refreshQuarantine(),
                        icon: Icons.refresh,
                        label: 'Segarkan',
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
                            onChanged: (v) => setState(() => _searchQuery = v),
                            decoration: InputDecoration(
                              hintText: 'Cari file karantina... (Ctrl+F)',
                              hintStyle: const TextStyle(
                                fontSize: 13,
                                color: AppTheme.textMuted,
                              ),
                              prefixIcon: const Icon(
                                Icons.search,
                                size: 19,
                                color: AppTheme.textSecondary,
                              ),
                              suffixIcon: _searchQuery.isNotEmpty
                                  ? IconButton(
                                      tooltip: 'Bersihkan pencarian',
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() => _searchQuery = '');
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
                      const SizedBox(width: 12),
                      Container(
                        height: AppSpacing.minTapHeight,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: AppTheme.matchaMist,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.pillRadius),
                          border: Border.all(color: AppTheme.borderLight),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _sortBy,
                            icon: const Icon(
                              Icons.arrow_drop_down,
                              color: AppTheme.matchaDark,
                            ),
                            style: const TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPrimary,
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'newest',
                                child: Text('Terbaru'),
                              ),
                              DropdownMenuItem(
                                value: 'size_desc',
                                child: Text('Terbesar'),
                              ),
                              DropdownMenuItem(
                                value: 'name_asc',
                                child: Text('Nama A-Z'),
                              ),
                            ],
                            onChanged: (v) {
                              if (v != null) setState(() => _sortBy = v);
                            },
                          ),
                        ),
                      ),
                    ],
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
                        key: ValueKey('q_err_${state.lastError}'),
                        child: _buildErrorBanner(state),
                      )
                    : const SizedBox.shrink(key: ValueKey('q_no_err')),
              ),
            ),
            if (entries.isNotEmpty)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 28, vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${visibleEntries.length} item ditampilkan',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: visibleEntries.isEmpty
                          ? null
                          : () => _toggleVisibleSelection(
                                state,
                                visibleEntries,
                                !allVisibleSelected,
                              ),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(
                          AppSpacing.minTapHeight,
                          AppSpacing.minTapHeight,
                        ),
                      ),
                      child: Text(
                        allVisibleSelected ? 'Batal Pilih' : 'Pilih Semua',
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: _buildBody(context, state, entries, visibleEntries),
            ),
            AnimatedSize(
              duration: animDuration,
              curve: AppMotion.standardCurve,
              alignment: Alignment.bottomCenter,
              child: AnimatedSwitcher(
                duration: animDuration,
                switchInCurve: AppMotion.entranceCurve,
                switchOutCurve: AppMotion.exitCurve,
                child: selectedCount > 0
                    ? Container(
                        key: const ValueKey('q_bottom_bar'),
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
                            runSpacing: 12,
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
                                  '$selectedCount item • $selectedHumanSize',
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
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                children: [
                                  CrispSecondaryButton(
                                    onPressed: _isBusy
                                        ? null
                                        : () => _confirmAndRestore(
                                              context,
                                              state,
                                              selectedCount,
                                              selectedHumanSize,
                                            ),
                                    isBusy: _isBusy,
                                    icon: Icons.restore_page_outlined,
                                    label: 'Pulihkan',
                                  ),
                                  CrispPrimaryButton(
                                    onPressed: _isBusy
                                        ? null
                                        : () => _confirmAndPurge(
                                              context,
                                              state,
                                              selectedCount,
                                              selectedHumanSize,
                                            ),
                                    isBusy: _isBusy,
                                    icon: Icons.delete_forever_outlined,
                                    label: 'Hapus',
                                    backgroundColor: AppTheme.danger,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      )
                    : const SizedBox.shrink(key: ValueKey('q_no_bar')),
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
          TextButton(
            onPressed: () {
              state.clearError();
              state.refreshQuarantine();
            },
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.danger,
              minimumSize: const Size(
                AppSpacing.minTapHeight,
                AppSpacing.minTapHeight,
              ),
            ),
            child: const Text('Coba Lagi'),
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

  Widget _buildBody(
    BuildContext context,
    AppState state,
    List<QuarantineEntry> entries,
    List<QuarantineEntry> visibleEntries,
  ) {
    if (state.quarantineIndex == null) {
      if (state.lastError != null && state.lastError!.trim().isNotEmpty) {
        return Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                'Gagal memuat data karantina',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              CrispSecondaryButton(
                onPressed: () {
                  state.clearError();
                  state.refreshQuarantine();
                },
                icon: Icons.refresh_rounded,
                label: 'Coba Lagi',
              ),
            ],
          ),
        );
      }
      return const SkeletonListPlaceholder(itemCount: 4);
    }

    if (entries.isEmpty) {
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
                Icons.shield_outlined,
                color: AppTheme.matchaDark,
                size: 34,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Karantina Kosong',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'File yang diamankan akan muncul di sini.',
              style: TextStyle(
                fontSize: 13,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    if (visibleEntries.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text(
              'Tidak ada file cocok di karantina',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            CrispSecondaryButton(
              onPressed: () {
                _searchController.clear();
                setState(() => _searchQuery = '');
              },
              label: 'Reset Pencarian',
              icon: Icons.filter_alt_off_outlined,
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 8),
      itemCount: visibleEntries.length,
      itemBuilder: (context, idx) {
        final entry = visibleEntries[idx];
        return StaggeredEntrance(
          index: idx,
          child: _buildQuarantineCard(context, entry, state),
        );
      },
    );
  }

  Widget _statBadge(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: AppTheme.matchaTint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderLight),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: AppTheme.matchaDark,
        ),
      ),
    );
  }

  Widget _buildQuarantineCard(
    BuildContext context,
    QuarantineEntry entry,
    AppState state,
  ) {
    return HoverLiftCard(
      onTap: () => _showEntryDetail(context, entry, state),
      isSelected: entry.isSelected,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      semanticLabel: '${entry.filename}, ${entry.humanSize}',
      child: Row(
        children: [
          SizedBox(
            width: AppSpacing.minTapHeight,
            height: AppSpacing.minTapHeight,
            child: Center(
              child: Checkbox(
                value: entry.isSelected,
                activeColor: AppTheme.matchaPrimary,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
                onChanged: (_) => state.toggleQuarantineItem(entry),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        entry.filename,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      entry.humanSize,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.matchaMist,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.pillRadius),
                        border: Border.all(color: AppTheme.borderLight),
                      ),
                      child: Text(
                        entry.reason,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.matchaPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        entry.originalPath,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.textMuted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
