import 'package:flutter/material.dart';
import '../models/engine_models.dart';
import '../theme/app_theme.dart';
import 'motion_widgets.dart';

/// Structured outcome returned by [QuarantineDialog] when confirmed.
class QuarantineDialogDecision {
  /// `'quarantine'`, `'delete'`, or `'confirm'`.
  final String mode;
  final String? vaultRoot;

  const QuarantineDialogDecision({
    required this.mode,
    this.vaultRoot,
  });

  bool get isDelete => mode == 'delete';
  bool get isQuarantine => mode == 'quarantine';
}

/// Confirmation dialog supporting cleanup mode switching (Quarantine vs
/// Permanent Delete) with vault selection, as well as focused single-action
/// confirmations for Relocate, Auto-Rapih, Restore, and Purge flows.
class QuarantineDialog extends StatefulWidget {
  final int totalCount;
  final String totalHumanSize;
  final bool isDirectDelete;
  final bool? allowModeSwitch;
  final List<QuarantineVaultOption> vaultOptions;
  final String? initialVaultRoot;
  final bool isLoadingVaults;
  final String? customTitle;
  final String? customInfo;
  final String? customConfirmLabel;
  final IconData? customIcon;
  final VoidCallback? onConfirm;
  final ValueChanged<QuarantineDialogDecision>? onDecision;

  const QuarantineDialog({
    super.key,
    required this.totalCount,
    required this.totalHumanSize,
    this.isDirectDelete = false,
    this.allowModeSwitch,
    this.vaultOptions = const [],
    this.initialVaultRoot,
    this.isLoadingVaults = false,
    this.customTitle,
    this.customInfo,
    this.customConfirmLabel,
    this.customIcon,
    this.onConfirm,
    this.onDecision,
  });

  @override
  State<QuarantineDialog> createState() => _QuarantineDialogState();
}

class _QuarantineDialogState extends State<QuarantineDialog> {
  late bool _selectedDelete;
  String? _selectedVaultRoot;

  bool get _isCleanupMode =>
      widget.allowModeSwitch ?? (widget.customTitle == null);

  @override
  void initState() {
    super.initState();
    _selectedDelete = widget.isDirectDelete;
    _selectedVaultRoot = _resolveInitialVault();
  }

  @override
  void didUpdateWidget(covariant QuarantineDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vaultOptions != widget.vaultOptions ||
        oldWidget.initialVaultRoot != widget.initialVaultRoot) {
      final stillValid = _selectedVaultRoot != null &&
          widget.vaultOptions.any((v) => v.path == _selectedVaultRoot);
      if (!stillValid) {
        _selectedVaultRoot = _resolveInitialVault();
      }
    }
  }

  String? _resolveInitialVault() {
    final options = widget.vaultOptions;
    if (options.isEmpty) return widget.initialVaultRoot;
    if (widget.initialVaultRoot != null &&
        options.any((v) => v.path == widget.initialVaultRoot)) {
      return widget.initialVaultRoot;
    }
    for (final opt in options) {
      if (opt.recommended) return opt.path;
    }
    return options.first.path;
  }

  void _confirm() {
    final mode = _isCleanupMode
        ? (_selectedDelete ? 'delete' : 'quarantine')
        : 'confirm';
    final decision = QuarantineDialogDecision(
      mode: mode,
      vaultRoot: _selectedDelete ? null : _selectedVaultRoot,
    );
    Navigator.of(context).pop(decision);
    widget.onDecision?.call(decision);
    widget.onConfirm?.call();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveDelete = _isCleanupMode ? _selectedDelete : widget.isDirectDelete;
    final badgeBg = effectiveDelete
        ? AppTheme.danger.withValues(alpha: 0.10)
        : AppTheme.matchaTint;
    final badgeIconColor = effectiveDelete ? AppTheme.danger : AppTheme.matchaDark;
    final title = widget.customTitle ??
        (effectiveDelete ? 'Hapus Permanen' : 'Karantina File');
    final infoText = widget.customInfo ??
        (effectiveDelete
            ? 'File dihapus permanen dari disk dan tidak dapat dipulihkan.'
            : 'File dipindahkan ke vault karantina dan dapat dipulihkan kapan saja.');
    final buttonLabel = widget.customConfirmLabel ??
        (_isCleanupMode
            ? (effectiveDelete ? 'Hapus Permanen' : 'Karantina')
            : (effectiveDelete ? 'Hapus' : 'Konfirmasi'));
    final buttonColor = effectiveDelete ? AppTheme.danger : AppTheme.matchaPrimary;
    final iconData = widget.customIcon ??
        (effectiveDelete ? Icons.delete_forever_outlined : Icons.shield_outlined);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;
    final animDuration = AppMotion.resolve(context, AppMotion.standard);

    return Dialog(
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.modalRadius),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: _isCleanupMode ? 480 : 420,
          maxHeight: maxHeight,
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
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: effectiveDelete
                            ? AppTheme.danger.withValues(alpha: 0.25)
                            : AppTheme.borderLight,
                      ),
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
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.matchaMist,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppTheme.borderLight),
                          ),
                          child: Text(
                            '${widget.totalCount} item · ${widget.totalHumanSize}',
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
              if (_isCleanupMode) ...[
                const SizedBox(height: 18),
                const Text(
                  'Pilih Tindakan',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _buildModeOption(
                        selected: !_selectedDelete,
                        icon: Icons.shield_outlined,
                        title: 'Mode Karantina',
                        subtitle: 'Aman, Bisa Dipulihkan',
                        activeBg: AppTheme.matchaTint,
                        activeBorder: AppTheme.matchaPrimary,
                        activeColor: AppTheme.matchaDark,
                        onTap: () => setState(() => _selectedDelete = false),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildModeOption(
                        selected: _selectedDelete,
                        icon: Icons.delete_forever_outlined,
                        title: 'Hapus Permanen',
                        subtitle: 'Langsung Hilang',
                        activeBg: AppTheme.danger.withValues(alpha: 0.08),
                        activeBorder: AppTheme.danger,
                        activeColor: AppTheme.danger,
                        onTap: () => setState(() => _selectedDelete = true),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              AnimatedSize(
                duration: animDuration,
                curve: AppMotion.standardCurve,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: animDuration,
                  switchInCurve: AppMotion.entranceCurve,
                  switchOutCurve: AppMotion.exitCurve,
                  child: _isCleanupMode && !_selectedDelete
                      ? KeyedSubtree(
                          key: const ValueKey('vault_selector'),
                          child: _buildVaultSelector(),
                        )
                      : Container(
                          key: ValueKey('info_${effectiveDelete ? 'del' : 'ok'}'),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: effectiveDelete
                                ? AppTheme.danger.withValues(alpha: 0.06)
                                : AppTheme.matchaMist,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: effectiveDelete
                                  ? AppTheme.danger.withValues(alpha: 0.25)
                                  : AppTheme.borderLight,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                effectiveDelete
                                    ? Icons.warning_amber_rounded
                                    : Icons.info_outline,
                                color: effectiveDelete
                                    ? AppTheme.danger
                                    : AppTheme.matchaPrimary,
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
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  CrispSecondaryButton(
                    onPressed: () => Navigator.of(context).pop(),
                    label: 'Batal',
                    foregroundColor: AppTheme.textSecondary,
                    borderColor: AppTheme.borderMedium,
                  ),
                  const SizedBox(width: 10),
                  CrispPrimaryButton(
                    onPressed: _confirm,
                    label: buttonLabel,
                    icon: iconData,
                    backgroundColor: buttonColor,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModeOption({
    required bool selected,
    required IconData icon,
    required String title,
    required String subtitle,
    required Color activeBg,
    required Color activeBorder,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? activeBg : AppTheme.background,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpacing.minTapHeight),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? activeBorder : AppTheme.borderLight,
                width: selected ? 1.5 : 1,
              ),
            ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: selected ? activeColor : AppTheme.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: selected ? activeColor : AppTheme.textPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          ),
        ),
      ),
    );
  }

  Widget _buildVaultSelector() {
    if (widget.isLoadingVaults) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.matchaMist,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.borderLight),
        ),
        child: const Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppTheme.matchaPrimary,
              ),
            ),
            SizedBox(width: 10),
            Text(
              'Memeriksa lokasi vault tersedia...',
              style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
            ),
          ],
        ),
      );
    }

    if (widget.vaultOptions.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.matchaMist,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.borderLight),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, size: 18, color: AppTheme.matchaPrimary),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'File dipindahkan ke vault karantina dan dapat dipulihkan kapan saja.',
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textPrimary,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Lokasi Vault Karantina',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppTheme.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        ...widget.vaultOptions.map((opt) {
          final isSelected = _selectedVaultRoot == opt.path;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: isSelected
                  ? AppTheme.matchaTint.withValues(alpha: 0.55)
                  : AppTheme.background,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => setState(() => _selectedVaultRoot = opt.path),
                borderRadius: BorderRadius.circular(16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.minTapHeight,
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSelected
                            ? AppTheme.matchaPrimary
                            : AppTheme.borderLight,
                        width: isSelected ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            isSelected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            size: 18,
                            color: isSelected
                                ? AppTheme.matchaPrimary
                                : AppTheme.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      opt.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (opt.recommended) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppTheme.matchaTint,
                                        borderRadius: BorderRadius.circular(999),
                                        border: Border.all(
                                          color: AppTheme.borderLight,
                                        ),
                                      ),
                                      child: const Text(
                                        'Disarankan',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.matchaDark,
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(width: 8),
                                  Text(
                                    '${opt.humanAvailable} bebas',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                opt.path,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: opt.freesSourceSpace
                                      ? AppTheme.matchaTint
                                      : AppTheme.matchaMist,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: AppTheme.borderLight,
                                  ),
                                ),
                                child: Text(
                                  opt.freesSourceSpace
                                      ? 'Menambah ruang disk sumber'
                                      : 'Drive sama (tidak nambah ruang)',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: opt.freesSourceSpace
                                        ? AppTheme.matchaDark
                                        : AppTheme.matchaPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}
