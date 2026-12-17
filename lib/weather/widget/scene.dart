import 'dart:math';

import 'package:e1547/weather/weather.dart';
import 'package:flutter/material.dart';

/// Lux1547: the living sky behind the Weather disguise screen.
///
/// Everything painted here is slaved to the real reported condition:
/// clouds only when Open-Meteo says cloudy, rain only when it is
/// raining, snow only when it is snowing, and the sun or moon follows
/// the report's `is_day`. Cloud drift speeds up with the reported
/// wind. Nothing decorative ever contradicts the actual weather.
class WeatherScene extends StatefulWidget {
  const WeatherScene({
    super.key,
    required this.code,
    required this.isDay,
    required this.windSpeed,
  });

  final int code;
  final bool isDay;
  final double windSpeed;

  @override
  State<WeatherScene> createState() => _WeatherSceneState();
}

class _WeatherSceneState extends State<WeatherScene>
    with SingleTickerProviderStateMixin {
  // One slow loop drives every element; positions are computed modulo
  // the loop so motion never visibly jumps or freezes.
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 90),
  )..repeat();

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _SkyPainter(
        repaint: _clock,
        t: _clock,
        kind: skyKindForCode(widget.code),
        code: widget.code,
        isDay: widget.isDay,
        windSpeed: widget.windSpeed,
      ),
      child: const SizedBox.expand(),
    );
  }
}

class _SkyPainter extends CustomPainter {
  _SkyPainter({
    required this.repaint,
    required this.t,
    required this.kind,
    required this.code,
    required this.isDay,
    required this.windSpeed,
  }) : super(repaint: repaint) {
    final random = Random(1547);
    _stars = [
      for (int i = 0; i < 46; i++)
        (
          x: random.nextDouble(),
          y: random.nextDouble() * 0.55,
          phase: random.nextDouble(),
          size: 0.8 + random.nextDouble() * 1.4,
        ),
    ];
    _clouds = [
      for (int i = 0; i < 7; i++)
        (
          x: random.nextDouble() * 1.3,
          y: 0.03 + random.nextDouble() * 0.36,
          scale: 0.6 + random.nextDouble() * 0.9,
          speed: 0.6 + random.nextDouble() * 0.8,
        ),
    ];
    _drops = [
      for (int i = 0; i < 160; i++)
        (
          x: random.nextDouble(),
          y: random.nextDouble(),
          speed: 0.55 + random.nextDouble() * 0.6,
          length: 9 + random.nextDouble() * 9,
        ),
    ];
    _flakes = [
      for (int i = 0; i < 120; i++)
        (
          x: random.nextDouble(),
          y: random.nextDouble(),
          speed: 0.05 + random.nextDouble() * 0.09,
          size: 1.4 + random.nextDouble() * 1.9,
          sway: random.nextDouble(),
        ),
    ];
  }

  final Listenable repaint;
  final Animation<double> t;
  final SkyKind kind;
  final int code;
  final bool isDay;
  final double windSpeed;

  late final List<({double x, double y, double phase, double size})> _stars;
  late final List<({double x, double y, double scale, double speed})> _clouds;
  late final List<({double x, double y, double speed, double length})> _drops;
  late final List<
    ({double x, double y, double speed, double size, double sway})
  >
  _flakes;

  /// Seconds into the 90-second loop.
  double get _seconds => t.value * 90;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (!isDay && (kind == SkyKind.clear || kind == SkyKind.fewClouds)) {
      _paintStars(canvas, w, h);
    }
    if (kind == SkyKind.clear || kind == SkyKind.fewClouds) {
      if (isDay) {
        _paintSun(canvas, w, h, dim: kind == SkyKind.fewClouds);
      } else {
        _paintMoon(canvas, w, h);
      }
    }
    _paintClouds(canvas, w, h);
    switch (kind) {
      case SkyKind.fog:
        _paintFog(canvas, w, h);
      case SkyKind.drizzle:
        _paintRain(canvas, w, h, count: 42, alpha: 0.22);
      case SkyKind.rain:
        _paintRain(canvas, w, h, count: 92, alpha: 0.32);
      case SkyKind.heavyRain:
        _paintRain(canvas, w, h, count: 150, alpha: 0.4);
      case SkyKind.thunder:
        _paintRain(canvas, w, h, count: 130, alpha: 0.36);
        _paintLightning(canvas, w, h);
      case SkyKind.snow:
        _paintSnow(canvas, w, h);
      case SkyKind.clear || SkyKind.fewClouds || SkyKind.overcast:
        break;
    }
  }

  void _paintStars(Canvas canvas, double w, double h) {
    final paint = Paint();
    for (final star in _stars) {
      final twinkle =
          0.35 + 0.65 * (0.5 + 0.5 * sin(_seconds * 2 + star.phase * 6.28));
      paint.color = Colors.white.withValues(alpha: 0.75 * twinkle);
      canvas.drawCircle(Offset(star.x * w, star.y * h), star.size, paint);
    }
  }

  void _paintSun(Canvas canvas, double w, double h, {required bool dim}) {
    final center = Offset(w * 0.76, h * 0.15 + sin(_seconds * 0.2) * 3);
    final alpha = dim ? 0.45 : 0.9;
    final glow = Paint()
      ..color = const Color(0xFFFFDF8A).withValues(alpha: 0.25 * alpha)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24);
    canvas.drawCircle(center, 52, glow);
    canvas.drawCircle(
      center,
      30,
      Paint()..color = const Color(0xFFFFD968).withValues(alpha: alpha),
    );
  }

  void _paintMoon(Canvas canvas, double w, double h) {
    final center = Offset(w * 0.76, h * 0.15);
    final body = Path()..addOval(Rect.fromCircle(center: center, radius: 24));
    final bite = Path()
      ..addOval(
        Rect.fromCircle(center: center + const Offset(11, -7), radius: 20),
      );
    canvas.drawPath(
      Path.combine(PathOperation.difference, body, bite),
      Paint()..color = const Color(0xFFF2ECD8).withValues(alpha: 0.92),
    );
  }

  void _paintClouds(Canvas canvas, double w, double h) {
    final (count, color) = switch (kind) {
      SkyKind.clear => (0, Colors.white),
      SkyKind.fewClouds =>
        isDay
            ? (3, Colors.white.withValues(alpha: 0.85))
            : (3, const Color(0xFFAEBDD6).withValues(alpha: 0.4)),
      SkyKind.overcast =>
        isDay
            ? (6, const Color(0xFFC9D3DD).withValues(alpha: 0.9))
            : (6, const Color(0xFF8E9DB4).withValues(alpha: 0.45)),
      SkyKind.fog =>
        isDay
            ? (2, Colors.white.withValues(alpha: 0.5))
            : (2, const Color(0xFFAEBDD6).withValues(alpha: 0.3)),
      SkyKind.snow =>
        isDay
            ? (4, Colors.white.withValues(alpha: 0.9))
            : (4, const Color(0xFFAEBDD6).withValues(alpha: 0.45)),
      SkyKind.drizzle || SkyKind.rain =>
        isDay
            ? (5, const Color(0xFFB9C6D2).withValues(alpha: 0.9))
            : (5, const Color(0xFF8494AB).withValues(alpha: 0.5)),
      SkyKind.heavyRain || SkyKind.thunder =>
        isDay
            ? (6, const Color(0xFF9DADBd).withValues(alpha: 0.92))
            : (6, const Color(0xFF71829A).withValues(alpha: 0.5)),
    };
    if (count == 0) return;
    final paint = Paint()..color = color;
    // Real wind drives the drift: calm air barely moves, a storm
    // pushes the clouds across.
    final drift = _seconds * 0.004 * (0.3 + windSpeed / 18);
    for (int i = 0; i < count; i++) {
      final cloud = _clouds[i];
      final span = w + 260;
      final x = ((cloud.x + drift * cloud.speed) % 1.3) / 1.3 * span - 130;
      final y = cloud.y * h;
      final s = cloud.scale;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: 118 * s, height: 34 * s),
        paint,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x - 30 * s, y + 5 * s),
          width: 74 * s,
          height: 26 * s,
        ),
        paint,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x + 32 * s, y + 4 * s),
          width: 82 * s,
          height: 28 * s,
        ),
        paint,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x + 2 * s, y - 12 * s),
          width: 66 * s,
          height: 30 * s,
        ),
        paint,
      );
    }
  }

  void _paintFog(Canvas canvas, double w, double h) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: isDay ? 0.13 : 0.08);
    for (int i = 0; i < 4; i++) {
      final y = h * (0.34 + i * 0.16);
      final shift = sin(_seconds * 0.11 + i * 1.7) * 26;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(-40 + shift, y, w + 80, 30 + i * 5),
          const Radius.circular(18),
        ),
        paint,
      );
    }
  }

  void _paintRain(
    Canvas canvas,
    double w,
    double h, {
    required int count,
    required double alpha,
  }) {
    final slant = (windSpeed / 6).clamp(0, 7).toDouble();
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: alpha)
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < count; i++) {
      final drop = _drops[i];
      final y = ((drop.y + _seconds * drop.speed) % 1.12 - 0.06) * h;
      final x = drop.x * w + y * slant * 0.06;
      canvas.drawLine(Offset(x, y), Offset(x + slant, y + drop.length), paint);
    }
  }

  void _paintSnow(Canvas canvas, double w, double h) {
    // Density follows the reported code: light snow (71) is sparse,
    // heavy snow and snow showers (75, 86) fall thick.
    final count = switch (code) {
      71 || 85 => 48,
      73 => 80,
      77 => 40,
      _ => 115,
    };
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.85);
    for (int i = 0; i < count && i < _flakes.length; i++) {
      final flake = _flakes[i];
      final y = ((flake.y + _seconds * flake.speed) % 1.1 - 0.05) * h;
      final x = flake.x * w + sin(_seconds * 0.7 + flake.sway * 6.28) * 12;
      canvas.drawCircle(Offset(x, y), flake.size, paint);
    }
  }

  void _paintLightning(Canvas canvas, double w, double h) {
    final cycle = _seconds % 11;
    double alpha = 0;
    if (cycle < 0.1) {
      alpha = 0.4 * (1 - cycle / 0.1);
    } else if (cycle > 0.34 && cycle < 0.46) {
      alpha = 0.28 * (1 - (cycle - 0.34) / 0.12);
    }
    if (alpha <= 0) return;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()..color = Colors.white.withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(_SkyPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.code != code ||
      oldDelegate.isDay != isDay ||
      oldDelegate.windSpeed != windSpeed;
}

/// One bird of the weather screen's flock. Birds perch in all four
/// corners and at a couple of other spots in the scene, pure scenery
/// to anyone glancing at the phone. They all idle the same way —
/// a slow, subtle breathing bob, wing nearly still.
///
/// The tell: exactly one bird is the guide, the one perched at the
/// next corner of the unlock sequence. Only it moves with purpose:
/// every few seconds it does a small hop, then a head-peck, while
/// the rest of the flock sits still. After a correct corner tap the
/// restless behaviour moves to the bird at the following corner;
/// a wrong tap or an abandoned sequence sends it back to the first
/// corner's bird. Nothing is labelled and nothing explains itself —
/// a lone bird gliding corner to corner would be a signpost, but a
/// flock with one fidgety member is just birds.
class CornerBird extends StatefulWidget {
  const CornerBird({
    super.key,
    required this.isDay,
    this.guide = false,
    this.facingLeft = false,
  });

  final bool isDay;

  /// Whether this bird is the current guide: it hops and pecks
  /// while the rest of the flock only breathes.
  final bool guide;

  /// Perch variety, so the flock does not look stamped out: birds
  /// on the right side of the scene face into the screen.
  final bool facingLeft;

  @override
  State<CornerBird> createState() => _CornerBirdState();
}

class _CornerBirdState extends State<CornerBird>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: _cycleFor(widget.guide),
  );

  static Duration _cycleFor(bool guide) => guide
      ? const Duration(milliseconds: 3000)
      : const Duration(milliseconds: 5200);

  @override
  void initState() {
    super.initState();
    _run();
  }

  void _run() => _anim.repeat(reverse: !widget.guide);

  @override
  void didUpdateWidget(CornerBird oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.guide != widget.guide) {
      // The fidget moves to another bird: this one changes tempo
      // and behaviour to match its new role.
      _anim.duration = _cycleFor(widget.guide);
      _run();
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, child) {
        final v = _anim.value;
        double hop = 0;
        double peck = 0;
        double wing;
        double bob;
        if (widget.guide) {
          // One cycle: a hop in the first fifth, a head-peck a
          // little later, then stillness until the cycle repeats.
          if (v < 0.22) {
            hop = sin(3.14159 * (v / 0.22));
          }
          if (v >= 0.45 && v < 0.62) {
            peck = sin(3.14159 * ((v - 0.45) / 0.17));
          }
          wing = hop > 0 ? hop : 0.12 + 0.1 * sin(v * 6.2832);
          bob = hop > 0 ? 0 : sin(v * 6.2832) * 0.5;
        } else {
          // The flock at rest: a slow breathing bob, wing barely
          // stirring. Alive, but saying nothing.
          wing = 0.1 + v * 0.15;
          bob = v * 0.9;
        }
        return CustomPaint(
          painter: _BirdPainter(
            hop: hop,
            peck: peck,
            wing: wing,
            bob: bob,
            facingLeft: widget.facingLeft,
            color: widget.isDay
                ? const Color(0xFF22344E).withValues(alpha: 0.75)
                : const Color(0xFFE8ECF5).withValues(alpha: 0.85),
          ),
          child: const SizedBox.expand(),
        );
      },
    );
  }
}

class _BirdPainter extends CustomPainter {
  const _BirdPainter({
    required this.hop,
    required this.peck,
    required this.wing,
    required this.bob,
    required this.facingLeft,
    required this.color,
  });

  /// 0..1 hop lift (guide bird only).
  final double hop;

  /// 0..1 head-peck dip (guide bird only).
  final double peck;

  /// 0..1 wing lift.
  final double wing;

  /// Idle breathing offset, in logical pixels.
  final double bob;

  final bool facingLeft;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (facingLeft) {
      canvas.save();
      canvas.translate(size.width / 2, 0);
      canvas.scale(-1, 1);
      canvas.translate(-size.width / 2, 0);
    }
    final paint = Paint()..color = color;
    final cx = size.width / 2;
    final cy = size.height / 2 + bob - hop * 7;
    // Body.
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, cy), width: 17, height: 11),
      paint,
    );
    // Head, dipping when the bird pecks.
    final headY = cy - 5 + peck * 3.2;
    canvas.drawCircle(Offset(cx + 8, headY), 4.6, paint);
    // Beak, tipping down with the peck.
    final beak = Path()
      ..moveTo(cx + 12, headY - 0.6)
      ..lineTo(cx + 16.5, headY + 0.8 + peck * 1.6)
      ..lineTo(cx + 12, headY + 2)
      ..close();
    canvas.drawPath(beak, paint);
    // Tail.
    final tail = Path()
      ..moveTo(cx - 7, cy - 1)
      ..lineTo(cx - 14, cy - 4.5)
      ..lineTo(cx - 13, cy + 2.5)
      ..close();
    canvas.drawPath(tail, paint);
    // Wing: flaps hard during the hop, barely stirs at rest.
    final wingLift = 3 + wing * 5;
    final wingPath = Path()
      ..moveTo(cx - 2, cy - 3)
      ..quadraticBezierTo(cx - 4, cy - 4 - wingLift, cx - 10, cy - 2 - wingLift)
      ..quadraticBezierTo(cx - 5, cy + 1, cx + 1, cy - 1)
      ..close();
    canvas.drawPath(wingPath, paint);
    if (facingLeft) {
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_BirdPainter oldDelegate) =>
      oldDelegate.hop != hop ||
      oldDelegate.peck != peck ||
      oldDelegate.wing != wing ||
      oldDelegate.bob != bob ||
      oldDelegate.facingLeft != facingLeft ||
      oldDelegate.color != color;
}
