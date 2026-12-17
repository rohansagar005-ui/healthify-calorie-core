import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/gamification_engine.dart';
import '../theme/app_theme.dart';
import '../widgets/calorie_widgets.dart';

class ProfileTab extends StatefulWidget {
  final ApiClient api;
  final UserProfile user;
  final ThemeController themeController;
  final List<HistoryDay> history;
  final GamificationSnapshot? gamification;
  final Future<void> Function()? onRefresh;
  final void Function(String dateIso, {bool openFoods})? onSelectHistoryDate;
  final void Function(UserProfile updated) onProfileUpdated;
  final VoidCallback onLoggedOut;

  const ProfileTab({
    super.key,
    required this.api,
    required this.user,
    required this.themeController,
    required this.history,
    this.gamification,
    this.onRefresh,
    this.onSelectHistoryDate,
    required this.onProfileUpdated,
    required this.onLoggedOut,
  });

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _ageCtrl;
  late final TextEditingController _heightCtrl;
  late final TextEditingController _weightCtrl;
  late final TextEditingController _targetWeightCtrl;
  late final TextEditingController _waterGoalCtrl;
  late final TextEditingController _stepsGoalCtrl;
  late final TextEditingController _sleepGoalCtrl;
  late final TextEditingController _customCalCtrl;
  late String _gender;
  late String _activity;
  late String _goal;
  bool _useCustomCal = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.user.name);
    _ageCtrl = TextEditingController(text: widget.user.age.toString());
    _heightCtrl = TextEditingController(
      text: widget.user.heightCm.toStringAsFixed(0),
    );
    _weightCtrl = TextEditingController(
      text: widget.user.weightKg.toStringAsFixed(1),
    );
    _targetWeightCtrl = TextEditingController(
      text: widget.user.targetWeightKg.toStringAsFixed(1),
    );
    _waterGoalCtrl = TextEditingController(
      text: widget.user.waterGoalMl.toString(),
    );
    _stepsGoalCtrl = TextEditingController(
      text: widget.user.stepsGoal.toString(),
    );
    _sleepGoalCtrl = TextEditingController(
      text: widget.user.sleepGoalHours.toStringAsFixed(1),
    );
    _customCalCtrl = TextEditingController(
      text: widget.user.dailyCalorieBudget.toString(),
    );
    _gender = widget.user.gender;
    _activity = widget.user.activityLevel;
    _goal = widget.user.goalType;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _ageCtrl.dispose();
    _heightCtrl.dispose();
    _weightCtrl.dispose();
    _targetWeightCtrl.dispose();
    _waterGoalCtrl.dispose();
    _stepsGoalCtrl.dispose();
    _sleepGoalCtrl.dispose();
    _customCalCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final updated = await widget.api.updateProfile(
        name: _nameCtrl.text.trim(),
        gender: _gender,
        age: int.tryParse(_ageCtrl.text) ?? widget.user.age,
        heightCm: double.tryParse(_heightCtrl.text) ?? widget.user.heightCm,
        weightKg: double.tryParse(_weightCtrl.text) ?? widget.user.weightKg,
        targetWeightKg:
            double.tryParse(_targetWeightCtrl.text) ?? widget.user.targetWeightKg,
        activityLevel: _activity,
        goalType: _goal,
        waterGoalMl:
            int.tryParse(_waterGoalCtrl.text) ?? widget.user.waterGoalMl,
        stepsGoal: int.tryParse(_stepsGoalCtrl.text) ?? widget.user.stepsGoal,
        sleepGoalHours:
            double.tryParse(_sleepGoalCtrl.text) ?? widget.user.sleepGoalHours,
        customCalorieBudget:
            _useCustomCal ? int.tryParse(_customCalCtrl.text) : null,
      );
      widget.onProfileUpdated(updated);
      _customCalCtrl.text = updated.dailyCalorieBudget.toString();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile & goals updated')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickAnyPastDate() async {
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    final iso = await showVitalDatePickerDialog(
      context,
      initialDateIso: yesterday.toIso8601String().substring(0, 10),
    );
    if (iso == null) return;
    widget.onSelectHistoryDate?.call(iso);
  }

  void _showPrivacyPolicyDialog() {
    final cs = Theme.of(context).colorScheme;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Health Fuel Privacy Policy'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Health Fuel collects your profile metrics, meal/workout/tracker logs, and optional progress photos solely to calculate nutrition targets and sync your personal journal.',
                style: TextStyle(fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 10),
              const Text(
                'We do not sell personal or health data to advertisers or third parties. You can permanently delete your account and all synced data at any time.',
                style: TextStyle(fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 12),
              Text(
                'Full policy: ${ApiClient.cloudBackendUrl}/privacy\nDeletion help: ${ApiClient.cloudBackendUrl}/account-deletion',
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDeleteAccount() async {
    final cs = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Account & Data?'),
        content: const Text(
          'This permanently erases your profile, food logs, workout history, water/sleep/weight/fasting trackers, and saved progress photos. This action cannot be undone.',
          style: TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: cs.error,
              foregroundColor: cs.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete Permanently'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await widget.api.deleteAccount();
      widget.onLoggedOut();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete account: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  List<({String label, double value, bool isActive})> _buildWeeklyBars() {
    const weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final byDate = {for (final h in widget.history) h.diaryDate: h.calories};
    return List.generate(7, (idx) {
      final d = today.subtract(Duration(days: 6 - idx));
      final iso =
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      return (
        label: weekdays[d.weekday - 1],
        value: byDate[iso] ?? 0,
        isActive: idx == 6,
      );
    });
  }

  (double proteinPct, double carbsPct, double fatsPct) _computeMacroTrends(
    UserProfile u,
  ) {
    final active = widget.history.where((h) => h.calories > 0).toList();
    if (active.isEmpty) return (0.0, 0.0, 0.0);
    final avgP = active.fold<double>(0, (s, h) => s + h.protein) / active.length;
    final avgC = active.fold<double>(0, (s, h) => s + h.carbs) / active.length;
    final avgF = active.fold<double>(0, (s, h) => s + h.fats) / active.length;
    final pPct = u.proteinBudgetG > 0 ? (avgP / u.proteinBudgetG).clamp(0.0, 1.0) : 0.0;
    final cPct = u.carbsBudgetG > 0 ? (avgC / u.carbsBudgetG).clamp(0.0, 1.0) : 0.0;
    final fPct = u.fatsBudgetG > 0 ? (avgF / u.fatsBudgetG).clamp(0.0, 1.0) : 0.0;
    return (pPct, cPct, fPct);
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tc = widget.themeController;
    final g = widget.gamification;
    final weeklyBars = _buildWeeklyBars();
    final trends = _computeMacroTrends(u);

    Widget sectionLabel(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 8, left: 2),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: cs.onSurfaceVariant,
              letterSpacing: -0.2,
            ),
          ),
        );

    return RefreshIndicator(
      onRefresh: () async {
        if (widget.onRefresh != null) {
          await widget.onRefresh!();
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 108),
      children: [
        // Mensura Centered Avatar Header
        Column(
          children: [
            Container(
              width: 84,
              height: 84,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: cs.surface,
                border: Border.all(
                  color: isDark
                      ? MensuraTokens.borderDark
                      : MensuraTokens.borderLight,
                  width: 1.5,
                ),
                boxShadow: MensuraTokens.cardShadow(isDark),
              ),
              child: CircleAvatar(
                backgroundColor: isDark
                    ? MensuraTokens.surfaceMutedDark
                    : MensuraTokens.surfaceMutedLight,
                child: Text(
                  u.name.isNotEmpty ? u.name[0].toUpperCase() : 'V',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: cs.primary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              u.name,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.4,
              ),
            ),
            if ((u.email ?? u.phone ?? '').isNotEmpty)
              Text(
                u.email ?? u.phone ?? '',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            const SizedBox(height: 16),
            Container(
              decoration: MensuraTokens.cardDecoration(context, radius: 14),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Expanded(child: _StatBox('BMR', '${u.bmr.round()} kcal')),
                  Expanded(child: _StatBox('TDEE', '${u.tdee.round()} kcal')),
                  Expanded(child: _StatBox('Budget', '${u.dailyCalorieBudget} kcal')),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),

        // Mensura Health Insights Card (Weekly Bar Chart + Nutrition Trend)
        sectionLabel('Health Insights'),
        Container(
          decoration: MensuraTokens.cardDecoration(context, radius: 16),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      "This week's Overview",
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: isDark
                            ? MensuraTokens.borderDark
                            : MensuraTokens.borderLight,
                      ),
                    ),
                    child: Text(
                      'Weekly',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              MensuraWeeklyBarChart(bars: weeklyBars, height: 136),
              const SizedBox(height: 16),
              const MensuraDashedDivider(),
              const SizedBox(height: 14),
              const Text(
                'Nutrition Trend',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 12),
              _TrendProgressRow(
                title: 'Protein intake Trend',
                subtitle: 'Target ${u.proteinBudgetG.round()}g daily protein goal',
                ratio: trends.$1,
              ),
              const SizedBox(height: 10),
              _TrendProgressRow(
                title: 'Carbohydrate Balance',
                subtitle: 'Target ${u.carbsBudgetG.round()}g recommended range',
                ratio: trends.$2,
              ),
              const SizedBox(height: 10),
              _TrendProgressRow(
                title: 'Fat intake',
                subtitle: 'Target ${u.fatsBudgetG.round()}g daily fat range',
                ratio: trends.$3,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Design & Themes
        sectionLabel('App settings'),
        MensuraCard(
          radius: 16,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Design & Themes',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.light,
                    label: Text('Light'),
                    icon: Icon(Icons.light_mode_outlined),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    label: Text('Dark'),
                    icon: Icon(Icons.dark_mode_outlined),
                  ),
                  ButtonSegment(
                    value: ThemeMode.system,
                    label: Text('Auto'),
                    icon: Icon(Icons.brightness_auto),
                  ),
                ],
                selected: {tc.mode},
                onSelectionChanged: (s) => tc.setMode(s.first),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: AppThemePreset.values
                    .map(
                      (preset) => ChoiceChip(
                        avatar: Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: preset.primary,
                            border: Border.all(
                              color: tc.preset == preset
                                  ? cs.onPrimary
                                  : cs.outlineVariant,
                              width: 1.5,
                            ),
                          ),
                        ),
                        checkmarkColor: cs.onPrimary,
                        label: Text(preset.label),
                        selected: tc.preset == preset,
                        onSelected: (_) => tc.setPreset(preset),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Body Metrics & Nutrition Goals (Mensura NutritionGoal style + Quick Presets)
        sectionLabel('Account & Nutrition Goals'),
        MensuraCard(
          radius: 16,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Body Metrics & Daily Goals',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _gender,
                      decoration: const InputDecoration(
                        labelText: 'Gender',
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(value: 'male', child: Text('Male')),
                        DropdownMenuItem(value: 'female', child: Text('Female')),
                      ],
                      onChanged: (v) => setState(() => _gender = v ?? 'male'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _ageCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Age',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _heightCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Height (cm)',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _weightCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Weight (kg)',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _targetWeightCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Target (kg)',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _waterGoalCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Water Goal (ml)',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _stepsGoalCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Steps Goal',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _sleepGoalCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Sleep (hrs)',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _activity,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Activity Level',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'sedentary',
                    child: Text('Sedentary (1.2x)'),
                  ),
                  DropdownMenuItem(
                    value: 'light',
                    child: Text('Light Exercise (1.375x)'),
                  ),
                  DropdownMenuItem(
                    value: 'moderate',
                    child: Text('Moderate Exercise (1.55x)'),
                  ),
                  DropdownMenuItem(
                    value: 'active',
                    child: Text('Active (1.725x)'),
                  ),
                  DropdownMenuItem(
                    value: 'very_active',
                    child: Text('Very Active (1.9x)'),
                  ),
                ],
                onChanged: (v) => setState(() => _activity = v ?? 'moderate'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _goal,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Goal',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'lose',
                    child: Text('Lose Weight (-500 kcal)'),
                  ),
                  DropdownMenuItem(
                    value: 'mild_lose',
                    child: Text('Mild Loss (-250 kcal)'),
                  ),
                  DropdownMenuItem(
                    value: 'maintain',
                    child: Text('Maintain Weight'),
                  ),
                  DropdownMenuItem(
                    value: 'gain',
                    child: Text('Gain Muscle (+300 kcal)'),
                  ),
                ],
                onChanged: (v) => setState(() => _goal = v ?? 'maintain'),
              ),
              const SizedBox(height: 12),
              Text(
                'Quick Presets',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _PresetButton(
                    title: 'Weight Loss',
                    subtitle: '1800 kcal target',
                    selected: _goal == 'lose' && !_useCustomCal,
                    onTap: () => setState(() {
                      _goal = 'lose';
                      _useCustomCal = true;
                      _customCalCtrl.text = '1800';
                    }),
                  ),
                  _PresetButton(
                    title: 'Maintenance',
                    subtitle: '2000 kcal target',
                    selected: _goal == 'maintain' && !_useCustomCal,
                    onTap: () => setState(() {
                      _goal = 'maintain';
                      _useCustomCal = true;
                      _customCalCtrl.text = '2000';
                    }),
                  ),
                  _PresetButton(
                    title: 'Muscle Gain',
                    subtitle: '2200 kcal target',
                    selected: _goal == 'gain' && !_useCustomCal,
                    onTap: () => setState(() {
                      _goal = 'gain';
                      _useCustomCal = true;
                      _customCalCtrl.text = '2200';
                    }),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Override calorie budget manually'),
                value: _useCustomCal,
                onChanged: (v) => setState(() => _useCustomCal = v),
              ),
              if (_useCustomCal)
                TextField(
                  controller: _customCalCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Custom Daily Calories (kcal)',
                    isDense: true,
                  ),
                ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: MensuraPrimaryButton(
                  height: 50,
                  label: _saving ? 'Saving...' : 'Recalculate & Save Goals',
                  onPressed: _saving ? null : _save,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Meal Calorie Split
        MensuraCard(
          radius: 16,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Meal Calorie Split',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < u.mealBudgets.length; i++) ...[
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${u.mealBudgets[i].displayName} (${u.mealBudgets[i].caloriesPercent.toStringAsFixed(0)}%)',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'P ${u.mealBudgets[i].proteinBudget.toStringAsFixed(0)}g · C ${u.mealBudgets[i].carbsBudget.toStringAsFixed(0)}g · F ${u.mealBudgets[i].fatsBudget.toStringAsFixed(0)}g',
                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                  ),
                  trailing: Text(
                    '${u.mealBudgets[i].calories} kcal',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (i < u.mealBudgets.length - 1) const MensuraDashedDivider(),
              ],
            ],
          ),
        ),

        if (g != null) ...[
          const SizedBox(height: 16),
          Container(
            decoration: MensuraTokens.cardDecoration(context, radius: 16),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.monitor_heart_rounded, color: cs.primary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Lv.${g.level} · ${g.rankTitle} (${g.xp} XP)',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      '${g.streakDays}d streak',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: cs.secondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: g.xpIntoLevel / g.xpPerLevel,
                    minHeight: 7,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '1-Week Est: ${g.projection.weeklyChangeKg.toStringAsFixed(2)} kg (→ ${g.projection.projectedWeekWeightKg.toStringAsFixed(1)} kg) · 1-Month Est: ${g.projection.monthlyChangeKg.toStringAsFixed(1)} kg (→ ${g.projection.projectedMonthWeightKg.toStringAsFixed(1)} kg)',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 20),
        sectionLabel('Historical Data'),
        MensuraCard(
          radius: 16,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Recent Intake History',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (widget.onSelectHistoryDate != null)
                    TextButton.icon(
                      onPressed: _pickAnyPastDate,
                      icon: const Icon(Icons.add_circle_outline, size: 16),
                      label: const Text('Pick Past Date'),
                    ),
                ],
              ),
              Text(
                'Tap any day to edit meals, workouts, water or steps for that date.',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              if (widget.history.isEmpty)
                Text(
                  'No recent meals logged yet. Pick any past date above to backfill.',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                )
              else
                for (var i = 0; i < widget.history.length; i++) ...[
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    onTap: widget.onSelectHistoryDate == null
                        ? null
                        : () => widget.onSelectHistoryDate!(
                              widget.history[i].diaryDate,
                            ),
                    title: Text(
                      widget.history[i].diaryDate,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${widget.history[i].entryCount} items · P ${widget.history[i].protein.toStringAsFixed(0)}g · C ${widget.history[i].carbs.toStringAsFixed(0)}g · F ${widget.history[i].fats.toStringAsFixed(0)}g',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${widget.history[i].calories.toStringAsFixed(0)} kcal',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        if (widget.onSelectHistoryDate != null) ...[
                          const SizedBox(width: 4),
                          IconButton(
                            tooltip:
                                'Add food to ${widget.history[i].diaryDate}',
                            icon: Icon(
                              Icons.add_circle,
                              size: 20,
                              color: cs.primary,
                            ),
                            onPressed: () => widget.onSelectHistoryDate!(
                              widget.history[i].diaryDate,
                              openFoods: true,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (i < widget.history.length - 1)
                    const MensuraDashedDivider(),
                ],
            ],
          ),
        ),
        const SizedBox(height: 20),

        sectionLabel('Privacy & Account'),
        MensuraCard(
          radius: 16,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(
            children: [
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: Icon(Icons.lock_outline, color: cs.onSurfaceVariant),
                title: const Text(
                  'Privacy Policy',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'How your health and nutrition data is handled',
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _showPrivacyPolicyDialog,
              ),
              const MensuraDashedDivider(),
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: Icon(Icons.delete_outline, color: cs.error),
                title: Text(
                  'Delete Account & Data',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: cs.error,
                  ),
                ),
                subtitle: Text(
                  'Permanently erase your profile and all synced logs',
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                ),
                trailing: Icon(Icons.chevron_right, color: cs.error),
                onTap: _saving ? null : _confirmDeleteAccount,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Mensura Full-width Sign Out Button
        SizedBox(
          width: double.infinity,
          child: MensuraPrimaryButton(
            height: 54,
            leadingIcon: Icons.logout,
            label: 'Sign Out',
            onPressed: () async {
              await widget.api.logout();
              widget.onLoggedOut();
            },
          ),
        ),
      ],
    ),
    );
  }
}

class _StatBox extends StatelessWidget {
  final String label;
  final String value;
  const _StatBox(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Text(
          value,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: cs.primary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _TrendProgressRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final double ratio;

  const _TrendProgressRow({
    required this.title,
    required this.subtitle,
    required this.ratio,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pct = (ratio * 100).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: ratio.clamp(0.0, 1.0),
                  minHeight: 5,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '$pct%',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _PresetButton extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _PresetButton({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? cs.primaryContainer.withValues(alpha: 0.7)
              : (isDark
                  ? MensuraTokens.surfaceMutedDark
                  : MensuraTokens.surfaceMutedLight),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? cs.primary
                : (isDark
                    ? MensuraTokens.borderDark
                    : MensuraTokens.borderLight),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            Text(
              subtitle,
              style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
