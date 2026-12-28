import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Data item representing one proportional segment inside [SegmentedCategoryBar].
class CategoryBarSegment {
  final String label;
  final int bytes;
  final Color color;
  final String? humanSize;

  const CategoryBarSegment({
    required this.label,
    required this.bytes,
    required this.color,
    this.humanSize,
  });
}

/// Crisp dual-arc storage ring gauge that animates smoothly on value changes,
/// counts up the center percentage, optionally pulses an ambient Matcha halo
/// while scanning, and snaps immediately when reduced motion is enabled.
class RadialStorageGauge extends StatefulWidget {
  final double percentage;
  final double? secondaryPercentage;
  final String? centerValue;
  final String subtitle;
  final double size;
  final double strokeWidth;
  final Color? activeColor;
  final Color trackColor;
  final Color? secondaryColor;
  final bool isPulsing;

  const RadialStorageGauge({
    super.key,
    required this.percentage,
    this.secondaryPercentage,
    this.centerValue,
    this.subtitle = 'Terpakai',
    this.size = 116.0,
    this.strokeWidth = 10.0,
    this.activeColor,
    this.trackColor = AppTheme.matchaTint,
    this.secondaryColor,
    this.isPulsing = false,
  });

  @override
  State<RadialStorageGauge> createState() => _RadialStorageGaugeState();
}

class _RadialStorageGaugeState extends State<RadialStorageGauge>
    with TickerProviderStateMixin {
  late AnimationController _controller;
  late AnimationController _pulseController;
  CurvedAnimation? _curvedAnim;
  CurvedAnimation? _pulseCurvedAnim;
  late Animation<double> _primaryAnim;
  late Animation<double> _secondaryAnim;

  double _currentPrimary = 0.0;
  double _currentSecondary = 0.0;
  bool _initialized = false;

  double get _targetPrimary => (widget.percentage.clamp(0.0, 100.0)) / 100.0;
  double get _targetSecondary =>
      ((widget.secondaryPercentage ?? 0.0).clamp(0.0, 100.0)) / 100.0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.gauge,
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _pulseCurvedAnim = CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeInOut,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _animateToTargets(fromZero: true);
    }
    _syncPulseState();
  }

  @override
  void didUpdateWidget(covariant RadialStorageGauge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.percentage != widget.percentage ||
        oldWidget.secondaryPercentage != widget.secondaryPercentage) {
      _animateToTargets(fromZero: false);
    }
    if (oldWidget.isPulsing != widget.isPulsing) {
      _syncPulseState();
    }
  }

  void _syncPulseState() {
    final shouldPulse =
        widget.isPulsing && !AppMotion.isReducedMotion(context);
    if (shouldPulse) {
      if (!_pulseController.isAnimating) {
        _pulseController.repeat(reverse: true);
      }
    } else {
      if (_pulseController.isAnimating || _pulseController.value != 0.0) {
        _pulseController.stop();
        _pulseController.value = 0.0;
      }
    }
  }

  void _animateToTargets({required bool fromZero}) {
    final duration = AppMotion.resolve(context, AppMotion.gauge);
    final beginPrimary = fromZero ? 0.0 : _currentPrimary;
    final beginSecondary = fromZero ? 0.0 : _currentSecondary;

    _curvedAnim?.dispose();
    final curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotion.entranceCurve,
    );
    _curvedAnim = curved;
    _primaryAnim = Tween<double>(
      begin: beginPrimary,
      end: _targetPrimary,
    ).animate(curved);
    _secondaryAnim = Tween<double>(
      begin: beginSecondary,
      end: _targetSecondary,
    ).animate(curved);

    _controller.duration = duration;
    if (duration == Duration.zero) {
      _currentPrimary = _targetPrimary;
      _currentSecondary = _targetSecondary;
      _controller.value = 1.0;
    } else {
      _controller
        ..reset()
        ..forward();
    }
  }

  Color _resolveHealthColor() {
    if (widget.activeColor != null) return widget.activeColor!;
    if (widget.percentage >= 90.0) return AppTheme.matchaDark;
    return AppTheme.matchaPrimary;
  }

  @override
  void dispose() {
    _curvedAnim?.dispose();
    _pulseCurvedAnim?.dispose();
    _controller.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeColor = _resolveHealthColor();
    final secondaryColor = widget.secondaryColor ?? AppTheme.matchaSoft;
    final reduced = AppMotion.isReducedMotion(context);
    final showPulse = widget.isPulsing && !reduced;

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: Listenable.merge([_controller, _pulseController]),
        builder: (context, _) {
          _currentPrimary = _primaryAnim.value;
          _currentSecondary = _secondaryAnim.value;
          final pulseValue =
              showPulse ? (_pulseCurvedAnim?.value ?? 0.0) : 0.0;
          final displayLabel =
              widget.centerValue ?? '${(_currentPrimary * 100).round()}%';

          return CustomPaint(
            painter: _RadialStorageGaugePainter(
              fraction: _currentPrimary,
              secondaryFraction: _currentSecondary,
              strokeWidth: widget.strokeWidth,
              activeColor: activeColor,
              trackColor: widget.trackColor,
              secondaryColor: secondaryColor,
              pulseValue: pulseValue,
              showPulse: showPulse,
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    displayLabel,
                    style: TextStyle(
                      fontSize: widget.size * 0.20,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.textPrimary,
                      letterSpacing: -0.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (widget.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RadialStorageGaugePainter extends CustomPainter {
  final double fraction;
  final double secondaryFraction;
  final double strokeWidth;
  final Color activeColor;
  final Color trackColor;
  final Color secondaryColor;
  final double pulseValue;
  final bool showPulse;

  _RadialStorageGaugePainter({
    required this.fraction,
    required this.secondaryFraction,
    required this.strokeWidth,
    required this.activeColor,
    required this.trackColor,
    required this.secondaryColor,
    required this.pulseValue,
    required this.showPulse,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = (math.min(size.width, size.height) - strokeWidth) / 2;
    if (outerRadius <= 0) return;

    const double startAngle = -math.pi / 2;
    final outerRect = Rect.fromCircle(center: center, radius: outerRadius);

    // Ambient gentle Matcha halo pulse ring behind the gauge while scanning.
    if (showPulse) {
      final haloRadius = outerRadius + 2.0 + (pulseValue * 5.0);
      final haloAlpha = 0.14 + (1.0 - pulseValue) * 0.20;
      final haloPaint = Paint()
        ..color = AppTheme.matchaSoft.withValues(alpha: haloAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0 + (pulseValue * 2.5);
      canvas.drawCircle(center, haloRadius, haloPaint);

      final softGlowPaint = Paint()
        ..color = AppTheme.matchaPrimary.withValues(alpha: 0.05 + pulseValue * 0.06)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(center, outerRadius - strokeWidth * 0.5, softGlowPaint);
    }

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, outerRadius, trackPaint);

    // Subtle secondary indicator ring inside the main gauge track.
    final innerRadius = outerRadius - strokeWidth * 0.92;
    if (innerRadius > 4 && secondaryFraction > 0.001) {
      final innerRect = Rect.fromCircle(center: center, radius: innerRadius);
      final innerTrackPaint = Paint()
        ..color = trackColor.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.5, strokeWidth * 0.34);
      canvas.drawCircle(center, innerRadius, innerTrackPaint);

      final secondaryPaint = Paint()
        ..color = secondaryColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.5, strokeWidth * 0.34)
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        innerRect,
        startAngle,
        2 * math.pi * secondaryFraction.clamp(0.0, 1.0),
        false,
        secondaryPaint,
      );
    }

    if (fraction > 0.001) {
      final activePaint = Paint()
        ..color = activeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        outerRect,
        startAngle,
        2 * math.pi * fraction.clamp(0.0, 1.0),
        false,
        activePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RadialStorageGaugePainter oldDelegate) {
    return oldDelegate.fraction != fraction ||
        oldDelegate.secondaryFraction != secondaryFraction ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.pulseValue != pulseValue ||
        oldDelegate.showPulse != showPulse;
  }
}

/// Smoothly animated single-fill Matcha progress bar for drive cards and
/// category breakdowns. Snaps immediately when reduced motion is enabled.
class AnimatedMatchaBar extends StatelessWidget {
  final double fraction;
  final double height;
  final Color? fillColor;
  final Color trackColor;
  final double borderRadius;
  final bool emphasizeHighUsage;

  const AnimatedMatchaBar({
    super.key,
    required this.fraction,
    this.height = 8.0,
    this.fillColor,
    this.trackColor = AppTheme.matchaTint,
    this.borderRadius = AppSpacing.pillRadius,
    this.emphasizeHighUsage = true,
  });

  @override
  Widget build(BuildContext context) {
    final clamped = fraction.clamp(0.0, 1.0);
    final reduced = AppMotion.isReducedMotion(context);
    final duration = AppMotion.resolve(context, AppMotion.emphasized);
    final resolvedFill = fillColor ??
        (emphasizeHighUsage && clamped >= 0.90
            ? AppTheme.matchaDark
            : AppTheme.matchaPrimary);

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        height: height,
        width: double.infinity,
        color: trackColor,
        alignment: Alignment.centerLeft,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(
            begin: reduced ? clamped : 0.0,
            end: clamped,
          ),
          duration: duration,
          curve: AppMotion.entranceCurve,
          builder: (context, value, _) {
            if (value <= 0.001) return const SizedBox.shrink();
            return FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: value.clamp(0.0, 1.0),
              child: Container(
                height: height,
                decoration: BoxDecoration(
                  color: resolvedFill,
                  borderRadius: BorderRadius.circular(borderRadius),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Animated proportional horizontal breakdown bar for storage categories.
class SegmentedCategoryBar extends StatelessWidget {
  final List<CategoryBarSegment> segments;
  final double height;
  final double gap;
  final Color emptyColor;
  final bool showLegend;

  const SegmentedCategoryBar({
    super.key,
    required this.segments,
    this.height = 10.0,
    this.gap = 2.0,
    this.emptyColor = AppTheme.surfaceOatmeal,
    this.showLegend = false,
  });

  @override
  Widget build(BuildContext context) {
    final activeSegments = segments.where((s) => s.bytes > 0).toList();
    final totalBytes = activeSegments.fold<int>(0, (sum, s) => sum + s.bytes);
    final duration = AppMotion.resolve(context, AppMotion.emphasized);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: totalBytes <= 0
                ? ColoredBox(color: emptyColor)
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final totalGap = activeSegments.length > 1
                          ? gap * (activeSegments.length - 1)
                          : 0.0;
                      final available =
                          math.max(0.0, constraints.maxWidth - totalGap);
                      final widths = _computeSegmentWidths(
                        activeSegments,
                        totalBytes,
                        available,
                      );

                      return Row(
                        children: [
                          for (var i = 0; i < activeSegments.length; i++) ...[
                            if (i > 0 && gap > 0) SizedBox(width: gap),
                            Tooltip(
                              message: activeSegments[i].humanSize != null
                                  ? '${activeSegments[i].label}: ${activeSegments[i].humanSize}'
                                  : activeSegments[i].label,
                              child: AnimatedContainer(
                                duration: duration,
                                curve: AppMotion.standardCurve,
                                width: widths[i],
                                height: height,
                                decoration: BoxDecoration(
                                  color: activeSegments[i].color,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
          ),
        ),
        if (showLegend && activeSegments.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            children: activeSegments.map((seg) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: seg.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    seg.humanSize != null
                        ? '${seg.label} (${seg.humanSize})'
                        : seg.label,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ],
      ],
    );
  }

  List<double> _computeSegmentWidths(
    List<CategoryBarSegment> activeSegments,
    int totalBytes,
    double availableWidth,
  ) {
    if (availableWidth <= 0 || activeSegments.isEmpty) {
      return List.filled(activeSegments.length, 0.0);
    }
    final minSegmentWidth =
        availableWidth >= activeSegments.length * 4.0 ? 4.0 : 0.0;
    final raw = activeSegments
        .map((s) => math.max(minSegmentWidth, (s.bytes / totalBytes) * availableWidth))
        .toList();
    final sum = raw.fold<double>(0.0, (a, b) => a + b);
    if (sum <= 0) return List.filled(activeSegments.length, 0.0);
    final scale = availableWidth / sum;
    return raw.map((w) => w * scale).toList();
  }
}

/// Lightweight 14px upward float + opacity fade entrance with capped 180ms stagger.
/// Collapses immediately to static child if reduced motion is enabled.
class StaggeredEntrance extends StatefulWidget {
  final int index;
  final Widget child;
  final int maxAnimatedIndex;
  final double offsetY;

  const StaggeredEntrance({
    super.key,
    required this.index,
    required this.child,
    this.maxAnimatedIndex = 6,
    this.offsetY = 14.0,
  });

  @override
  State<StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<StaggeredEntrance>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  CurvedAnimation? _curvedAnim;
  Animation<double>? _opacity;
  Animation<double>? _slide;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;

    if (AppMotion.isReducedMotion(context) ||
        widget.index < 0 ||
        widget.index > widget.maxAnimatedIndex) {
      return;
    }

    final delayMs = (widget.index * 30).clamp(0, 180);
    final totalMs = AppMotion.emphasized.inMilliseconds + delayMs;
    final startFraction = totalMs > 0 ? delayMs / totalMs : 0.0;

    final controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: totalMs),
    );
    _curvedAnim?.dispose();
    final curved = CurvedAnimation(
      parent: controller,
      curve: Interval(startFraction, 1.0, curve: AppMotion.entranceCurve),
    );
    _curvedAnim = curved;
    _opacity = curved;
    _slide = Tween<double>(begin: widget.offsetY, end: 0.0).animate(curved);
    _controller = controller;
    controller.forward();
  }

  @override
  void dispose() {
    _curvedAnim?.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null || AppMotion.isReducedMotion(context)) {
      return widget.child;
    }

    return AnimatedBuilder(
      animation: controller,
      child: widget.child,
      builder: (context, child) {
        return Opacity(
          opacity: (_opacity?.value ?? 1.0).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, _slide?.value ?? 0.0),
            child: child,
          ),
        );
      },
    );
  }
}

/// Interactive surface card with clearly visible soft elevation, smooth -2px
/// hover lift, Matcha border highlight, and visible keyboard focus ring.
class HoverLiftCard extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? color;
  final Color? borderColor;
  final double borderWidth;
  final double borderRadius;
  final bool isSelected;
  final String? semanticLabel;

  const HoverLiftCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding,
    this.margin,
    this.color,
    this.borderColor,
    this.borderWidth = 1.0,
    this.borderRadius = AppSpacing.cardRadius,
    this.isSelected = false,
    this.semanticLabel,
  });

  @override
  State<HoverLiftCard> createState() => _HoverLiftCardState();
}

class _HoverLiftCardState extends State<HoverLiftCard> {
  bool _isHovered = false;
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    final isInteractive = widget.onTap != null;
    final reduced = AppMotion.isReducedMotion(context);
    final duration = AppMotion.resolve(context, AppMotion.quick);
    final shouldLift = isInteractive && _isHovered && !reduced;

    final resolvedBorderColor = _isFocused
        ? AppTheme.focusRing
        : widget.borderColor ??
            (widget.isSelected
                ? AppTheme.matchaPrimary.withValues(alpha: 0.55)
                : _isHovered && isInteractive
                    ? AppTheme.matchaSoft
                    : AppTheme.borderLight);

    final resolvedBorderWidth = _isFocused
        ? 2.0
        : widget.isSelected
            ? math.max(widget.borderWidth, 1.5)
            : widget.borderWidth;

    final cardContent = Padding(
      padding: widget.padding ?? const EdgeInsets.all(18),
      child: widget.child,
    );

    final card = MouseRegion(
      cursor: isInteractive ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: duration,
        curve: AppMotion.standardCurve,
        margin: widget.margin,
        transform: Matrix4.translationValues(0.0, shouldLift ? -2.0 : 0.0, 0.0),
        decoration: BoxDecoration(
          color: widget.color ?? AppTheme.surface,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          border: Border.all(
            color: resolvedBorderColor,
            width: resolvedBorderWidth,
          ),
          boxShadow: _isHovered && isInteractive
              ? AppTheme.liftShadow
              : AppTheme.cardShadow,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          clipBehavior: Clip.antiAlias,
          child: isInteractive
              ? InkWell(
                  onTap: widget.onTap,
                  onFocusChange: (focused) =>
                      setState(() => _isFocused = focused),
                  borderRadius: BorderRadius.circular(widget.borderRadius),
                  child: cardContent,
                )
              : cardContent,
        ),
      ),
    );

    if (widget.semanticLabel != null) {
      return Semantics(
        button: isInteractive,
        selected: widget.isSelected,
        label: widget.semanticLabel,
        child: card,
      );
    }
    return card;
  }
}

/// Matcha Mist shimmer card matching FileCandidateCard layout for Doherty
/// Threshold (<400ms feedback) during active scans.
class ShimmerSkeletonCard extends StatefulWidget {
  const ShimmerSkeletonCard({super.key});

  @override
  State<ShimmerSkeletonCard> createState() => _ShimmerSkeletonCardState();
}

class _ShimmerSkeletonCardState extends State<ShimmerSkeletonCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.isReducedMotion(context)) {
      _controller.stop();
      _controller.value = 0.0;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (AppMotion.isReducedMotion(context)) {
      return _buildSkeletonCard(AppTheme.matchaMist);
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final pulseColor = Color.lerp(
          AppTheme.matchaMist,
          AppTheme.matchaTint,
          Curves.easeInOut.transform(_controller.value),
        )!;
        return _buildSkeletonCard(pulseColor);
      },
    );
  }

  Widget _buildSkeletonCard(Color pulseColor) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.softShadow,
      ),
      child: Row(
        children: [
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: pulseColor,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          const SizedBox(width: 14),
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: pulseColor,
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FractionallySizedBox(
                  widthFactor: 0.58,
                  child: Container(
                    height: 14,
                    decoration: BoxDecoration(
                      color: pulseColor,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                FractionallySizedBox(
                  widthFactor: 0.82,
                  child: Container(
                    height: 11,
                    decoration: BoxDecoration(
                      color: pulseColor,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Container(
            width: 64,
            height: 16,
            decoration: BoxDecoration(
              color: pulseColor,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ],
      ),
    );
  }
}

/// Multi-card skeleton placeholder shown immediately while a scan initializes.
class SkeletonListPlaceholder extends StatelessWidget {
  final int itemCount;
  final EdgeInsetsGeometry padding;
  final bool shrinkWrap;

  const SkeletonListPlaceholder({
    super.key,
    this.itemCount = 5,
    this.padding = const EdgeInsets.symmetric(horizontal: 28, vertical: 8),
    this.shrinkWrap = false,
  });

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: padding,
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      itemCount: itemCount,
      itemBuilder: (_, __) => const ShimmerSkeletonCard(),
    );
  }
}

/// Primary button enforcing Fitts's Law >=44px height, 120ms tactile press scale,
/// and inline busy spinner swap.
class CrispPrimaryButton extends StatefulWidget {
  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final bool isBusy;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final EdgeInsetsGeometry? padding;

  const CrispPrimaryButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.isBusy = false,
    this.backgroundColor,
    this.foregroundColor,
    this.padding,
  });

  @override
  State<CrispPrimaryButton> createState() => _CrispPrimaryButtonState();
}

class _CrispPrimaryButtonState extends State<CrispPrimaryButton> {
  bool _isPressed = false;
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = !widget.isBusy && widget.onPressed != null;
    final reduced = AppMotion.isReducedMotion(context);
    final motionDuration = AppMotion.resolve(context, AppMotion.quick);
    final fg = widget.foregroundColor ?? Colors.white;
    final bg = widget.backgroundColor ?? AppTheme.matchaPrimary;
    final shouldLift = enabled && _isHovered && !_isPressed && !reduced;

    final Widget? leadingWidget = widget.isBusy
        ? SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: fg,
            ),
          )
        : (widget.icon != null ? Icon(widget.icon, size: 18) : null);

    final button = ElevatedButton(
      onPressed: enabled ? widget.onPressed : null,
      style: ElevatedButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        elevation: 0,
        shadowColor: Colors.transparent,
        minimumSize:
            const Size(AppSpacing.minTapHeight, AppSpacing.minTapHeight),
        padding: widget.padding ??
            const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leadingWidget != null) ...[
            leadingWidget,
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: Listener(
        onPointerDown: enabled ? (_) => setState(() => _isPressed = true) : null,
        onPointerUp: (_) {
          if (_isPressed) setState(() => _isPressed = false);
        },
        onPointerCancel: (_) {
          if (_isPressed) setState(() => _isPressed = false);
        },
        child: AnimatedScale(
          scale: (_isPressed && enabled) ? 0.975 : 1.0,
          duration: motionDuration,
          curve: AppMotion.standardCurve,
          child: AnimatedContainer(
            duration: motionDuration,
            curve: AppMotion.standardCurve,
            transform:
                Matrix4.translationValues(0.0, shouldLift ? -1.0 : 0.0, 0.0),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
              boxShadow: enabled ? AppTheme.ctaShadow : const [],
            ),
            child: button,
          ),
        ),
      ),
    );
  }
}

/// Secondary outlined button enforcing Fitts's Law >=44px height, soft white
/// surface shadow, Matcha Mist hover tint, tactile 0.98 press scale, and inline
/// busy spinner swap.
class CrispSecondaryButton extends StatefulWidget {
  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final bool isBusy;
  final Color? foregroundColor;
  final Color? borderColor;
  final Color? backgroundColor;
  final EdgeInsetsGeometry? padding;

  const CrispSecondaryButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.isBusy = false,
    this.foregroundColor,
    this.borderColor,
    this.backgroundColor,
    this.padding,
  });

  @override
  State<CrispSecondaryButton> createState() => _CrispSecondaryButtonState();
}

class _CrispSecondaryButtonState extends State<CrispSecondaryButton> {
  bool _isPressed = false;
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = !widget.isBusy && widget.onPressed != null;
    final motionDuration = AppMotion.resolve(context, AppMotion.quick);
    final fg = widget.foregroundColor ?? AppTheme.textPrimary;
    final baseBg = widget.backgroundColor ?? AppTheme.surface;
    final resolvedBg =
        enabled && _isHovered ? AppTheme.matchaMist : baseBg;
    final resolvedBorder = widget.borderColor ??
        (enabled && _isHovered ? AppTheme.matchaSoft : AppTheme.borderMedium);

    final Widget? leadingWidget = widget.isBusy
        ? SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: fg,
            ),
          )
        : (widget.icon != null ? Icon(widget.icon, size: 18, color: fg) : null);

    final button = OutlinedButton(
      onPressed: enabled ? widget.onPressed : null,
      style: OutlinedButton.styleFrom(
        backgroundColor: resolvedBg,
        foregroundColor: fg,
        side: BorderSide(color: resolvedBorder),
        minimumSize:
            const Size(AppSpacing.minTapHeight, AppSpacing.minTapHeight),
        padding: widget.padding ??
            const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leadingWidget != null) ...[
            leadingWidget,
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: Listener(
        onPointerDown: enabled ? (_) => setState(() => _isPressed = true) : null,
        onPointerUp: (_) {
          if (_isPressed) setState(() => _isPressed = false);
        },
        onPointerCancel: (_) {
          if (_isPressed) setState(() => _isPressed = false);
        },
        child: AnimatedScale(
          scale: (_isPressed && enabled) ? 0.98 : 1.0,
          duration: motionDuration,
          curve: AppMotion.standardCurve,
          child: AnimatedContainer(
            duration: motionDuration,
            curve: AppMotion.standardCurve,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
              boxShadow: enabled ? AppTheme.softShadow : const [],
            ),
            child: button,
          ),
        ),
      ),
    );
  }
}
