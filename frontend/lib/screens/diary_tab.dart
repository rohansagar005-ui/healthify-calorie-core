import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../widgets/calorie_widgets.dart';

class DiaryTab extends StatelessWidget {
  final DailySummary? summary;
  final TrackerDailyState? trackers;
  final StreakSummary? streaks;
  final List<WorkoutLogEntry> workouts;
  final bool loading;
  final String selectedDate;
  final void Function(int dayDelta) onChangeDate;
  final VoidCallback onRefresh;
  final void Function(String mealType) onAddToMeal;
  final VoidCallback onOpenWorkouts;
  final VoidCallback onOpenTrackers;
  final Future<void> Function(int deltaMl) onQuickWater;
  final Future<void> Function(FoodLogEntry entry, double newQty) onUpdateQuantity;
  final Future<void> Function(int entryId) onDeleteEntry;

  const DiaryTab({
    super.key,
    required this.summary,
    required this.trackers,
    this.streaks,
    required this.workouts,
    required this.loading,
    required this.selectedDate,
    required this.onChangeDate,
    required this.onRefresh,
    required this.onAddToMeal,
    required this.onOpenWorkouts,
    required this.onOpenTrackers,
    required this.onQuickWater,
    required this.onUpdateQuantity,
    required this.onDeleteEntry,
  });

  (IconData, Color) _mealStyle(String mealType, ColorScheme cs) {
    return switch (mealType) {
      'B' => (Icons.wb_sunny_outlined, Colors.amber.shade700),
      'SM' => (Icons.local_cafe_outlined, Colors.orange.shade600),
      'L' => (Icons.restaurant_menu_rounded, cs.primary),
      'S' => (Icons.bakery_dining_outlined, Colors.teal.shade600),
      _ => (Icons.nights_stay_outlined, Colors.indigo.shade400),
    };
  }

  Future<void> _promptEditQty(BuildContext context, FoodLogEntry entry) async {
    final ctrl = TextEditingController(
      text: entry.quantity == entry.quantity.roundToDouble()
          ? entry.quantity.toInt().toString()
          : entry.quantity.toString(),
    );
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit ${entry.foodName}'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: 'Quantity (${entry.measureName})'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final val = double.tryParse(ctrl.text);
              if (val != null && val > 0) Navigator.pop(ctx, val);
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
    if (result != null) {
      await onUpdateQuantity(entry, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading && summary == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final data = summary;
    if (data == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Could not load diary'),
            const SizedBox(height: 8),
            FilledButton(onPressed: onRefresh, child: const Text('Retry')),
          ],
        ),
      );
    }

    final cs = Theme.of(context).colorScheme;
    final t = trackers;

    return RefreshIndicator(
      onRefresh: () async => onRefresh(),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 840;
          final heroCard = Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        cs.primary.withValues(alpha: 0.16),
                        cs.secondary.withValues(alpha: 0.12),
                      ],
                    ),
                  ),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        data.remainingCalories >= 0
                            ? '${data.remainingCalories.round()} kcal remaining'
                            : '${data.remainingCalories.abs().round()} kcal over budget',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: data.remainingCalories >= 0 ? cs.primary : cs.secondary,
                        ),
                      ),
                      Text(
                        'Eaten ${data.consumedCalories.round()} - Burned ${data.totalBurnedCalories.round()} = Net ${data.netCalories.round()} kcal',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CalorieRing(
                            consumed: data.netCalories,
                            budget: data.budgetCalories,
                            size: constraints.maxWidth < 430 ? 114 : 140,
                            subtitle: 'net of ${data.budgetCalories}',
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                MacroBar(label: 'Protein', value: data.consumedProtein, target: data.budgetProteinG, color: cs.primary),
                                const SizedBox(height: 8),
                                MacroBar(label: 'Carbs', value: data.consumedCarbs, target: data.budgetCarbsG, color: const Color(0xFF3E7CB1)),
                                const SizedBox(height: 8),
                                MacroBar(label: 'Fats', value: data.consumedFats, target: data.budgetFatsG, color: cs.secondary),
                                const SizedBox(height: 8),
                                MacroBar(label: 'Fibre', value: data.consumedFibre, target: data.budgetFibreG, color: const Color(0xFF7B61FF)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      PfcfBadgesRow(pfcf: data.pfcf),
                    ],
                  ),
                ),
              ],
            ),
          );

          final microsCard = Card(
            child: ExpansionTile(
              initiallyExpanded: isWide,
              shape: const Border(),
              leading: Icon(Icons.biotech_outlined, color: cs.primary),
              title: const Text('Daily Micronutrients', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              subtitle: Text(
                'Ca ${data.consumedMicros.calcium.round()}mg · Fe ${data.consumedMicros.iron.toStringAsFixed(1)}mg · Vit C ${data.consumedMicros.vitaminC.round()}mg · Sugar ${data.consumedMicros.sugar.round()}g',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                overflow: TextOverflow.ellipsis,
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: MicroNutrientsPanel(
                    micros: data.consumedMicros,
                    targets: data.microTargets,
                  ),
                ),
              ],
            ),
          );

          final quickStrip = _QuickTrackerGrid(
            trackers: t,
            burnedTotal: data.totalBurnedCalories,
            isWide: isWide,
            onQuickWater: onQuickWater,
            onOpenTrackers: onOpenTrackers,
            onOpenWorkouts: onOpenWorkouts,
          );

          final mealCards = data.meals.map((meal) {
            final overMeal = meal.caloriesConsumed > meal.calorieBudget;
            final style = _mealStyle(meal.mealType, cs);
            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: style.$2.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(style.$1, size: 20, color: style.$2),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(meal.displayName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                              Text(
                                '${meal.caloriesConsumed.toStringAsFixed(0)} / ${meal.calorieBudget} kcal',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: overMeal ? cs.secondary : cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton.filledTonal(
                          onPressed: () => onAddToMeal(meal.mealType),
                          icon: const Icon(Icons.add),
                          tooltip: 'Add to ${meal.displayName}',
                        ),
                      ],
                    ),
                    if (meal.entries.isNotEmpty) ...[
                      const Divider(height: 16),
                      ...meal.entries.map(
                        (e) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(e.foodName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                          subtitle: Text(
                            '${e.quantity} ${e.measureName} (${(e.quantity * e.measureWeight).toStringAsFixed(0)}g) · P ${e.protein.toStringAsFixed(1)}g · C ${e.carbs.toStringAsFixed(1)}g · F ${e.fats.toStringAsFixed(1)}g',
                            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('${e.calories.toStringAsFixed(0)} kcal', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                              PopupMenuButton<String>(
                                onSelected: (action) {
                                  if (action == 'edit') _promptEditQty(context, e);
                                  if (action == 'delete') onDeleteEntry(e.id);
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(value: 'edit', child: Text('Edit quantity')),
                                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }).toList();

          final workoutCard = Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: cs.secondary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(Icons.fitness_center, size: 20, color: cs.secondary),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Workouts & Activity Burn', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                            Text(
                              '-${data.totalBurnedCalories.toStringAsFixed(0)} kcal burned (Workouts ${data.workoutBurnedCalories.toStringAsFixed(0)} + Steps ${data.stepsBurnedCalories.toStringAsFixed(0)})',
                              style: TextStyle(fontSize: 12, color: cs.secondary, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                      IconButton.filledTonal(
                        onPressed: onOpenWorkouts,
                        icon: const Icon(Icons.arrow_forward),
                        tooltip: 'Open Workouts',
                      ),
                    ],
                  ),
                  if (workouts.isNotEmpty) ...[
                    const Divider(height: 16),
                    ...workouts.map(
                      (w) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(w.workoutName, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('${w.durationMins.toStringAsFixed(0)} mins · ${w.met.toStringAsFixed(1)} MET'),
                        trailing: Text('-${w.caloriesBurned.toStringAsFixed(0)} kcal', style: TextStyle(fontWeight: FontWeight.w700, color: cs.secondary)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _DateHeader(selectedDate: selectedDate, onChangeDate: onChangeDate),
              const SizedBox(height: 12),
              if (isWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: heroCard),
                    const SizedBox(width: 14),
                    Expanded(flex: 5, child: quickStrip),
                  ],
                )
              else ...[
                heroCard,
                const SizedBox(height: 12),
                quickStrip,
              ],
              const SizedBox(height: 12),
              microsCard,
              if (streaks != null && streaks!.badges.isNotEmpty) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.local_fire_department_rounded, color: Colors.deepOrange),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${streaks!.currentStreakDays} Day Streak · ${streaks!.totalLoggedDays} Days Logged',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: streaks!.badges
                              .map(
                                (b) => Chip(
                                  visualDensity: VisualDensity.compact,
                                  avatar: Icon(
                                    b.unlocked ? Icons.verified_rounded : Icons.lock_outline,
                                    size: 16,
                                    color: b.unlocked ? cs.primary : cs.onSurfaceVariant,
                                  ),
                                  label: Text(b.title, style: const TextStyle(fontSize: 11)),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (isWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Column(children: mealCards.take(3).toList())),
                    const SizedBox(width: 14),
                    Expanded(child: Column(children: [...mealCards.skip(3), workoutCard])),
                  ],
                )
              else ...[
                ...mealCards,
                workoutCard,
              ],
            ],
          );
        },
      ),
    );
  }
}

class _QuickTrackerGrid extends StatelessWidget {
  final TrackerDailyState? trackers;
  final double burnedTotal;
  final bool isWide;
  final Future<void> Function(int deltaMl) onQuickWater;
  final VoidCallback onOpenTrackers;
  final VoidCallback onOpenWorkouts;

  const _QuickTrackerGrid({
    required this.trackers,
    required this.burnedTotal,
    required this.isWide,
    required this.onQuickWater,
    required this.onOpenTrackers,
    required this.onOpenWorkouts,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = trackers;
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: isWide ? 1.55 : 1.7,
      children: [
        Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onOpenTrackers,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.water_drop, size: 18, color: Colors.blue.shade500),
                      const SizedBox(width: 6),
                      const Text('Water', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      const Spacer(),
                      InkWell(
                        onTap: () => onQuickWater(250),
                        child: Icon(Icons.add_circle, color: cs.primary, size: 22),
                      ),
                    ],
                  ),
                  Text(
                    t != null ? '${t.waterMl} / ${t.waterGoalMl} ml' : '--',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
        ),
        Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onOpenTrackers,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.directions_walk, size: 18, color: cs.secondary),
                      const SizedBox(width: 6),
                      const Text('Steps', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    ],
                  ),
                  Text(
                    t != null ? '${t.steps} / ${t.stepsGoal}' : '--',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
        ),
        Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onOpenTrackers,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.monitor_weight_outlined, size: 18, color: cs.primary),
                      const SizedBox(width: 6),
                      const Text('Weight', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    ],
                  ),
                  Text(
                    t != null ? '${t.currentWeightKg.toStringAsFixed(1)} kg (BMI ${t.bmi.toStringAsFixed(1)})' : '--',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
        ),
        Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onOpenWorkouts,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.local_fire_department, size: 18, color: cs.secondary),
                      const SizedBox(width: 6),
                      const Text('Burned', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    ],
                  ),
                  Text(
                    '-${burnedTotal.toStringAsFixed(0)} kcal',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: cs.secondary),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DateHeader extends StatelessWidget {
  final String selectedDate;
  final void Function(int delta) onChangeDate;

  const _DateHeader({required this.selectedDate, required this.onChangeDate});

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(onPressed: () => onChangeDate(-1), icon: const Icon(Icons.chevron_left)),
        Flexible(
          child: Text(
            selectedDate == today ? 'Today · $selectedDate' : selectedDate,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        IconButton(onPressed: () => onChangeDate(1), icon: const Icon(Icons.chevron_right)),
      ],
    );
  }
}
