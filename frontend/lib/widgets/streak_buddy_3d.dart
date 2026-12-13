import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../services/gamification_engine.dart';

class StreakBuddy3DOverlay extends StatefulWidget {
  final GamificationSnapshot snapshot;
  final VoidCallback onQuickLogFood;
  final VoidCallback onOpenDiary;
  final bool animate;

  const StreakBuddy3DOverlay({
    super.key,
    required this.snapshot,
    required this.onQuickLogFood,
    required this.onOpenDiary,
    this.animate = true,
  });

  @override
  State<StreakBuddy3DOverlay> createState() => _StreakBuddy3DOverlayState();
}

class _StreakBuddy3DOverlayState extends State<StreakBuddy3DOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _minimized = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    if (widget.animate) {
      _ctrl.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _openBuddyDialog() {
    final s = widget.snapshot;
    final p = s.projection;
    final cs = Theme.of(context).colorScheme;
    final wkStr = p.weeklyChangeKg <= -0.02
        ? '${p.weeklyChangeKg.toStringAsFixed(2)} kg'
        : (p.weeklyChangeKg >= 0.02
            ? '+${p.weeklyChangeKg.toStringAsFixed(2)} kg'
            : '0.0 kg');
    final moStr = p.monthlyChangeKg <= -0.05
        ? '${p.monthlyChangeKg.toStringAsFixed(1)} kg'
        : (p.monthlyChangeKg >= 0.05
            ? '+${p.monthlyChangeKg.toStringAsFixed(1)} kg'
            : '0.0 kg');

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        contentPadding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 132,
                  height: 132,
                  child: AnimatedBuilder(
                    animation: _ctrl,
                    builder: (_, _) => CustomPaint(
                      painter: _Buddy3DPainter(
                        t: _ctrl.value,
                        happy: s.buddyHappy,
                        primary: cs.primary,
                        secondary: cs.secondary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  s.buddyHeadline,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: s.buddyHappy ? cs.primary : cs.secondary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                Text(
                  s.buddyMessage,
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Lv.${s.level} · ${s.rankTitle}',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                          Text(
                            '${s.xp} XP',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                              color: cs.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: s.xpIntoLevel / s.xpPerLevel,
                        minHeight: 7,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _ForecastMiniTile(
                              label: '1-Week Est.',
                              value: wkStr,
                              sub: '${p.projectedWeekWeightKg.toStringAsFixed(1)} kg',
                              color: cs.primary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _ForecastMiniTile(
                              label: '1-Month Est.',
                              value: moStr,
                              sub: '${p.projectedMonthWeightKg.toStringAsFixed(1)} kg',
                              color: cs.secondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              widget.onOpenDiary();
            },
            child: const Text('Diary'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              widget.onQuickLogFood();
            },
            icon: const Icon(Icons.add, size: 16),
            label: Text(s.buddyHappy ? 'Log Food (+25 XP)' : 'Fix Streak Now'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.snapshot;
    final cs = Theme.of(context).colorScheme;

    if (_minimized) {
      return Material(
        elevation: 6,
        color: s.buddyHappy ? cs.primaryContainer : cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () => setState(() => _minimized = false),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.local_fire_department_rounded,
                  size: 16,
                  color: s.buddyHappy ? Colors.deepOrange : cs.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Text(
                  '${s.streakDays}d',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        GestureDetector(
          onTap: _openBuddyDialog,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 86,
                height: 92,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      (s.buddyHappy ? cs.primary : Colors.blueGrey)
                          .withValues(alpha: 0.22),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: AnimatedBuilder(
                  animation: _ctrl,
                  builder: (_, _) => CustomPaint(
                    painter: _Buddy3DPainter(
                      t: _ctrl.value,
                      happy: s.buddyHappy,
                      primary: cs.primary,
                      secondary: cs.secondary,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: -2,
                right: -2,
                child: GestureDetector(
                  onTap: () => setState(() => _minimized = true),
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: cs.surface.withValues(alpha: 0.9),
                      shape: BoxShape.circle,
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: Icon(Icons.clear, size: 11, color: cs.onSurfaceVariant),
                  ),
                ),
              ),
              Positioned(
                bottom: 0,
                left: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: s.buddyHappy ? Colors.deepOrange : cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.2),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        s.buddyHappy
                            ? Icons.local_fire_department_rounded
                            : Icons.bolt_rounded,
                        size: 11,
                        color: s.buddyHappy ? Colors.white : cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        '${s.streakDays}d',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: s.buddyHappy ? Colors.white : cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ForecastMiniTile extends StatelessWidget {
  final String label;
  final String value;
  final String sub;
  final Color color;

  const _ForecastMiniTile({
    required this.label,
    required this.value,
    required this.sub,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
          Text('→ $sub', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _Buddy3DPainter extends CustomPainter {
  final double t;
  final bool happy;
  final Color primary;
  final Color secondary;

  const _Buddy3DPainter({
    required this.t,
    required this.happy,
    required this.primary,
    required this.secondary,
  });

  Paint _spherePaint(Rect rect, Color light, Color mid, Color dark) {
    return Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.45),
        radius: 0.95,
        colors: [light, mid, dark],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(rect);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final wave = math.sin(t * math.pi);

    // Bounce when happy, subtle heavy sighing sink when sad.
    final bounceY = happy ? -wave * h * 0.065 : wave * h * 0.025;
    final centerX = w * 0.52;

    // 1. 3D Ground shadow
    final shadowScale = happy ? (1.0 - wave * 0.16) : 1.05;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(centerX, h * 0.92),
        width: w * 0.44 * shadowScale,
        height: h * 0.08 * shadowScale,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.22),
    );

    final bodyLight = happy
        ? Color.lerp(primary, Colors.white, 0.48)!
        : const Color(0xFFB0BEC5);
    final bodyMid = happy ? primary : const Color(0xFF78909C);
    final bodyDark = happy
        ? Color.lerp(primary, Colors.black, 0.45)!
        : const Color(0xFF37474F);

    final skinLight = happy ? const Color(0xFFFFE0B2) : const Color(0xFFE0CFC2);
    final skinMid = happy ? const Color(0xFFFFB74D) : const Color(0xFFBFA89A);
    final skinDark = happy ? const Color(0xFFE65100) : const Color(0xFF7D6B61);

    // 2. 3D Legs / Shoes
    final legY = h * 0.77 + bounceY * 0.5;
    for (final dx in [-w * 0.10, w * 0.10]) {
      final shoeRect = Rect.fromCenter(
        center: Offset(centerX + dx, legY + h * 0.09),
        width: w * 0.14,
        height: h * 0.09,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(shoeRect, Radius.circular(w * 0.05)),
        _spherePaint(shoeRect, bodyLight, bodyMid, bodyDark),
      );
    }

    // 3. 3D Torso (athletic & sleek when happy; noticeably rounder tummy when sad!)
    final torsoWidth = happy ? w * 0.34 : w * 0.46;
    final torsoHeight = happy ? h * 0.30 : h * 0.33;
    final torsoCenter = Offset(
      happy ? centerX : centerX - w * 0.01,
      h * 0.61 + bounceY,
    );
    final torsoRect = Rect.fromCenter(
      center: torsoCenter,
      width: torsoWidth,
      height: torsoHeight,
    );
    canvas.drawOval(torsoRect, _spherePaint(torsoRect, bodyLight, bodyMid, bodyDark));

    // Specular 3D rim gloss on chest/belly
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(torsoCenter.dx - torsoWidth * 0.16, torsoCenter.dy - torsoHeight * 0.22),
        width: torsoWidth * 0.28,
        height: torsoHeight * 0.18,
      ),
      Paint()..color = Colors.white.withValues(alpha: happy ? 0.32 : 0.18),
    );

    // Subtle protruding belly highlight / crease when sad so he's clearly looking at his stomach
    if (!happy) {
      final bellyRect = Rect.fromCenter(
        center: Offset(torsoCenter.dx + w * 0.03, torsoCenter.dy + torsoHeight * 0.12),
        width: torsoWidth * 0.62,
        height: torsoHeight * 0.48,
      );
      canvas.drawOval(
        bellyRect,
        _spherePaint(
          bellyRect,
          const Color(0xFFCFD8DC),
          const Color(0xFF90A4AE),
          const Color(0xFF546E7A),
        ),
      );
      final creasePaint = Paint()
        ..color = const Color(0xFF37474F).withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.016
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(bellyRect.center.dx, bellyRect.center.dy + h * 0.02),
          width: bellyRect.width * 0.55,
          height: bellyRect.height * 0.35,
        ),
        0.2,
        math.pi - 0.4,
        false,
        creasePaint,
      );
    } else {
      // Glowing vitality badge on chest when happy
      canvas.drawCircle(
        Offset(torsoCenter.dx, torsoCenter.dy - h * 0.02),
        w * 0.045,
        Paint()..color = const Color(0xFFFDE68A).withValues(alpha: 0.92),
      );
    }

    // 4. 3D Arms
    final armPaint = Paint()
      ..color = bodyDark
      ..strokeWidth = w * 0.075
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    if (happy) {
      // Raised cheering arms!
      final raise = wave * h * 0.05;
      canvas.drawLine(
        Offset(torsoCenter.dx - torsoWidth * 0.42, torsoCenter.dy - torsoHeight * 0.18),
        Offset(torsoCenter.dx - torsoWidth * 0.72, torsoCenter.dy - torsoHeight * 0.55 - raise),
        armPaint,
      );
      canvas.drawLine(
        Offset(torsoCenter.dx + torsoWidth * 0.42, torsoCenter.dy - torsoHeight * 0.18),
        Offset(torsoCenter.dx + torsoWidth * 0.72, torsoCenter.dy - torsoHeight * 0.58 - raise),
        armPaint,
      );
      // 3D hands
      for (final pt in [
        Offset(torsoCenter.dx - torsoWidth * 0.72, torsoCenter.dy - torsoHeight * 0.55 - raise),
        Offset(torsoCenter.dx + torsoWidth * 0.72, torsoCenter.dy - torsoHeight * 0.58 - raise),
      ]) {
        final handRect = Rect.fromCircle(center: pt, radius: w * 0.048);
        canvas.drawCircle(pt, w * 0.048, _spherePaint(handRect, skinLight, skinMid, skinDark));
      }
    } else {
      // Arms curled inward touching / pointing toward his round tummy
      final leftHand = Offset(torsoCenter.dx - torsoWidth * 0.22, torsoCenter.dy + torsoHeight * 0.14);
      final rightHand = Offset(torsoCenter.dx + torsoWidth * 0.22, torsoCenter.dy + torsoHeight * 0.14);
      canvas.drawLine(
        Offset(torsoCenter.dx - torsoWidth * 0.44, torsoCenter.dy - torsoHeight * 0.10),
        leftHand,
        armPaint,
      );
      canvas.drawLine(
        Offset(torsoCenter.dx + torsoWidth * 0.44, torsoCenter.dy - torsoHeight * 0.10),
        rightHand,
        armPaint,
      );
      for (final pt in [leftHand, rightHand]) {
        final handRect = Rect.fromCircle(center: pt, radius: w * 0.045);
        canvas.drawCircle(pt, w * 0.045, _spherePaint(handRect, skinLight, skinMid, skinDark));
      }
    }

    // 5. 3D Head (tilted down toward stomach when sad, upright & joyful when happy)
    final headRadius = w * 0.185;
    final headCenter = Offset(
      happy ? centerX : centerX + w * 0.025,
      (happy ? h * 0.32 : h * 0.36) + bounceY,
    );
    final headRect = Rect.fromCircle(center: headCenter, radius: headRadius);
    canvas.drawCircle(
      headCenter,
      headRadius,
      _spherePaint(headRect, skinLight, skinMid, skinDark),
    );

    // 3D Hair / Athletic headband cap
    final capPath = Path()
      ..addArc(
        Rect.fromCircle(center: headCenter, radius: headRadius * 1.02),
        math.pi * 1.05,
        math.pi * 0.90,
      );
    canvas.drawPath(
      capPath,
      Paint()..color = happy ? bodyDark : const Color(0xFF263238),
    );

    // Headband stripe
    canvas.drawArc(
      Rect.fromCircle(center: headCenter, radius: headRadius * 0.96),
      math.pi * 1.12,
      math.pi * 0.76,
      false,
      Paint()
        ..color = happy ? secondary : const Color(0xFF607D8B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.032
        ..strokeCap = StrokeCap.round,
    );

    // 6. Facial expression
    final eyeY = happy ? headCenter.dy - headRadius * 0.05 : headCenter.dy + headRadius * 0.18;
    final eyeLx = headCenter.dx - headRadius * 0.34;
    final eyeRx = headCenter.dx + headRadius * 0.34;

    if (happy) {
      // Bright eyes + joyful grin
      for (final ex in [eyeLx, eyeRx]) {
        canvas.drawCircle(Offset(ex, eyeY), w * 0.028, Paint()..color = const Color(0xFF1F2937));
        canvas.drawCircle(
          Offset(ex - w * 0.008, eyeY - w * 0.008),
          w * 0.010,
          Paint()..color = Colors.white,
        );
      }
      // Rosy cheeks
      for (final cx in [headCenter.dx - headRadius * 0.54, headCenter.dx + headRadius * 0.54]) {
        canvas.drawCircle(
          Offset(cx, eyeY + headRadius * 0.25),
          w * 0.028,
          Paint()..color = const Color(0xFFF43F5E).withValues(alpha: 0.35),
        );
      }
      // Big smile
      final smileRect = Rect.fromCenter(
        center: Offset(headCenter.dx, headCenter.dy + headRadius * 0.32),
        width: headRadius * 0.76,
        height: headRadius * 0.48,
      );
      canvas.drawArc(smileRect, 0.15, math.pi - 0.3, false, Paint()
        ..color = const Color(0xFF1F2937)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.024
        ..strokeCap = StrokeCap.round);

      // Floating golden sparkles around happy buddy
      final sparkPaint = Paint()..color = const Color(0xFFFBBF24).withValues(alpha: 0.65 + 0.35 * wave);
      canvas.drawCircle(Offset(w * 0.16, h * 0.22 - wave * h * 0.04), w * 0.025, sparkPaint);
      canvas.drawCircle(Offset(w * 0.86, h * 0.25 + wave * h * 0.03), w * 0.022, sparkPaint);
    } else {
      // Eyes tilted DOWN looking directly at his stomach!
      for (final ex in [eyeLx, eyeRx]) {
        canvas.drawOval(
          Rect.fromCenter(center: Offset(ex, eyeY), width: w * 0.065, height: w * 0.055),
          Paint()..color = Colors.white,
        );
        // Pupils positioned at the very bottom of the eyes (looking down at tummy!)
        canvas.drawCircle(
          Offset(ex, eyeY + w * 0.015),
          w * 0.020,
          Paint()..color = const Color(0xFF1F2937),
        );
      }
      // Sad angled eyebrows
      final browPaint = Paint()
        ..color = const Color(0xFF263238)
        ..strokeWidth = w * 0.020
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(eyeLx - w * 0.035, eyeY - w * 0.030),
        Offset(eyeLx + w * 0.028, eyeY - w * 0.050),
        browPaint,
      );
      canvas.drawLine(
        Offset(eyeRx - w * 0.028, eyeY - w * 0.050),
        Offset(eyeRx + w * 0.035, eyeY - w * 0.030),
        browPaint,
      );
      // Sad frown
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(headCenter.dx, headCenter.dy + headRadius * 0.56),
          width: headRadius * 0.56,
          height: headRadius * 0.30,
        ),
        math.pi + 0.3,
        math.pi - 0.6,
        false,
        Paint()
          ..color = const Color(0xFF263238)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.022
          ..strokeCap = StrokeCap.round,
      );
      // Small sweat/tear drop on temple
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(headCenter.dx + headRadius * 0.72, eyeY + wave * h * 0.02),
          width: w * 0.028,
          height: w * 0.042,
        ),
        Paint()..color = const Color(0xFF38BDF8).withValues(alpha: 0.85),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _Buddy3DPainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.happy != happy ||
      oldDelegate.primary != primary ||
      oldDelegate.secondary != secondary;
}
