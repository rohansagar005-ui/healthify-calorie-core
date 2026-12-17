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
  final void Function(int dayDelta)? onChangeDate;
  final void Function(String dateIso)? onSelectDate;
  final VoidCallback onRefresh;
  final void Function(String mealType)? onAddToMeal;
  final VoidCallback onOpenWorkouts;
  final VoidCallback? onOpenTrackers;
  final Future<void> Function(int deltaMl)? onQuickWater;
  final Future<void> Function(FoodLogEntry entry, double newQty) onUpdateQuantity;
  final Future<void> Function(int entryId) onDeleteEntry;

  const DiaryTab({
    super.key,
    this.userName = '',
    required this.summary,
    this.trackers,
    this.streaks,
    this.gamification,
    this.history = const [],
    required this.workouts,
    required this.loading,
    required this.selectedDate,
    this.onChangeDate,
    this.onSelectDate,
    required this.onRefresh,
    this.onAddToMeal,
    required this.onOpenWorkouts,
    this.onOpenTrackers,
    this.onQuickWater,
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
            const Text('Could not load progress'),
            const SizedBox(height: 8),
            FilledButton(onPressed: onRefresh, child: const Text('Retry')),
          ],
        ),
      );
    }

    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final firstName = userName.trim().isEmpty
        ? ''
        : userName.trim().split(RegExp(r'\s+')).first;

    return RefreshIndicator(
      onRefresh: () async => onRefresh(),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 840;

          final effectiveFoodAllowance =
              data.budgetCalories + data.totalBurnedCalories;
          final calRatio = effectiveFoodAllowance > 0
              ? (data.consumedCalories / effectiveFoodAllowance).clamp(0.0, 1.0)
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

          Widget calorieLine(
            String label,
            String value, {
            Color? valueColor,
            bool bold = false,
          }) {
            return Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: bold ? 12.5 : 11.5,
                      fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                      color: bold ? cs.onSurface : cs.onSurfaceVariant,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: bold ? 13 : 11.5,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                    color: valueColor ?? cs.onSurface,
                  ),
                ),
              ],
            );
          }

          final heroCard = MensuraCard(
            radius: 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          "Today's Summary",
                          style: TextStyle(
                            fontSize: 14,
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
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      MensuraProgressRing(
                        label: 'Food Eaten',
                        centerText: '${data.consumedCalories.round()}',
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
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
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
                      children: [
                        calorieLine(
                          'Base Budget',
                          '${data.budgetCalories} kcal',
                        ),
                        const SizedBox(height: 4),
                        calorieLine(
                          '+ Workout Burn',
                          '+${data.workoutBurnedCalories.round()} kcal',
                          valueColor: isDark
                              ? const Color(0xFF34D399)
                              : const Color(0xFF047857),
                        ),
                        const SizedBox(height: 4),
                        calorieLine(
                          '+ Walking Burn',
                          '+${data.stepsBurnedCalories.round()} kcal',
                          valueColor: isDark
                              ? const Color(0xFF60A5FA)
                              : const Color(0xFF1D4ED8),
                        ),
                        const SizedBox(height: 4),
                        calorieLine(
                          '- Food Eaten',
                          '-${data.consumedCalories.round()} kcal',
                          valueColor: isDark
                              ? const Color(0xFFFBBF24)
                              : const Color(0xFFB45309),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 7),
                          child: MensuraDashedDivider(),
                        ),
                        calorieLine(
                          data.remainingCalories >= 0
                              ? 'Can Spend on Food'
                              : 'Over Food Budget',
                          data.remainingCalories >= 0
                              ? '${data.remainingCalories.round()} / ${effectiveFoodAllowance.round()} kcal'
                              : '${data.remainingCalories.abs().round()} kcal over',
                          valueColor: data.remainingCalories >= 0
                              ? cs.primary
                              : cs.error,
                          bold: true,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: MensuraDashedDivider(),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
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
                      const SizedBox(height: 10),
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

          final loggedMeals = data.meals.where((m) => m.entries.isNotEmpty).toList();
          final mealCards = loggedMeals.map((meal) {
            final overMeal = meal.caloriesConsumed > meal.calorieBudget;
            final style = _mealStyle(meal.mealType, cs);
            return MensuraCard(
              margin: const EdgeInsets.only(bottom: 12),
              radius: 21,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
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
                        child: Icon(style.$1, size: 19, color: style.$2),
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
                    ],
                  ),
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
              ),
            );
          }).toList();

          final workoutCard = MensuraCard(
            margin: const EdgeInsets.only(bottom: 12),
            radius: 21,
            padding: const EdgeInsets.all(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: onOpenWorkouts,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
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
                          size: 19,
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
                              '-${data.totalBurnedCalories.toStringAsFixed(0)} kcal burned (Workouts ${data.workoutBurnedCalories.toStringAsFixed(0)} + Walking ${data.stepsBurnedCalories.toStringAsFixed(0)})',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: cs.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right),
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
            ),
          );

          final g = gamification;
          final gamificationCard =
              g == null ? null : _GamificationForecastCard(snapshot: g);
          final todayIso = DateTime.now().toIso8601String().substring(0, 10);
          final isPastDay = selectedDate != todayIso;

          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
            children: [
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
                          'Viewing $selectedDate',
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
                    if (gamificationCard != null) ...[
                      const SizedBox(width: 14),
                      Expanded(flex: 5, child: gamificationCard),
                    ],
                  ],
                )
              else ...[
                heroCard,
                if (gamificationCard != null) ...[
                  const SizedBox(height: 12),
                  gamificationCard,
                ],
              ],
              const SizedBox(height: 12),
              microsCard,
              if (streaks != null && streaks!.badges.isNotEmpty) ...[
                const SizedBox(height: 12),
                MensuraCard(
                  radius: 18,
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
              if (mealCards.isEmpty)
                MensuraCard(
                  margin: const EdgeInsets.only(bottom: 12),
                  radius: 18,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      Icon(
                        Icons.restaurant_menu_rounded,
                        size: 28,
                        color: cs.onSurfaceVariant,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'No meals logged yet. Tap Scan Your Meal below to log food.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                )
              else
                ...mealCards,
              workoutCard,
            ],
          );
        },
      ),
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

    return MensuraCard(
      radius: 18,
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
