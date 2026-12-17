import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';

class CalorieRing extends StatelessWidget {
  final double consumed;
  final int budget;
  final double size;
  final String? subtitle;

  const CalorieRing({
    super.key,
    required this.consumed,
    required this.budget,
    this.size = 140,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final safeBudget = budget <= 0 ? 2000 : budget;
    final ratio = (consumed / safeBudget).clamp(0.0, 1.3);
    final over = consumed > safeBudget;

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(
          progress: ratio.clamp(0.0, 1.0),
          startColor: over ? cs.secondary : cs.primary,
          endColor: over ? Colors.redAccent : cs.tertiary,
          trackColor: cs.surfaceContainerHighest,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                consumed.round().toString(),
                style: TextStyle(
                  fontSize: size < 124 ? 22 : 26,
                  fontWeight: FontWeight.w800,
                  color: over ? cs.secondary : cs.onSurface,
                ),
              ),
              Text(
                subtitle ?? 'of $safeBudget kcal',
                style: TextStyle(
                  fontSize: 11,
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  final Color startColor;
  final Color endColor;
  final Color trackColor;

  _RingPainter({
    required this.progress,
    required this.startColor,
    required this.endColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 9.5;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    final activePaint = Paint()
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: 1.5 * math.pi,
        colors: [startColor, endColor],
      ).createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, trackPaint);
    if (progress > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        activePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.startColor != startColor ||
      oldDelegate.endColor != endColor ||
      oldDelegate.trackColor != trackColor;
}

class MacroBar extends StatelessWidget {
  final String label;
  final double value;
  final double target;
  final Color color;

  const MacroBar({
    super.key,
    required this.label,
    required this.value,
    required this.target,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pct = target > 0 ? (value / target).clamp(0.0, 1.0) : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                label,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              '${value.toStringAsFixed(0)}/${target.toStringAsFixed(0)}g',
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 7,
            backgroundColor: cs.surfaceContainerHighest,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}

class PfcfBadgesRow extends StatelessWidget {
  final PfcfRatio pfcf;
  const PfcfBadgesRow({super.key, required this.pfcf});

  Color _badgeColor(BuildContext context, String? status) {
    final cs = Theme.of(context).colorScheme;
    switch (status) {
      case 'BALANCED':
        return cs.primary;
      case 'HIGH':
        return cs.secondary;
      case 'LOW':
        return const Color(0xFF4A7C9B);
      default:
        return cs.onSurfaceVariant;
    }
  }

  Widget _chip(BuildContext context, String label, double pct, String? status) {
    final c = _badgeColor(context, status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Text(
        '$label ${pct.toStringAsFixed(0)}%${status != null ? ' · $status' : ''}',
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: c),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        _chip(context, 'P', pfcf.proteinPct, pfcf.proteinBalance),
        _chip(context, 'C', pfcf.carbsPct, pfcf.carbsBalance),
        _chip(context, 'F', pfcf.fatsPct, pfcf.fatsBalance),
        _chip(context, 'Fib', pfcf.fibrePct, pfcf.fibreBalance),
      ],
    );
  }
}

class MicroNutrientsPanel extends StatelessWidget {
  final MicroNutrients micros;
  final Map<String, double> targets;
  final bool compact;

  const MicroNutrientsPanel({
    super.key,
    required this.micros,
    this.targets = const {},
    this.compact = false,
  });

  double _target(String key, double fallback) => targets[key] ?? fallback;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final items = [
      ('Calcium', micros.calcium, _target('calcium', 1000), 'mg', Colors.teal),
      ('Iron', micros.iron, _target('iron', 18), 'mg', Colors.redAccent),
      ('Vitamin C', micros.vitaminC, _target('vitamin_c', 90), 'mg', Colors.orange),
      ('Vitamin A', micros.vitaminA, _target('vitamin_a', 900), 'mcg', Colors.amber),
      ('Magnesium', micros.magnesium, _target('magnesium', 400), 'mg', Colors.indigo),
      ('Zinc', micros.zinc, _target('zinc', 11), 'mg', Colors.purple),
      ('Sodium', micros.sodium, _target('sodium', 2300), 'mg', Colors.blueGrey),
      ('Sugar', micros.sugar, _target('sugar', 36), 'g', Colors.pink),
      ('Sat. Fat', micros.saturatedFats, _target('saturated_fats', 20), 'g', Colors.deepOrange),
      ('Cholesterol', micros.cholesterol, _target('cholesterol', 300), 'mg', Colors.brown),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = compact
            ? (constraints.maxWidth >= 380 ? 2 : 1)
            : (constraints.maxWidth >= 600 ? 5 : 2);
        const spacing = 8.0;
        final itemWidth = (constraints.maxWidth - spacing * (cols - 1)) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: items.map((it) {
            final pct = it.$3 > 0 ? (it.$2 / it.$3).clamp(0.0, 1.0) : 0.0;
            return Container(
              width: itemWidth,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          it.$1,
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        '${it.$2.toStringAsFixed(it.$2 >= 10 ? 0 : 1)}${it.$4}',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: it.$5),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: pct,
                      minHeight: 4,
                      backgroundColor: cs.surfaceContainerHighest,
                      valueColor: AlwaysStoppedAnimation<Color>(it.$5),
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Goal ${it.$3.toStringAsFixed(0)} ${it.$4}',
                      style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            );
          }).toList(),
        );
      },
    );
  }
}

/// Interactive Health Fuel food portion, macro & micronutrient calculator sheet.
class FoodCalculatorSheet extends StatefulWidget {
  final FoodItem food;
  final String initialMealType;
  final Future<void> Function(
    FoodMeasure measure,
    double quantity,
    String mealType,
  ) onLogFood;

  const FoodCalculatorSheet({
    super.key,
    required this.food,
    required this.initialMealType,
    required this.onLogFood,
  });

  @override
  State<FoodCalculatorSheet> createState() => _FoodCalculatorSheetState();
}

class _FoodCalculatorSheetState extends State<FoodCalculatorSheet> {
  int _selectedMeasureIndex = 0;
  late String _selectedMealType;
  double _quantity = 1.0;
  final _qtyController = TextEditingController(text: '1');
  bool _saving = false;

  static const _mealLabels = <String, String>{
    'B': 'Breakfast',
    'SM': 'Morning Snack',
    'L': 'Lunch',
    'S': 'Evening Snack',
    'D': 'Dinner',
  };

  FoodMeasure get _selectedMeasure => widget.food.measures[_selectedMeasureIndex];

  @override
  void initState() {
    super.initState();
    final idx = widget.food.measures.indexOf(widget.food.defaultMeasure);
    _selectedMeasureIndex = idx >= 0 ? idx : 0;
    _selectedMealType = widget.initialMealType;
  }

  @override
  void dispose() {
    _qtyController.dispose();
    super.dispose();
  }

  double _scaled(double per100g) {
    return (per100g * _quantity * _selectedMeasure.measureWeight) / 100.0;
  }

  void _setQty(double q) {
    setState(() {
      _quantity = q.clamp(0.1, 100.0);
      _qtyController.text = _quantity == _quantity.roundToDouble()
          ? _quantity.toInt().toString()
          : _quantity.toString();
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cal = _scaled(widget.food.caloriesPer100g);
    final p = _scaled(widget.food.proteinPer100g);
    final c = _scaled(widget.food.carbsPer100g);
    final f = _scaled(widget.food.fatsPer100g);
    final fib = _scaled(widget.food.fibrePer100g);
    final grams = _quantity * _selectedMeasure.measureWeight;
    final scaledMicros = widget.food.microsPer100g.scaled(grams / 100.0);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.food.foodName,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.food.caloriesPer100g.toStringAsFixed(0)} kcal per 100g · Category ${widget.food.foodCategory}',
                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [cs.primary.withValues(alpha: 0.16), cs.secondary.withValues(alpha: 0.14)]),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      Text(
                        cal.toStringAsFixed(1),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: cs.primary,
                        ),
                      ),
                      Text('kcal', style: TextStyle(fontSize: 11, color: cs.primary)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            PfcfBadgesRow(pfcf: widget.food.pfcf),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: DropdownButtonFormField<int>(
                    initialValue: _selectedMeasureIndex,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Serving Unit',
                      isDense: true,
                    ),
                    items: List.generate(
                      widget.food.measures.length,
                      (index) {
                        final m = widget.food.measures[index];
                        return DropdownMenuItem<int>(
                          value: index,
                          child: Text(
                            '${m.measureName} (${m.measureWeight.toStringAsFixed(1)}g)',
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      },
                    ),
                    onChanged: (val) {
                      if (val != null) setState(() => _selectedMeasureIndex = val);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _qtyController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Qty',
                      isDense: true,
                    ),
                    onChanged: (v) {
                      final parsed = double.tryParse(v);
                      if (parsed != null && parsed > 0) {
                        setState(() => _quantity = parsed);
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [0.5, 1.0, 1.5, 2.0, 3.0]
                  .map(
                    (q) => ChoiceChip(
                      label: Text('${q == q.roundToDouble() ? q.toInt() : q}x'),
                      selected: (_quantity - q).abs() < 0.01,
                      onSelected: (_) => _setQty(q),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _MacroTile('Weight', '${grams.toStringAsFixed(0)} g'),
                  _MacroTile('Protein', '${p.toStringAsFixed(1)} g'),
                  _MacroTile('Carbs', '${c.toStringAsFixed(1)} g'),
                  _MacroTile('Fats', '${f.toStringAsFixed(1)} g'),
                  _MacroTile('Fibre', '${fib.toStringAsFixed(1)} g'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                'Micronutrients (${scaledMicros.isEstimated ? 'Estimated' : 'Exact'})',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: MicroNutrientsPanel(micros: scaledMicros, compact: true),
                ),
              ],
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _selectedMealType,
              decoration: const InputDecoration(
                labelText: 'Log to Meal',
                isDense: true,
              ),
              items: _mealLabels.entries
                  .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                  .toList(),
              onChanged: (val) {
                if (val != null) setState(() => _selectedMealType = val);
              },
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving
                    ? null
                    : () async {
                        setState(() => _saving = true);
                        try {
                          await widget.onLogFood(_selectedMeasure, _quantity, _selectedMealType);
                          if (context.mounted) Navigator.of(context).pop(true);
                        } finally {
                          if (mounted) setState(() => _saving = false);
                        }
                      },
                icon: const Icon(Icons.add_circle_outline),
                label: Text(_saving ? 'Logging...' : 'Add ${cal.toStringAsFixed(0)} kcal to ${_mealLabels[_selectedMealType]}'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MacroTile extends StatelessWidget {
  final String label;
  final String value;
  const _MacroTile(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
        Text(label, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
      ],
    );
  }
}

typedef VitalArcLogo = HealthFuelLogo;
typedef NutriPulseLogo = HealthFuelLogo;

class HealthFuelLogo extends StatelessWidget {
  final double size;
  final double borderRadius;

  const HealthFuelLogo({
    super.key,
    this.size = 64,
    this.borderRadius = 18,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _HealthFuelLogoPainter(
            primary: cs.primary,
            secondary: cs.secondary,
            isDark: isDark,
          ),
        ),
      ),
    );
  }
}

class _HealthFuelLogoPainter extends CustomPainter {
  final Color primary;
  final Color secondary;
  final bool isDark;

  const _HealthFuelLogoPainter({
    required this.primary,
    required this.secondary,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final w = size.width;
    final h = size.height;

    // Deep obsidian-emerald badge matching Health Fuel brand icon
    final bgPaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0.0, -0.25),
        radius: 1.05,
        colors: [
          Color(0xFF0E2418),
          Color(0xFF07130C),
          Color(0xFF040906),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, bgPaint);

    // Subtle warm-green glow behind mark
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.05, -0.05),
          radius: 0.72,
          colors: [
            const Color(0x2299F224),
            const Color(0x00000000),
          ],
        ).createShader(rect),
    );

    // Left vibrant lime-to-emerald curved leaf
    final leaf = Path()
      ..moveTo(w * 0.41, h * 0.80)
      ..cubicTo(w * 0.16, h * 0.68, w * 0.17, h * 0.34, w * 0.50, h * 0.25)
      ..cubicTo(w * 0.46, h * 0.45, w * 0.39, h * 0.60, w * 0.41, h * 0.80)
      ..close();
    canvas.drawPath(
      leaf,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFC8FF00),
            Color(0xFF56E01C),
            Color(0xFF0A9E34),
          ],
        ).createShader(rect),
    );

    // Inner leaf vein cutout matching logo silhouette
    final vein = Path()
      ..moveTo(w * 0.36, h * 0.74)
      ..quadraticBezierTo(w * 0.31, h * 0.53, w * 0.44, h * 0.35);
    canvas.drawPath(
      vein,
      Paint()
        ..color = const Color(0xFF07130C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.048
        ..strokeCap = StrokeCap.round,
    );

    // Right yellow-to-orange flame with inner negative hook
    final flameOuter = Path()
      ..moveTo(w * 0.43, h * 0.80)
      ..cubicTo(w * 0.62, h * 0.79, w * 0.84, h * 0.66, w * 0.82, h * 0.42)
      ..cubicTo(w * 0.80, h * 0.33, w * 0.75, h * 0.28, w * 0.72, h * 0.26)
      ..quadraticBezierTo(w * 0.71, h * 0.36, w * 0.66, h * 0.40)
      ..cubicTo(w * 0.69, h * 0.27, w * 0.63, h * 0.14, w * 0.54, h * 0.10)
      ..cubicTo(w * 0.57, h * 0.27, w * 0.45, h * 0.37, w * 0.41, h * 0.53)
      ..quadraticBezierTo(w * 0.49, h * 0.42, w * 0.58, h * 0.41)
      ..cubicTo(w * 0.67, h * 0.44, w * 0.69, h * 0.58, w * 0.59, h * 0.67)
      ..quadraticBezierTo(w * 0.51, h * 0.74, w * 0.43, h * 0.80)
      ..close();
    canvas.drawPath(
      flameOuter,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFFFEA00),
            Color(0xFFFF9500),
            Color(0xFFFF3D00),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _HealthFuelLogoPainter oldDelegate) =>
      oldDelegate.primary != primary ||
      oldDelegate.secondary != secondary ||
      oldDelegate.isDark != isDark;
}

class FoodAvatarThumb extends StatelessWidget {
  final String foodGroup;
  final String? imageUrl;
  final double size;

  const FoodAvatarThumb({
    super.key,
    required this.foodGroup,
    this.imageUrl,
    this.size = 46,
  });

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color) = switch (foodGroup) {
      'egg' => (Icons.egg_alt_rounded, const Color(0xFFF59E0B)),
      'chicken' => (Icons.set_meal_rounded, const Color(0xFFEF4444)),
      'fitness' => (Icons.bolt_rounded, const Color(0xFF8B5CF6)),
      'dairy' => (Icons.icecream_rounded, const Color(0xFF06B6D4)),
      'dal' => (Icons.rice_bowl_rounded, const Color(0xFFD97706)),
      'grain' => (Icons.bakery_dining_rounded, const Color(0xFFEAB308)),
      'fruit_veg' => (Icons.eco_rounded, const Color(0xFF10B981)),
      'beverage' => (Icons.local_cafe_rounded, const Color(0xFF3B82F6)),
      'snack_sweet' => (Icons.cookie_rounded, const Color(0xFFEC4899)),
      'restaurant' => (Icons.restaurant_rounded, const Color(0xFFF97316)),
      _ => (Icons.lunch_dining_rounded, const Color(0xFF00BFA5)),
    };

    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withValues(alpha: 0.24), color.withValues(alpha: 0.10)],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Icon(icon, color: color, size: size * 0.54),
    );

    if (imageUrl != null && imageUrl!.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image.network(
          imageUrl!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    }
    return fallback;
  }
}

/// Custom month-calendar picker using only base-release Material icons so
/// Shorebird OTA patches keep exact MaterialIcons font parity.
Future<String?> showVitalDatePickerDialog(
  BuildContext context, {
  required String initialDateIso,
}) async {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final minDate = today.subtract(const Duration(days: 365));
  final parsed = DateTime.tryParse(initialDateIso) ?? today;
  var cursorMonth = DateTime(
    parsed.isAfter(today) ? today.year : parsed.year,
    parsed.isAfter(today) ? today.month : parsed.month,
    1,
  );
  final selectedDay = DateTime(parsed.year, parsed.month, parsed.day);
  const monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  const weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  String toIso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final cs = Theme.of(ctx).colorScheme;
        final daysInMonth = DateUtils.getDaysInMonth(cursorMonth.year, cursorMonth.month);
        final leadingBlanks = cursorMonth.weekday - 1;
        final canPrev = DateTime(cursorMonth.year, cursorMonth.month, 1)
            .isAfter(DateTime(minDate.year, minDate.month, 1));
        final canNext = DateTime(cursorMonth.year, cursorMonth.month, 1)
            .isBefore(DateTime(today.year, today.month, 1));

        return AlertDialog(
          title: Row(
            children: [
              IconButton(
                onPressed: canPrev
                    ? () => setDialogState(() {
                          cursorMonth = DateTime(cursorMonth.year, cursorMonth.month - 1, 1);
                        })
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  '${monthNames[cursorMonth.month - 1]} ${cursorMonth.year}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                onPressed: canNext
                    ? () => setDialogState(() {
                          cursorMonth = DateTime(cursorMonth.year, cursorMonth.month + 1, 1);
                        })
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          content: SizedBox(
            width: 310,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: weekdays
                      .map(
                        (w) => Expanded(
                          child: Center(
                            child: Text(
                              w,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 8),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                    mainAxisSpacing: 4,
                    crossAxisSpacing: 4,
                  ),
                  itemCount: leadingBlanks + daysInMonth,
                  itemBuilder: (_, idx) {
                    if (idx < leadingBlanks) return const SizedBox.shrink();
                    final dayNum = idx - leadingBlanks + 1;
                    final d = DateTime(cursorMonth.year, cursorMonth.month, dayNum);
                    final disabled = d.isAfter(today) || d.isBefore(minDate);
                    final isSelected = d == selectedDay;
                    final isToday = d == today;

                    return InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: disabled ? null : () => Navigator.pop(ctx, toIso(d)),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isSelected
                              ? cs.primary
                              : (isToday
                                  ? cs.primaryContainer.withValues(alpha: 0.6)
                                  : null),
                        ),
                        child: Text(
                          '$dayNum',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: isSelected || isToday ? FontWeight.w800 : FontWeight.w500,
                            color: disabled
                                ? cs.onSurfaceVariant.withValues(alpha: 0.35)
                                : (isSelected ? cs.onPrimary : cs.onSurface),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, toIso(today)),
              child: const Text('Today'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    ),
  );
}


/// Signature Mensura dark gradient pill/rounded CTA button.
class MensuraPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? leadingIcon;
  final IconData? trailingIcon;
  final double height;
  final double borderRadius;
  final bool pill;

  const MensuraPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.trailingIcon,
    this.height = 54,
    this.borderRadius = 16,
    this.pill = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final radius = pill ? 59.0 : borderRadius;
    final disabled = onPressed == null;
    final isMensura =
        (cs.primary.r - cs.primary.g).abs() < 0.08 &&
        (cs.primary.g - cs.primary.b).abs() < 0.08;

    final grad = isMensura
        ? (isDark
            ? const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFF3F3F3), Color(0xFFDADADA)],
              )
            : MensuraTokens.darkButtonGradient)
        : LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(cs.primary, Colors.white, 0.08)!,
              cs.primary,
            ],
          );

    final fg = isMensura
        ? (isDark ? MensuraTokens.inkDarker : const Color(0xFFEDEDED))
        : cs.onPrimary;

    return Opacity(
      opacity: disabled ? 0.55 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(radius),
          child: Ink(
            height: height,
            decoration: BoxDecoration(
              gradient: grad,
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: isMensura
                    ? (isDark ? const Color(0xFFE0E0E0) : MensuraTokens.pillBorder)
                    : cs.primary,
              ),
              boxShadow: disabled || isDark
                  ? null
                  : const [
                      BoxShadow(
                        color: Color(0x22000000),
                        blurRadius: 14,
                        offset: Offset(0, 6),
                      ),
                    ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (leadingIcon != null) ...[
                    Icon(leadingIcon, size: 20, color: fg),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: fg,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.4,
                      ),
                    ),
                  ),
                  if (trailingIcon != null) ...[
                    const SizedBox(width: 8),
                    Icon(trailingIcon, size: 19, color: fg),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Mensura soft white-to-grey secondary button.
class MensuraSoftButton extends StatelessWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final double height;
  final double borderRadius;

  const MensuraSoftButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.height = 54,
    this.borderRadius = 16,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Opacity(
      opacity: onPressed == null ? 0.5 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(borderRadius),
          child: Ink(
            height: height,
            decoration: BoxDecoration(
              gradient: MensuraTokens.softButtonGradient(isDark),
              borderRadius: BorderRadius.circular(borderRadius),
              border: Border.all(
                color: isDark
                    ? MensuraTokens.borderStrongDark
                    : MensuraTokens.borderStrongLight,
                width: 1.5,
              ),
            ),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

/// Mensura square rounded back button seen on onboarding & profile subviews.
class MensuraBackButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final double size;

  const MensuraBackButton({
    super.key,
    this.onPressed,
    this.size = 48,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: size,
      height: size,
      child: MensuraSoftButton(
        height: size,
        borderRadius: 12,
        onPressed: onPressed ?? () => Navigator.maybePop(context),
        child: Icon(
          Icons.chevron_left,
          size: 24,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Crisp dashed divider used inside Mensura grouped cards & steppers.
class MensuraDashedDivider extends StatelessWidget {
  final Color? color;
  final double height;
  final double dashWidth;
  final double dashSpace;

  const MensuraDashedDivider({
    super.key,
    this.color,
    this.height = 1,
    this.dashWidth = 5,
    this.dashSpace = 4,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lineColor = color ??
        (isDark
            ? MensuraTokens.borderDark
            : MensuraTokens.borderDashedLight);
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _DashedLinePainter(
          color: lineColor,
          dashWidth: dashWidth,
          dashSpace: dashSpace,
        ),
      ),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  final Color color;
  final double dashWidth;
  final double dashSpace;

  const _DashedLinePainter({
    required this.color,
    required this.dashWidth,
    required this.dashSpace,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    double x = 0;
    final y = size.height / 2;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + dashWidth, size.width), y),
        paint,
      );
      x += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter old) =>
      old.color != color ||
      old.dashWidth != dashWidth ||
      old.dashSpace != dashSpace;
}

/// Compact circular progress ring matching Mensura's "Today's Summary" 4-ring card.
class MensuraProgressRing extends StatelessWidget {
  final String label;
  final String centerText;
  final double progress;
  final Color? activeColor;
  final double size;

  const MensuraProgressRing({
    super.key,
    required this.label,
    required this.centerText,
    required this.progress,
    this.activeColor,
    this.size = 56,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final trackColor = isDark
        ? MensuraTokens.borderDark
        : MensuraTokens.borderLight;
    final ringColor = activeColor ?? cs.primary;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _MensuraMiniRingPainter(
              progress: progress.clamp(0.0, 1.0),
              activeColor: ringColor,
              trackColor: trackColor,
            ),
            child: Center(
              child: Text(
                centerText,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface,
                  letterSpacing: -0.3,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: cs.onSurface,
            letterSpacing: -0.2,
          ),
        ),
      ],
    );
  }
}

class _MensuraMiniRingPainter extends CustomPainter {
  final double progress;
  final Color activeColor;
  final Color trackColor;

  const _MensuraMiniRingPainter({
    required this.progress,
    required this.activeColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 5.2;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );

    if (progress > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        Paint()
          ..color = activeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MensuraMiniRingPainter old) =>
      old.progress != progress ||
      old.activeColor != activeColor ||
      old.trackColor != trackColor;
}

/// 7-day bar chart matching Mensura's "Health Insights" Weekly Overview card.
class MensuraWeeklyBarChart extends StatelessWidget {
  final List<({String label, double value, bool isActive})> bars;
  final double height;

  const MensuraWeeklyBarChart({
    super.key,
    required this.bars,
    this.height = 148,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final maxVal = bars.fold<double>(
      1,
      (m, b) => b.value > m ? b.value : m,
    );
    final inactiveBarColor =
        isDark ? const Color(0xFF2B2B2B) : MensuraTokens.borderLight;
    final activeBarColor =
        isDark ? const Color(0xFFE5E5E5) : MensuraTokens.inkBody;

    return SizedBox(
      height: height,
      child: Column(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: bars.map((b) {
                final ratio = (b.value / maxVal).clamp(0.08, 1.0);
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (b.isActive || b.value > 0)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              b.value > 0 ? b.value.round().toString() : '',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: b.isActive
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: b.isActive
                                    ? cs.onSurface
                                    : cs.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        Flexible(
                          child: FractionallySizedBox(
                            heightFactor: b.value <= 0 ? 0.14 : ratio,
                            widthFactor: 1,
                            child: Container(
                              decoration: BoxDecoration(
                                color: b.isActive
                                    ? activeBarColor
                                    : inactiveBarColor,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(6),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          Divider(
            height: 1,
            color: isDark ? MensuraTokens.borderDark : MensuraTokens.borderLight,
          ),
          const SizedBox(height: 6),
          Row(
            children: bars
                .map(
                  (b) => Expanded(
                    child: Text(
                      b.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight:
                            b.isActive ? FontWeight.w700 : FontWeight.w500,
                        color:
                            b.isActive ? cs.onSurface : cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }
}

/// Interactive horizontal ruler picker inspired by Mensura onboarding Step 2 & 3.
class MensuraRulerPicker extends StatelessWidget {
  final double value;
  final double min;
  final double max;
  final double step;
  final String unit;
  final int decimals;
  final ValueChanged<double> onChanged;

  const MensuraRulerPicker({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    this.step = 1,
    required this.unit,
    this.decimals = 0,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final clamped = value.clamp(min, max);
    final display = decimals == 0
        ? '${clamped.round()}$unit'
        : '${clamped.toStringAsFixed(decimals)}$unit';
    final bg = Theme.of(context).scaffoldBackgroundColor;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          display,
          style: TextStyle(
            fontSize: 34,
            fontWeight: FontWeight.w700,
            letterSpacing: -1.2,
            color: cs.onSurface,
          ),
        ),
        const SizedBox(height: 10),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (details) {
            final range = max - min;
            final delta = -details.delta.dx * (range / 280);
            final raw = (clamped + delta).clamp(min, max);
            final snapped = (raw / step).round() * step;
            onChanged(double.parse(snapped.toStringAsFixed(decimals)));
          },
          child: SizedBox(
            height: 76,
            width: double.infinity,
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                CustomPaint(
                  size: const Size(double.infinity, 56),
                  painter: _RulerTicksPainter(
                    value: clamped,
                    min: min,
                    max: max,
                    step: step,
                    tickColor: isDark
                        ? const Color(0xFF555555)
                        : const Color(0xFFD0D0D0),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 56,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [bg, bg.withValues(alpha: 0)],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: 56,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerRight,
                          end: Alignment.centerLeft,
                          colors: [bg, bg.withValues(alpha: 0)],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  bottom: 0,
                  child: Container(
                    width: 3,
                    decoration: BoxDecoration(
                      color: cs.onSurface,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Slider(
          value: clamped,
          min: min,
          max: max,
          divisions: ((max - min) / step).round(),
          onChanged: (v) {
            final snapped = (v / step).round() * step;
            onChanged(double.parse(snapped.toStringAsFixed(decimals)));
          },
        ),
      ],
    );
  }
}

class _RulerTicksPainter extends CustomPainter {
  final double value;
  final double min;
  final double max;
  final double step;
  final Color tickColor;

  const _RulerTicksPainter({
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.tickColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    const pxPerStep = 10.0;
    final currentStep = (value - min) / step;
    final visibleHalfSteps = (size.width / 2 / pxPerStep).ceil() + 2;
    final startStep = math.max(0, (currentStep - visibleHalfSteps).floor());
    final totalSteps = ((max - min) / step).round();
    final endStep = math.min(totalSteps, (currentStep + visibleHalfSteps).ceil());

    final paint = Paint()
      ..color = tickColor
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(0, size.height - 1),
      Offset(size.width, size.height - 1),
      paint..strokeWidth = 1,
    );

    for (var s = startStep; s <= endStep; s++) {
      final dx = centerX + (s - currentStep) * pxPerStep;
      if (dx < 0 || dx > size.width) continue;
      final isMajor = s % 5 == 0;
      final tickH = isMajor ? 36.0 : 20.0;
      canvas.drawLine(
        Offset(dx, size.height - tickH),
        Offset(dx, size.height - 1),
        paint..strokeWidth = isMajor ? 2.0 : 1.3,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RulerTicksPainter old) =>
      old.value != value || old.tickColor != tickColor;
}


/// Elevated Mensura card backed by Material so ListTile/InkWell splashes work cleanly.
class MensuraCard extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? color;
  final Color? borderColor;
  final double borderWidth;
  final bool elevated;

  const MensuraCard({
    super.key,
    required this.child,
    this.radius = 18,
    this.padding,
    this.margin,
    this.color,
    this.borderColor,
    this.borderWidth = 1,
    this.elevated = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = color ?? (isDark ? MensuraTokens.cardDark : MensuraTokens.cardLight);
    final border =
        borderColor ?? (isDark ? MensuraTokens.borderDark : MensuraTokens.borderLight);

    Widget inner = Material(
      color: bg,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: border, width: borderWidth),
      ),
      child: padding != null ? Padding(padding: padding!, child: child) : child,
    );

    if (elevated && !isDark) {
      inner = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: MensuraTokens.cardShadow(false),
        ),
        child: inner,
      );
    }

    if (margin != null) {
      inner = Padding(padding: margin!, child: inner);
    }
    return inner;
  }
}
