import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../services/api_client.dart';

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
    const stroke = 12.0;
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

/// Interactive HealthifyMe food portion, macro & micronutrient calculator sheet.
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

Future<void> showConnectionSettingsDialog(
  BuildContext context,
  ApiClient api, {
  VoidCallback? onUpdated,
}) async {
  var offline = api.useLocalEngine;
  final urlCtrl = TextEditingController(text: api.baseUrl);
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('Backend Mode & Server URL'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!kIsWeb)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('On-Device Offline Mode (\$0 Free)'),
                subtitle: const Text('Runs 16,810 foods & 2,292 workouts directly on your phone with zero cloud cost.'),
                value: offline,
                onChanged: (v) => setState(() => offline = v),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: urlCtrl,
              enabled: kIsWeb || !offline,
              decoration: const InputDecoration(
                labelText: 'Remote Backend URL',
                hintText: 'http://192.168.1.10:4000',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              await api.setConnectionMode(offline: offline, serverUrl: urlCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
  urlCtrl.dispose();
  if (saved == true) onUpdated?.call();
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
