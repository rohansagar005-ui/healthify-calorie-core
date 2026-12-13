import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../services/gamification_engine.dart';
import '../theme/app_theme.dart';
import '../widgets/calorie_widgets.dart';

class DiaryTab extends StatelessWidget {
  final String userName;
  final DailySummary? summary;
  final TrackerDailyState? trackers;
  final StreakSummary? streaks;
  final GamificationSnapshot? gamification;
  final List<HistoryDay> history;
  final List<WorkoutLogEntry> workouts;
  final bool loading;
  final String selectedDate;
  final void Function(int dayDelta) onChangeDate;
  final void Function(String dateIso)? onSelectDate;
  final VoidCallback onRefresh;
  final void Function(String mealType) onAddToMeal;
  final VoidCallback onOpenWorkouts;
  final VoidCallback onOpenTrackers;
  final Future<void> Function(int deltaMl) onQuickWater;
  final Future<void> Function(FoodLogEntry entry, double newQty) onUpdateQuantity;
  final Future<void> Function(int entryId) onDeleteEntry;

  const DiaryTab({
    super.key,
    this.userName = '',
    required this.summary,
    required this.trackers,
    this.streaks,
    this.gamification,
    this.history = const [],
    required this.workouts,
    required this.loading,
    required this.selectedDate,
    required this.onChangeDate,
    this.onSelectDate,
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
      'B' => (Icons.wb_sunny_outlined, cs.onSurface),
      'SM' => (Icons.local_cafe_outlined, cs.onSurface),
      'L' => (Icons.restaurant_menu_rounded, cs.onSurface),
      'S' => (Icons.bakery_dining_outlined, cs.onSurface),
      _ => (Icons.nights_stay_outlined, cs.onSurface),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final t = trackers;
    final firstName = userName.trim().isEmpty
        ? ''
        : userName.trim().split(RegExp(r'\s+')).first;

    return RefreshIndicator(
      onRefresh: () async => onRefresh(),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 840;

          final calRatio = data.budgetCalories > 0
              ? (data.netCalories / data.budgetCalories).clamp(0.0, 1.0)
              : 0.0;
          final proRatio = data.budgetProteinG > 0
              ? (data.consumedProtein / data.budgetProteinG).clamp(0.0, 1.0)
              : 0.0;
          final carbRatio = data.budgetCarbsG > 0
              ? (data.consumedCarbs / data.budgetCarbsG).clamp(0.0, 1.0)
              : 0.0;
          final fatRatio = data.budgetFatsG > 0
              ? (data.consumedFats / data.budgetFatsG).clamp(0.0, 1.0)
              : 0.0;

          final heroCard = MensuraCard(
            radius: 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          "Today's Summary",
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: data.remainingCalories >= 0
                              ? cs.primaryContainer.withValues(alpha: 0.7)
                              : cs.errorContainer.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          data.remainingCalories >= 0
                              ? '${data.remainingCalories.round()} kcal left'
                              : '${data.remainingCalories.abs().round()} kcal over',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: data.remainingCalories >= 0
                                ? cs.onPrimaryContainer
                                : cs.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      MensuraProgressRing(
                        label: 'Calories',
                        centerText: '${data.netCalories.round()}',
                        progress: calRatio,
                        activeColor: cs.primary,
                      ),
                      MensuraProgressRing(
                        label: 'Protein',
                        centerText: '${data.consumedProtein.round()}g',
                        progress: proRatio,
                        activeColor: cs.primary,
                      ),
                      MensuraProgressRing(
                        label: 'Carbs',
                        centerText: '${data.consumedCarbs.round()}g',
                        progress: carbRatio,
                        activeColor: const Color(0xFF3E7CB1),
                      ),
                      MensuraProgressRing(
                        label: 'Fat',
                        centerText: '${data.consumedFats.round()}g',
                        progress: fatRatio,
                        activeColor: const Color(0xFFD97706),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: MensuraDashedDivider(),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CalorieRing(
                            consumed: data.netCalories,
                            budget: data.budgetCalories,
                            size: constraints.maxWidth < 430 ? 98 : 112,
                            subtitle: 'net of ${data.budgetCalories}',
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                MacroBar(
                                  label: 'Protein',
                                  value: data.consumedProtein,
                                  target: data.budgetProteinG,
                                  color: cs.primary,
                                ),
                                const SizedBox(height: 7),
                                MacroBar(
                                  label: 'Carbs',
                                  value: data.consumedCarbs,
                                  target: data.budgetCarbsG,
                                  color: const Color(0xFF3E7CB1),
                                ),
                                const SizedBox(height: 7),
                                MacroBar(
                                  label: 'Fats',
                                  value: data.consumedFats,
                                  target: data.budgetFatsG,
                                  color: const Color(0xFFD97706),
                                ),
                                const SizedBox(height: 7),
                                MacroBar(
                                  label: 'Fibre',
                                  value: data.consumedFibre,
                                  target: data.budgetFibreG,
                                  color: const Color(0xFF7B61FF),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Eaten ${data.consumedCalories.round()} - Burned ${data.totalBurnedCalories.round()} = Net ${data.netCalories.round()} kcal',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      PfcfBadgesRow(pfcf: data.pfcf),
                    ],
                  ),
                ),
              ],
            ),
          );

          final microsCard = MensuraCard(
            radius: 18,
            child: ExpansionTile(
              initiallyExpanded: isWide,
              shape: const Border(),
              leading: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: isDark
                      ? MensuraTokens.surfaceMutedDark
                      : MensuraTokens.surfaceMutedLight,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(Icons.biotech_outlined, size: 18, color: cs.primary),
              ),
              title: const Text(
                'Daily Micronutrients',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
              ),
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
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              decoration: MensuraTokens.cardDecoration(context, radius: 21),
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: isDark
                              ? MensuraTokens.surfaceMutedDark
                              : MensuraTokens.surfaceMutedLight,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark
                                ? MensuraTokens.borderDark
                                : MensuraTokens.borderLight,
                          ),
                        ),
                        child: Icon(style.$1, size: 20, color: style.$2),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              meal.displayName,
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.3,
                              ),
                            ),
                            Text(
                              '${meal.caloriesConsumed.toStringAsFixed(0)} / ${meal.calorieBudget} kcal',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: overMeal ? cs.error : cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      InkWell(
                        onTap: () => onAddToMeal(meal.mealType),
                        borderRadius: BorderRadius.circular(11),
                        child: Tooltip(
                          message: 'Add to ${meal.displayName}',
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? MensuraTokens.surfaceMutedDark
                                  : MensuraTokens.surfaceMutedLight,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: isDark
                                    ? MensuraTokens.borderDark
                                    : MensuraTokens.borderStrongLight,
                              ),
                            ),
                            child: Icon(Icons.add, size: 19, color: cs.onSurface),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (meal.entries.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const MensuraDashedDivider(),
                    const SizedBox(height: 8),
                    ...meal.entries.map(
                      (e) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    e.foodName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${e.quantity} ${e.measureName} (${(e.quantity * e.measureWeight).toStringAsFixed(0)}g) · C: ${e.carbs.toStringAsFixed(1)}g · P: ${e.protein.toStringAsFixed(1)}g · F: ${e.fats.toStringAsFixed(1)}g',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${e.calories.toStringAsFixed(0)} kcal',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                            PopupMenuButton<String>(
                              padding: EdgeInsets.zero,
                              onSelected: (action) {
                                if (action == 'edit') _promptEditQty(context, e);
                                if (action == 'delete') onDeleteEntry(e.id);
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Edit quantity'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Delete'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          }).toList();

          final workoutCard = MensuraCard(
            margin: const EdgeInsets.only(bottom: 12),
            radius: 21,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: isDark
                            ? MensuraTokens.surfaceMutedDark
                            : MensuraTokens.surfaceMutedLight,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark
                              ? MensuraTokens.borderDark
                              : MensuraTokens.borderLight,
                        ),
                      ),
                      child: Icon(
                        Icons.fitness_center,
                        size: 20,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Workouts & Activity Burn',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.3,
                            ),
                          ),
                          Text(
                            '-${data.totalBurnedCalories.toStringAsFixed(0)} kcal burned (Workouts ${data.workoutBurnedCalories.toStringAsFixed(0)} + Steps ${data.stepsBurnedCalories.toStringAsFixed(0)})',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: cs.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: onOpenWorkouts,
                      icon: const Icon(Icons.chevron_right),
                      tooltip: 'Open Workouts',
                    ),
                  ],
                ),
                if (workouts.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const MensuraDashedDivider(),
                  const SizedBox(height: 6),
                  ...workouts.map(
                    (w) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        w.workoutName,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${w.durationMins.toStringAsFixed(0)} mins · ${w.met.toStringAsFixed(1)} MET',
                      ),
                      trailing: Text(
                        '-${w.caloriesBurned.toStringAsFixed(0)} kcal',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );

          final g = gamification;
          final gamificationCard =
              g == null ? null : _GamificationForecastCard(snapshot: g);
          final todayIso = DateTime.now().toIso8601String().substring(0, 10);
          final isPastDay = selectedDate != todayIso;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 108),
            children: [
              _DateHeader(
                selectedDate: selectedDate,
                onChangeDate: onChangeDate,
                onSelectDate: onSelectDate,
              ),
              const SizedBox(height: 10),
              _QuickWeekStrip(
                selectedDate: selectedDate,
                history: history,
                onSelectDate: (d) {
                  if (onSelectDate != null) {
                    onSelectDate!(d);
                  } else {
                    final diff = DateTime.parse(d)
                        .difference(DateTime.parse(selectedDate))
                        .inDays;
                    if (diff != 0) onChangeDate(diff);
                  }
                },
              ),
              const SizedBox(height: 16),
              Column(
                children: [
                  Text(
                    firstName.isEmpty ? 'Welcome back!' : 'Welcome, $firstName!',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.5,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    "Let's track your meals and hit your goals.",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              if (isPastDay) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.auto_awesome, size: 16, color: cs.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Editing past day ($selectedDate). Tap + on any meal to add missed food.',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () {
                          if (onSelectDate != null) {
                            onSelectDate!(todayIso);
                          } else {
                            final diff = DateTime.parse(todayIso)
                                .difference(DateTime.parse(selectedDate))
                                .inDays;
                            if (diff != 0) onChangeDate(diff);
                          }
                        },
                        child: const Text('Today'),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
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
                const SizedBox(height: 14),
                quickStrip,
              ],
              if (gamificationCard != null) ...[
                const SizedBox(height: 12),
                gamificationCard,
              ],
              const SizedBox(height: 12),
              microsCard,
              if (streaks != null && streaks!.badges.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  decoration: MensuraTokens.cardDecoration(context, radius: 18),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.local_fire_department_rounded,
                            color: Colors.deepOrange,
                            size: 20,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${streaks!.currentStreakDays} Day Streak · ${streaks!.totalLoggedDays} Days Logged',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: streaks!.badges
                            .map(
                              (b) => Chip(
                                visualDensity: VisualDensity.compact,
                                avatar: Icon(
                                  b.unlocked
                                      ? Icons.verified_rounded
                                      : Icons.lock_outline,
                                  size: 16,
                                  color: b.unlocked
                                      ? cs.primary
                                      : cs.onSurfaceVariant,
                                ),
                                label: Text(
                                  b.title,
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Center(
                child: Text(
                  'Food Logged for today',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (isWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Column(children: mealCards.take(3).toList())),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        children: [...mealCards.skip(3), workoutCard],
                      ),
                    ),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final t = trackers;

    Widget tile({
      required IconData icon,
      required Color iconColor,
      required String title,
      required String value,
      required VoidCallback onTap,
      Widget? trailing,
    }) {
      return MensuraCard(
        radius: 18,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: isDark
                            ? MensuraTokens.surfaceMutedDark
                            : MensuraTokens.surfaceMutedLight,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(icon, size: 16, color: iconColor),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ?trailing,
                  ],
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    letterSpacing: -0.3,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: isWide ? 1.55 : 1.72,
      children: [
        tile(
          icon: Icons.water_drop,
          iconColor: Colors.blue.shade500,
          title: 'Water',
          value: t != null ? '${t.waterMl} / ${t.waterGoalMl} ml' : '--',
          onTap: onOpenTrackers,
          trailing: InkWell(
            onTap: () => onQuickWater(250),
            child: Icon(Icons.add_circle, color: cs.primary, size: 22),
          ),
        ),
        tile(
          icon: Icons.directions_walk,
          iconColor: cs.onSurface,
          title: 'Steps',
          value: t != null ? '${t.steps} / ${t.stepsGoal}' : '--',
          onTap: onOpenTrackers,
        ),
        tile(
          icon: Icons.monitor_weight_outlined,
          iconColor: cs.onSurface,
          title: 'Weight',
          value: t != null
              ? '${t.currentWeightKg.toStringAsFixed(1)} kg (BMI ${t.bmi.toStringAsFixed(1)})'
              : '--',
          onTap: onOpenTrackers,
        ),
        tile(
          icon: Icons.local_fire_department,
          iconColor: Colors.deepOrange,
          title: 'Burned',
          value: '-${burnedTotal.toStringAsFixed(0)} kcal',
          onTap: onOpenWorkouts,
        ),
      ],
    );
  }
}

class _DateHeader extends StatelessWidget {
  final String selectedDate;
  final void Function(int delta) onChangeDate;
  final void Function(String dateIso)? onSelectDate;

  const _DateHeader({
    required this.selectedDate,
    required this.onChangeDate,
    this.onSelectDate,
  });

  Future<void> _pickDate(BuildContext context) async {
    final iso = await showVitalDatePickerDialog(
      context,
      initialDateIso: selectedDate,
    );
    if (iso == null) return;
    if (onSelectDate != null) {
      onSelectDate!(iso);
    } else {
      final diff =
          DateTime.parse(iso).difference(DateTime.parse(selectedDate)).inDays;
      if (diff != 0) onChangeDate(diff);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final isToday = selectedDate == today;
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(
          onPressed: () => onChangeDate(-1),
          icon: const Icon(Icons.chevron_left),
        ),
        Flexible(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _pickDate(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      isToday ? 'Today · $selectedDate' : selectedDate,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.3,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.view_week_outlined, size: 16, color: cs.primary),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          onPressed: isToday ? null : () => onChangeDate(1),
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }
}

class _QuickWeekStrip extends StatelessWidget {
  final String selectedDate;
  final List<HistoryDay> history;
  final void Function(String dateIso) onSelectDate;

  const _QuickWeekStrip({
    required this.selectedDate,
    required this.history,
    required this.onSelectDate,
  });

  static const _weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final now = DateTime.now();
    final todayDate = DateTime(now.year, now.month, now.day);
    final loggedDates = {
      for (final h in history)
        if (h.calories > 0) h.diaryDate,
    };

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: List.generate(7, (idx) {
        final d = todayDate.subtract(Duration(days: 6 - idx));
        final iso =
            '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        final selected = iso == selectedDate;
        final hasLog = loggedDates.contains(iso);
        final dayInitial = idx == 6 ? 'Today' : _weekdays[d.weekday - 1];

        return InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => onSelectDate(iso),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                dayInitial,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? cs.onSurface : cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: selected ? MensuraTokens.activeCircleGradient : null,
                  color: selected
                      ? null
                      : (isDark
                          ? const Color(0xFF222222)
                          : const Color(0xFFE4E4E4)),
                  border: selected
                      ? Border.all(
                          color: cs.onSurface.withValues(alpha: 0.25),
                          width: 1.2,
                        )
                      : null,
                ),
                child: Text(
                  '${d.day}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: selected
                        ? Colors.white
                        : (isDark
                            ? const Color(0xFFD4D4D4)
                            : const Color(0xFF525252)),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected
                      ? cs.onSurface
                      : (hasLog
                          ? cs.primary.withValues(alpha: 0.45)
                          : Colors.transparent),
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}

class _GamificationForecastCard extends StatelessWidget {
  final GamificationSnapshot snapshot;

  const _GamificationForecastCard({required this.snapshot});

  String _formatDelta(double kg) {
    if (kg <= -0.02) return '${kg.toStringAsFixed(2)} kg';
    if (kg >= 0.02) return '+${kg.toStringAsFixed(2)} kg';
    return '0.00 kg';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = snapshot.projection;
    final weekStr = _formatDelta(p.weeklyChangeKg);
    final monthStr = p.monthlyChangeKg <= -0.05
        ? '${p.monthlyChangeKg.toStringAsFixed(1)} kg'
        : (p.monthlyChangeKg >= 0.05
            ? '+${p.monthlyChangeKg.toStringAsFixed(1)} kg'
            : '0.0 kg');

    return Container(
      decoration: MensuraTokens.cardDecoration(context, radius: 18),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bolt_rounded, color: cs.primary, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Lv.${snapshot.level} ${snapshot.rankTitle} · ${snapshot.xp} XP',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Chip(
                visualDensity: VisualDensity.compact,
                avatar: Icon(
                  Icons.local_fire_department_rounded,
                  size: 14,
                  color: snapshot.buddyHappy
                      ? Colors.deepOrange
                      : cs.onSurfaceVariant,
                ),
                label: Text(
                  '${snapshot.streakDays}d streak',
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: snapshot.xpIntoLevel / snapshot.xpPerLevel,
              minHeight: 6,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            '${snapshot.xpIntoLevel} / ${snapshot.xpPerLevel} XP to Level ${snapshot.level + 1} · ${snapshot.completedQuestsCount}/${snapshot.dailyQuests.length} Daily Quests',
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark
                  ? MensuraTokens.surfaceMutedDark
                  : MensuraTokens.surfaceMutedLight,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isDark
                    ? MensuraTokens.borderDark
                    : MensuraTokens.borderLight,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.trending_down_rounded,
                      size: 16,
                      color: cs.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Keep Going Forecast (${p.paceLabel})',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'After 1 Week',
                            style: TextStyle(
                              fontSize: 11,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            '$weekStr (${p.projectedWeekWeightKg.toStringAsFixed(1)} kg)',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: cs.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'After 1 Month',
                            style: TextStyle(
                              fontSize: 11,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            '$monthStr (${p.projectedMonthWeightKg.toStringAsFixed(1)} kg)',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: cs.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (p.weeksToGoal != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Est. ${p.weeksToGoal!.toStringAsFixed(1)} weeks to target ${p.targetWeightKg.toStringAsFixed(1)} kg',
                    style: TextStyle(
                      fontSize: 11,
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: snapshot.dailyQuests
                .map(
                  (q) => Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(
                      q.completed ? Icons.check_circle : Icons.circle_outlined,
                      size: 15,
                      color: q.completed ? cs.primary : cs.onSurfaceVariant,
                    ),
                    label: Text(
                      '${q.title} (+${q.xpReward})',
                      style: const TextStyle(fontSize: 11),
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
