import 'dart:math';
import 'package:flutter/material.dart';

/// Capa sutil y ultra-ligera de copos de nieve para la temporada navideña (hasta el 7 de enero).
/// Respeta el modo ahorro de batería (si [enabled] es false, no consume CPU ni repinta).
class FestiveSnowOverlay extends StatefulWidget {
  final bool enabled;
  final Widget child;

  const FestiveSnowOverlay({
    super.key,
    required this.enabled,
    required this.child,
  });

  @override
  State<FestiveSnowOverlay> createState() => _FestiveSnowOverlayState();
}

class _SnowFlake {
  final double x;
  final double yOffset;
  final double radius;
  final double speed;
  final double drift;
  final double opacity;

  const _SnowFlake({
    required this.x,
    required this.yOffset,
    required this.radius,
    required this.speed,
    required this.drift,
    required this.opacity,
  });
}

class _FestiveSnowOverlayState extends State<FestiveSnowOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_SnowFlake> _flakes;

  @override
  void initState() {
    super.initState();
    final rng = Random(20261225);
    _flakes = List.generate(22, (_) {
      return _SnowFlake(
        x: rng.nextDouble(),
        yOffset: rng.nextDouble(),
        radius: 1.3 + rng.nextDouble() * 2.1,
        speed: 0.4 + rng.nextDouble() * 0.7,
        drift: (rng.nextDouble() - 0.5) * 0.06,
        opacity: 0.14 + rng.nextDouble() * 0.22,
      );
    });
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    );
    if (widget.enabled) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant FestiveSnowOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.enabled && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (_, __) => CustomPaint(
                  painter: _SnowPainter(
                    flakes: _flakes,
                    progress: _controller.value,
                    color: isDark ? Colors.white : const Color(0xFFD32F2F),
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

class _SnowPainter extends CustomPainter {
  final List<_SnowFlake> flakes;
  final double progress;
  final Color color;

  const _SnowPainter({
    required this.flakes,
    required this.progress,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    for (final f in flakes) {
      final t = (f.yOffset + progress * f.speed) % 1.0;
      final dx = (f.x + sin(t * 2 * pi) * f.drift) * size.width;
      final dy = t * size.height;
      paint.color = color.withValues(alpha: f.opacity);
      canvas.drawCircle(Offset(dx, dy), f.radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
