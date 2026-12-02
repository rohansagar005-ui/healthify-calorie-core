import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../theme/app_theme.dart';
import '../widgets/calorie_widgets.dart';

class ProfileTab extends StatefulWidget {
  final ApiClient api;
  final UserProfile user;
  final ThemeController themeController;
  final List<HistoryDay> history;
  final void Function(UserProfile updated) onProfileUpdated;
  final VoidCallback onLoggedOut;

  const ProfileTab({
    super.key,
    required this.api,
    required this.user,
    required this.themeController,
    required this.history,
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
    _heightCtrl = TextEditingController(text: widget.user.heightCm.toStringAsFixed(0));
    _weightCtrl = TextEditingController(text: widget.user.weightKg.toStringAsFixed(1));
    _targetWeightCtrl = TextEditingController(text: widget.user.targetWeightKg.toStringAsFixed(1));
    _waterGoalCtrl = TextEditingController(text: widget.user.waterGoalMl.toString());
    _stepsGoalCtrl = TextEditingController(text: widget.user.stepsGoal.toString());
    _sleepGoalCtrl = TextEditingController(text: widget.user.sleepGoalHours.toStringAsFixed(1));
    _customCalCtrl = TextEditingController(text: widget.user.dailyCalorieBudget.toString());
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
        targetWeightKg: double.tryParse(_targetWeightCtrl.text) ?? widget.user.targetWeightKg,
        activityLevel: _activity,
        goalType: _goal,
        waterGoalMl: int.tryParse(_waterGoalCtrl.text) ?? widget.user.waterGoalMl,
        stepsGoal: int.tryParse(_stepsGoalCtrl.text) ?? widget.user.stepsGoal,
        sleepGoalHours: double.tryParse(_sleepGoalCtrl.text) ?? widget.user.sleepGoalHours,
        customCalorieBudget: _useCustomCal ? int.tryParse(_customCalCtrl.text) : null,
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
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final cs = Theme.of(context).colorScheme;
    final tc = widget.themeController;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: cs.primary.withValues(alpha: 0.16),
                      child: Text(
                        u.name.isNotEmpty ? u.name[0].toUpperCase() : 'H',
                        style: TextStyle(color: cs.primary, fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(u.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                          Text(u.email ?? u.phone ?? '', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await widget.api.logout();
                        widget.onLoggedOut();
                      },
                      icon: const Icon(Icons.logout, size: 16),
                      label: const Text('Logout'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _StatBox('BMR', '${u.bmr.round()} kcal'),
                    _StatBox('TDEE', '${u.tdee.round()} kcal'),
                    _StatBox('Daily Budget', '${u.dailyCalorieBudget} kcal'),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Design & Themes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode_outlined)),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode_outlined)),
                    ButtonSegment(value: ThemeMode.system, label: Text('Auto'), icon: Icon(Icons.brightness_auto)),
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
                          avatar: CircleAvatar(backgroundColor: preset.primary, radius: 9),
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
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Body Metrics & Daily Goals', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Name', isDense: true)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _gender,
                        decoration: const InputDecoration(labelText: 'Gender', isDense: true),
                        items: const [
                          DropdownMenuItem(value: 'male', child: Text('Male')),
                          DropdownMenuItem(value: 'female', child: Text('Female')),
                        ],
                        onChanged: (v) => setState(() => _gender = v ?? 'male'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(controller: _ageCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Age', isDense: true)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextField(controller: _heightCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Height (cm)', isDense: true))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _weightCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Weight (kg)', isDense: true))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _targetWeightCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Target (kg)', isDense: true))),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextField(controller: _waterGoalCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Water Goal (ml)', isDense: true))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _stepsGoalCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Steps Goal', isDense: true))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _sleepGoalCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Sleep (hrs)', isDense: true))),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _activity,
                  decoration: const InputDecoration(labelText: 'Activity Level', isDense: true),
                  items: const [
                    DropdownMenuItem(value: 'sedentary', child: Text('Sedentary (1.2x)')),
                    DropdownMenuItem(value: 'light', child: Text('Light Exercise (1.375x)')),
                    DropdownMenuItem(value: 'moderate', child: Text('Moderate Exercise (1.55x)')),
                    DropdownMenuItem(value: 'active', child: Text('Active (1.725x)')),
                    DropdownMenuItem(value: 'very_active', child: Text('Very Active (1.9x)')),
                  ],
                  onChanged: (v) => setState(() => _activity = v ?? 'moderate'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _goal,
                  decoration: const InputDecoration(labelText: 'Goal', isDense: true),
                  items: const [
                    DropdownMenuItem(value: 'lose', child: Text('Lose Weight (-500 kcal)')),
                    DropdownMenuItem(value: 'mild_lose', child: Text('Mild Loss (-250 kcal)')),
                    DropdownMenuItem(value: 'maintain', child: Text('Maintain Weight')),
                    DropdownMenuItem(value: 'gain', child: Text('Gain Muscle (+300 kcal)')),
                  ],
                  onChanged: (v) => setState(() => _goal = v ?? 'maintain'),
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
                    decoration: const InputDecoration(labelText: 'Custom Daily Calories (kcal)', isDense: true),
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? 'Saving...' : 'Recalculate & Save Goals'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Meal Calorie Split', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                ...u.mealBudgets.map(
                  (m) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${m.displayName} (${m.caloriesPercent.toStringAsFixed(0)}%)'),
                    subtitle: Text('P ${m.proteinBudget.toStringAsFixed(0)}g · C ${m.carbsBudget.toStringAsFixed(0)}g · F ${m.fatsBudget.toStringAsFixed(0)}g'),
                    trailing: Text('${m.calories} kcal', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: Icon(widget.api.useLocalEngine ? Icons.offline_pin_outlined : Icons.dns_outlined, color: cs.primary),
            title: Text(widget.api.useLocalEngine ? 'On-Device Offline Mode (\$0 Free)' : 'Remote Server Mode'),
            subtitle: Text(
              widget.api.useLocalEngine
                  ? 'All 16,810 foods & 2,292 workouts stored locally'
                  : widget.api.baseUrl,
            ),
            trailing: TextButton(
              onPressed: () => showConnectionSettingsDialog(
                context,
                widget.api,
                onUpdated: () => setState(() {}),
              ),
              child: const Text('Change'),
            ),
          ),
        ),
        if (widget.history.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Recent Intake History', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  ...widget.history.map(
                    (h) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(h.diaryDate),
                      subtitle: Text('${h.entryCount} items · P ${h.protein.toStringAsFixed(0)}g · C ${h.carbs.toStringAsFixed(0)}g · F ${h.fats.toStringAsFixed(0)}g'),
                      trailing: Text('${h.calories.toStringAsFixed(0)} kcal', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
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
        Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: cs.primary)),
        Text(label, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
      ],
    );
  }
}
