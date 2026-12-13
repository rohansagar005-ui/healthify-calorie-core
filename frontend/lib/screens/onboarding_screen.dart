import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../theme/app_theme.dart';
import '../widgets/calorie_widgets.dart';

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
        targetWeightKg:
            double.tryParse(_targetWeightCtrl.text) ?? widget.user.targetWeightKg,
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
        title: Text(
          'Welcome, ${widget.user.name}',
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
        ),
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
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
            children: [
              Text(
                'Complete your profile',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.8,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Set up your profile in three simple steps and start tracking your daily calorie intake with ease.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 22),
              _MensuraStepTrack(currentStep: _step, totalSteps: 3),
              const SizedBox(height: 24),
              if (_error != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(color: cs.onErrorContainer),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (_step == 0) _buildGoalStep(cs),
              if (_step == 1) _buildBodyStep(cs),
              if (_step == 2) _buildActivityStep(cs, previewCal),
              const SizedBox(height: 24),
              Row(
                children: [
                  if (_step > 0) ...[
                    MensuraBackButton(
                      size: 56,
                      onPressed: _saving ? null : () => setState(() => _step--),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: MensuraPrimaryButton(
                      height: 56,
                      label: _step < 2
                          ? 'Next'
                          : (_saving
                              ? 'Saving Plan...'
                              : 'Start My Plan ($previewCal kcal/day)'),
                      trailingIcon: _step < 2 ? Icons.chevron_right : null,
                      onPressed: _saving
                          ? null
                          : () {
                              if (_step < 2) {
                                setState(() => _step++);
                              } else {
                                _finish();
                              }
                            },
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
      (
        'lose',
        'Lose Weight',
        '500 kcal daily deficit for steady fat loss',
        Icons.trending_down_rounded,
      ),
      (
        'mild_lose',
        'Mild Weight Loss',
        '250 kcal gentle deficit with higher energy',
        Icons.speed_rounded,
      ),
      (
        'maintain',
        'Maintain Weight',
        'Stay balanced at your maintenance TDEE',
        Icons.balance_rounded,
      ),
      (
        'gain',
        'Gain Muscle & Weight',
        '+300 kcal lean surplus for strength gains',
        Icons.fitness_center_rounded,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          'What is your primary goal?',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.6,
            color: cs.onSurface,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'We use this to calculate your exact daily calorie & macro target.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 18),
        ...goals.map((g) {
          final selected = _goalType == g.$1;
          final isDark = Theme.of(context).brightness == Brightness.dark;
          return MensuraCard(
            margin: const EdgeInsets.only(bottom: 10),
            radius: 16,
            color: selected
                ? cs.primaryContainer.withValues(alpha: 0.55)
                : null,
            borderColor: selected ? cs.primary : null,
            borderWidth: selected ? 1.5 : 1,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 6,
              ),
              onTap: () => setState(() => _goalType = g.$1),
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: selected
                      ? cs.primary
                      : (isDark
                          ? MensuraTokens.surfaceMutedDark
                          : MensuraTokens.surfaceMutedLight),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  g.$4,
                  size: 20,
                  color: selected ? cs.onPrimary : cs.onSurfaceVariant,
                ),
              ),
              title: Text(
                g.$2,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
              subtitle: Text(
                g.$3,
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
              trailing: Icon(
                selected ? Icons.check_circle : Icons.circle_outlined,
                color: selected ? cs.primary : cs.onSurfaceVariant,
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildBodyStep(ColorScheme cs) {
    final heightVal = double.tryParse(_heightCtrl.text) ?? 170;
    final weightVal = double.tryParse(_weightCtrl.text) ?? 70;

    return Container(
      decoration: MensuraTokens.cardDecoration(context, radius: 18),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Text(
              'Body Measurements & Target',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.6,
                color: cs.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 16),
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
          const SizedBox(height: 16),
          MensuraRulerPicker(
            value: heightVal,
            min: 120,
            max: 220,
            step: 1,
            unit: 'cm',
            onChanged: (v) {
              setState(() {
                _heightCtrl.text = v.round().toString();
              });
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _heightCtrl,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Height (cm)',
              suffixText: 'cm',
            ),
          ),
          const SizedBox(height: 16),
          MensuraRulerPicker(
            value: weightVal,
            min: 35,
            max: 180,
            step: 0.5,
            decimals: 1,
            unit: 'kg',
            onChanged: (v) {
              setState(() {
                _weightCtrl.text = v.toStringAsFixed(1);
              });
            },
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _weightCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Current Weight',
                    suffixText: 'kg',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _targetWeightCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Goal Weight',
                    suffixText: 'kg',
                  ),
                ),
              ),
            ],
          ),
        ],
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
        Container(
          decoration: MensuraTokens.cardDecoration(context, radius: 18),
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Text(
                  'Activity & Daily Targets',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.6,
                    color: cs.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _activityLevel,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Activity Level'),
                items: const [
                  DropdownMenuItem(
                    value: 'sedentary',
                    child: Text(
                      'Sedentary (desk job, minimal exercise)',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'light',
                    child: Text(
                      'Light (1–3 workouts/week)',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'moderate',
                    child: Text(
                      'Moderate (3–5 workouts/week)',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'active',
                    child: Text(
                      'Active (6–7 workouts/week)',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'very_active',
                    child: Text(
                      'Very Active (athlete / physical job)',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                onChanged: (v) =>
                    setState(() => _activityLevel = v ?? 'moderate'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _waterGoalCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Water Goal',
                        suffixText: 'ml',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _stepsGoalCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Steps Goal',
                        suffixText: 'steps',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          decoration: MensuraTokens.cardDecoration(
            context,
            radius: 18,
            color: cs.primaryContainer.withValues(alpha: 0.45),
          ),
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your Recommended Daily Target',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: cs.primary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$previewCal kcal / day',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.9,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Protein ${proteinG}g · Carbs ${carbsG}g · Fats ${fatsG}g · Target Weight ${_targetWeightCtrl.text} kg',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MensuraStepTrack extends StatelessWidget {
  final int currentStep;
  final int totalSteps;

  const _MensuraStepTrack({
    required this.currentStep,
    required this.totalSteps,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final inactiveColor =
        isDark ? const Color(0xFF2E2E2E) : MensuraTokens.borderStrongLight;

    return Row(
      children: [
        for (var i = 0; i < totalSteps; i++) ...[
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: i <= currentStep
                  ? MensuraTokens.activeCircleGradient
                  : null,
              color: i <= currentStep ? null : inactiveColor,
              border: i <= currentStep
                  ? Border.all(color: cs.onSurface.withValues(alpha: 0.2))
                  : null,
            ),
            child: Text(
              '${i + 1}',
              style: TextStyle(
                color: i <= currentStep
                    ? Colors.white
                    : (isDark ? const Color(0xFFB5B5B5) : MensuraTokens.inkBody),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (i < totalSteps - 1)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: MensuraDashedDivider(
                  color: i < currentStep ? cs.onSurface : inactiveColor,
                ),
              ),
            ),
        ],
      ],
    );
  }
}
