import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../services/api_client.dart';

class OnboardingScreen extends StatefulWidget {
  final ApiClient api;
  final UserProfile user;
  final void Function(UserProfile updated) onCompleted;
  final VoidCallback onLogout;

  const OnboardingScreen({
    super.key,
    required this.api,
    required this.user,
    required this.onCompleted,
    required this.onLogout,
  });

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  int _step = 0;
  bool _saving = false;
  String? _error;

  late String _goalType;
  late String _gender;
  late String _activityLevel;
  late final TextEditingController _ageCtrl;
  late final TextEditingController _heightCtrl;
  late final TextEditingController _weightCtrl;
  late final TextEditingController _targetWeightCtrl;
  late final TextEditingController _waterGoalCtrl;
  late final TextEditingController _stepsGoalCtrl;

  @override
  void initState() {
    super.initState();
    _goalType = widget.user.goalType;
    _gender = widget.user.gender;
    _activityLevel = widget.user.activityLevel;
    _ageCtrl = TextEditingController(text: widget.user.age.toString());
    _heightCtrl = TextEditingController(text: widget.user.heightCm.toStringAsFixed(0));
    _weightCtrl = TextEditingController(text: widget.user.weightKg.toStringAsFixed(1));
    _targetWeightCtrl = TextEditingController(text: widget.user.targetWeightKg.toStringAsFixed(1));
    _waterGoalCtrl = TextEditingController(text: widget.user.waterGoalMl.toString());
    _stepsGoalCtrl = TextEditingController(text: widget.user.stepsGoal.toString());
  }

  @override
  void dispose() {
    _ageCtrl.dispose();
    _heightCtrl.dispose();
    _weightCtrl.dispose();
    _targetWeightCtrl.dispose();
    _waterGoalCtrl.dispose();
    _stepsGoalCtrl.dispose();
    super.dispose();
  }

  int _previewCalories() {
    final age = int.tryParse(_ageCtrl.text) ?? 28;
    final h = double.tryParse(_heightCtrl.text) ?? 170;
    final w = double.tryParse(_weightCtrl.text) ?? 70;
    final offset = _gender == 'female' ? -161.0 : 5.0;
    final bmr = (10 * w + 6.25 * h - 5 * age + offset).round();
    final mult = switch (_activityLevel) {
      'sedentary' => 1.2,
      'light' => 1.375,
      'moderate' => 1.55,
      'active' => 1.725,
      _ => 1.9,
    };
    final delta = switch (_goalType) {
      'lose' => -500,
      'mild_lose' => -250,
      'gain' => 300,
      _ => 0,
    };
    final cal = (bmr * mult).round() + delta;
    return cal < 1200 ? 1200 : cal;
  }

  Future<void> _finish() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final updated = await widget.api.updateProfile(
        name: widget.user.name,
        gender: _gender,
        age: int.tryParse(_ageCtrl.text) ?? widget.user.age,
        heightCm: double.tryParse(_heightCtrl.text) ?? widget.user.heightCm,
        weightKg: double.tryParse(_weightCtrl.text) ?? widget.user.weightKg,
        targetWeightKg: double.tryParse(_targetWeightCtrl.text) ?? widget.user.targetWeightKg,
        activityLevel: _activityLevel,
        goalType: _goalType,
        waterGoalMl: int.tryParse(_waterGoalCtrl.text) ?? widget.user.waterGoalMl,
        stepsGoal: int.tryParse(_stepsGoalCtrl.text) ?? widget.user.stepsGoal,
      );
      widget.onCompleted(updated);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final previewCal = _previewCalories();

    return Scaffold(
      appBar: AppBar(
        title: Text('Welcome, ${widget.user.name}'),
        actions: [
          TextButton(
            onPressed: () async {
              await widget.api.logout();
              widget.onLogout();
            },
            child: const Text('Switch Account'),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text('Step ${_step + 1} of 3 · Personalize Your Plan', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(value: (_step + 1) / 3, minHeight: 8),
              ),
              const SizedBox(height: 18),
              if (_error != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(12)),
                  child: Text(_error!, style: TextStyle(color: cs.onErrorContainer)),
                ),
                const SizedBox(height: 12),
              ],
              if (_step == 0) _buildGoalStep(cs),
              if (_step == 1) _buildBodyStep(),
              if (_step == 2) _buildActivityStep(cs, previewCal),
              const SizedBox(height: 20),
              Row(
                children: [
                  if (_step > 0) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving ? null : () => setState(() => _step--),
                        child: const Text('Back'),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: _saving
                          ? null
                          : () {
                              if (_step < 2) {
                                setState(() => _step++);
                              } else {
                                _finish();
                              }
                            },
                      child: Text(_step < 2 ? 'Next' : (_saving ? 'Saving Plan...' : 'Start My Plan ($previewCal kcal/day)')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGoalStep(ColorScheme cs) {
    const goals = [
      ('lose', 'Lose Weight', '500 kcal daily deficit for steady fat loss', Icons.trending_down_rounded),
      ('mild_lose', 'Mild Weight Loss', '250 kcal gentle deficit with higher energy', Icons.speed_rounded),
      ('maintain', 'Maintain Weight', 'Stay balanced at your maintenance TDEE', Icons.balance_rounded),
      ('gain', 'Gain Muscle & Weight', '+300 kcal lean surplus for strength gains', Icons.fitness_center_rounded),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('What is your primary goal?', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text('We use this to calculate your exact daily calorie & macro target.', style: TextStyle(color: cs.onSurfaceVariant)),
        const SizedBox(height: 16),
        ...goals.map((g) {
          final selected = _goalType == g.$1;
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            color: selected ? cs.primaryContainer.withValues(alpha: 0.45) : null,
            child: ListTile(
              onTap: () => setState(() => _goalType = g.$1),
              leading: CircleAvatar(
                backgroundColor: selected ? cs.primary : cs.surfaceContainerHighest,
                foregroundColor: selected ? cs.onPrimary : cs.onSurfaceVariant,
                child: Icon(g.$4),
              ),
              title: Text(g.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(g.$3),
              trailing: selected ? Icon(Icons.check_circle, color: cs.primary) : const Icon(Icons.circle_outlined),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildBodyStep() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Body Measurements & Target', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _gender,
                    decoration: const InputDecoration(labelText: 'Gender'),
                    items: const [
                      DropdownMenuItem(value: 'male', child: Text('Male')),
                      DropdownMenuItem(value: 'female', child: Text('Female')),
                    ],
                    onChanged: (v) => setState(() => _gender = v ?? 'male'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _ageCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: 'Age (years)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _heightCtrl,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Height (cm)', suffixText: 'cm'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _weightCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: 'Current Weight', suffixText: 'kg'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _targetWeightCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: 'Goal Weight', suffixText: 'kg'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActivityStep(ColorScheme cs, int previewCal) {
    final proteinG = ((previewCal * 0.2) / 4).round();
    final carbsG = ((previewCal * 0.5) / 4).round();
    final fatsG = ((previewCal * 0.3) / 9).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Activity & Daily Targets', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _activityLevel,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Activity Level'),
                  items: const [
                    DropdownMenuItem(value: 'sedentary', child: Text('Sedentary (desk job, minimal exercise)', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'light', child: Text('Light (1–3 workouts/week)', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'moderate', child: Text('Moderate (3–5 workouts/week)', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'active', child: Text('Active (6–7 workouts/week)', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'very_active', child: Text('Very Active (athlete / physical job)', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() => _activityLevel = v ?? 'moderate'),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _waterGoalCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Water Goal', suffixText: 'ml'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _stepsGoalCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Steps Goal', suffixText: 'steps'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          color: cs.primaryContainer.withValues(alpha: 0.4),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Your Recommended Daily Target', style: TextStyle(fontWeight: FontWeight.w700, color: cs.primary)),
                const SizedBox(height: 6),
                Text('$previewCal kcal / day', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text('Protein ${proteinG}g · Carbs ${carbsG}g · Fats ${fatsG}g · Target Weight ${_targetWeightCtrl.text} kg'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
