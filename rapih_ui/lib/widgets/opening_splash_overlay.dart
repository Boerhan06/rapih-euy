import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

/// Full-bleed opening splash overlay that plays the bundled animated WebP
/// (`assets/images/opening_animation.webp`) once on app launch while the main
/// workspace initializes underneath, then smoothly fades and scales out.
class OpeningSplashOverlay extends StatefulWidget {
  final Widget child;
  final Duration playDuration;
  final Duration exitDuration;

  const OpeningSplashOverlay({
    super.key,
    required this.child,
    this.playDuration = const Duration(milliseconds: 3850),
    this.exitDuration = const Duration(milliseconds: 420),
  });

  @override
  State<OpeningSplashOverlay> createState() => _OpeningSplashOverlayState();
}

class _OpeningSplashOverlayState extends State<OpeningSplashOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _exitController;
  late final CurvedAnimation _exitCurve;
  late final Animation<double> _opacityAnim;
  late final Animation<double> _scaleAnim;
  Timer? _autoDismissTimer;
  bool _dismissed = false;
  bool _exiting = false;
  bool _reducedMotionChecked = false;

  @override
  void initState() {
    super.initState();
    _exitController = AnimationController(
      vsync: this,
      duration: widget.exitDuration,
    );
    _exitCurve = CurvedAnimation(
      parent: _exitController,
      curve: AppMotion.entranceCurve,
    );
    _opacityAnim = Tween<double>(begin: 1.0, end: 0.0).animate(_exitCurve);
    _scaleAnim = Tween<double>(begin: 1.0, end: 1.035).animate(_exitCurve);
    _exitController.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _dismissed = true);
      }
    });

    _autoDismissTimer = Timer(widget.playDuration, _triggerExit);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_reducedMotionChecked) {
      _reducedMotionChecked = true;
      if (AppMotion.isReducedMotion(context)) {
        _autoDismissTimer?.cancel();
        _dismissed = true;
      }
    }
  }

  void _triggerExit() {
    if (_exiting || _dismissed || !mounted) return;
    _exiting = true;
    _autoDismissTimer?.cancel();
    if (AppMotion.isReducedMotion(context)) {
      setState(() => _dismissed = true);
    } else {
      _exitController.forward();
    }
  }

  @override
  void dispose() {
    _autoDismissTimer?.cancel();
    _exitCurve.dispose();
    _exitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissed) {
      return widget.child;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned.fill(
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): _triggerExit,
              const SingleActivator(LogicalKeyboardKey.space): _triggerExit,
              const SingleActivator(LogicalKeyboardKey.enter): _triggerExit,
            },
            child: Focus(
              autofocus: true,
              child: AnimatedBuilder(
                animation: _exitController,
                builder: (context, overlayChild) {
                  return IgnorePointer(
                    ignoring: _exiting,
                    child: Opacity(
                      opacity: _opacityAnim.value,
                      child: Transform.scale(
                        scale: _scaleAnim.value,
                        child: overlayChild,
                      ),
                    ),
                  );
                },
                child: Material(
                  color: const Color(0xFFF3F7EE),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _triggerExit,
                        child: Image.asset(
                          'assets/images/opening_animation.webp',
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          filterQuality: FilterQuality.medium,
                          errorBuilder: (_, __, ___) {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              _triggerExit();
                            });
                            return const ColoredBox(color: Color(0xFFF3F7EE));
                          },
                        ),
                      ),
                      Positioned(
                        right: 24,
                        bottom: 24,
                        child: Material(
                          color: Colors.white.withValues(alpha: 0.88),
                          borderRadius:
                              BorderRadius.circular(AppSpacing.pillRadius),
                          elevation: 0,
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: _triggerExit,
                            borderRadius:
                                BorderRadius.circular(AppSpacing.pillRadius),
                            child: Container(
                              constraints: const BoxConstraints(
                                minHeight: AppSpacing.minTapHeight,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  AppSpacing.pillRadius,
                                ),
                                border: Border.all(
                                  color: AppTheme.borderMedium,
                                ),
                                boxShadow: AppTheme.softShadow,
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Lewati',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.matchaDark,
                                    ),
                                  ),
                                  SizedBox(width: 6),
                                  Icon(
                                    Icons.skip_next_rounded,
                                    size: 16,
                                    color: AppTheme.matchaPrimary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
