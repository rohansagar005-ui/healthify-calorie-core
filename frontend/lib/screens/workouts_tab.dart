import 'dart:async';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../theme/app_theme.dart';
import '../widgets/calorie_widgets.dart';

class WorkoutsTab extends StatefulWidget {
  final ApiClient api;
  final UserProfile user;
  final String selectedDate;
  final List<WorkoutLogEntry> workoutLogs;
  final VoidCallback onWorkoutChanged;
  final Future<void> Function()? onRefresh;
  final VoidCallback? onBackToToday;
  final bool initialShowAddScreen;

  const WorkoutsTab({
    super.key,
    required this.api,
    required this.user,
    required this.selectedDate,
    required this.workoutLogs,
    required this.onWorkoutChanged,
    this.onRefresh,
    this.onBackToToday,
    this.initialShowAddScreen = false,
  });

  @override
  State<WorkoutsTab> createState() => _WorkoutsTabState();
}

class _WorkoutsTabState extends State<WorkoutsTab> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  List<WorkoutItem> _results = [];
  List<WorkoutSplit> _splits = [];
  List<YogaGuideline> _yoga = [];
  String _selectedSplitKey = 'push';
  String _defaultSplitKey = 'push';
  late bool _addingMode;
  bool _showSplits = true;
  String _category = '';
  bool _loading = false;
  bool _loadingSplits = true;

  String get _defaultSplitPrefKey => 'default_workout_split_v1_${widget.user.id}';

  @override
  void initState() {
    super.initState();
    _addingMode = widget.initialShowAddScreen;
    _initSplitsAndPrefs();
    _runSearch('');
    _loadYoga();
  }

  Future<void> _initSplitsAndPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_defaultSplitPrefKey);
      if (saved != null && saved.isNotEmpty && mounted) {
        setState(() {
          _defaultSplitKey = saved;
          _selectedSplitKey = saved;
        });
      }
    } catch (_) {}
    await _loadSplits();
  }

  Future<void> _setDefaultSplit(String key) async {
    setState(() => _defaultSplitKey = key);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_defaultSplitPrefKey, key);
    } catch (_) {}
    if (mounted) {
      final match = _splits.where((s) => s.key == key).toList();
      final title = match.isNotEmpty ? match.first.title : key;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$title set as your default workout split')),
      );
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSplits() async {
    if (mounted) setState(() => _loadingSplits = true);
    try {
      final serverSplits = await widget.api.getWorkoutSplits();
      final merged = _mergeExtendedSplits(serverSplits);
      if (mounted) {
        setState(() {
          _splits = merged;
          if (!merged.any((s) => s.key == _selectedSplitKey) && merged.isNotEmpty) {
            _selectedSplitKey = merged.any((s) => s.key == _defaultSplitKey)
                ? _defaultSplitKey
                : merged.first.key;
          }
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingSplits = false);
    }
  }

  double _estimateSplitKcal(double met, int durationMins) {
    final genderOffset = widget.user.gender.toLowerCase() == 'female' ? -161.0 : 5.0;
    final rmr = 10 * widget.user.weightKg +
        6.25 * widget.user.heightCm -
        5 * widget.user.age +
        genderOffset;
    return (rmr / 24.0) * met * (durationMins / 60.0);
  }

  List<WorkoutSplit> _mergeExtendedSplits(List<WorkoutSplit> serverSplits) {
    if (serverSplits.isEmpty) return serverSplits;
    final existingKeys = {for (final s in serverSplits) s.key};
    final byWorkoutId = <int, SplitExercise>{};
    for (final s in serverSplits) {
      for (final ex in s.exercises) {
        byWorkoutId[ex.workoutId] = ex;
      }
    }

    SplitExercise buildEx({
      required int workoutId,
      required String fallbackName,
      required int sets,
      required int reps,
      required int durationMins,
      required String note,
      required double fallbackMet,
      String? fallbackImg,
      List<String> fallbackSteps = const [],
    }) {
      final base = byWorkoutId[workoutId];
      final met = base?.met ?? fallbackMet;
      final img = base?.imageUrl ?? fallbackImg;
      final steps = (base != null && base.steps.isNotEmpty) ? base.steps : fallbackSteps;
      return SplitExercise(
        workoutId: workoutId,
        name: base?.name ?? fallbackName,
        level: base?.level ?? 'Moderate',
        sets: sets,
        reps: reps,
        durationMins: durationMins,
        note: note,
        met: met,
        estimatedCaloriesBurned: _estimateSplitKcal(met, durationMins),
        imageUrl: img,
        steps: steps,
      );
    }

    WorkoutSplit makeSplit({
      required String key,
      required String title,
      required String subtitle,
      required List<String> targetMuscles,
      required List<SplitExercise> exercises,
    }) {
      return WorkoutSplit(
        key: key,
        title: title,
        subtitle: subtitle,
        targetMuscles: targetMuscles,
        totalDurationMins: exercises.fold(0, (s, e) => s + e.durationMins),
        totalEstimatedCalories:
            exercises.fold(0.0, (s, e) => s + e.estimatedCaloriesBurned),
        exercises: exercises,
      );
    }

    final out = List<WorkoutSplit>.from(serverSplits);

    if (!existingKeys.contains('full_body')) {
      out.add(
        makeSplit(
          key: 'full_body',
          title: 'Full Body',
          subtitle: 'Balanced Compound Strength & Core',
          targetMuscles: const ['Legs', 'Chest', 'Back', 'Shoulders', 'Core'],
          exercises: [
            buildEx(workoutId: 664, fallbackName: 'Squats', sets: 3, reps: 8, durationMins: 12, note: 'Lower body compound', fallbackMet: 6.0, fallbackImg: '/assets/workouts/squats.jpg'),
            buildEx(workoutId: 608, fallbackName: 'Barbell Bench press', sets: 3, reps: 10, durationMins: 12, note: 'Horizontal chest push', fallbackMet: 5.0, fallbackImg: '/assets/workouts/bench_press.jpg'),
            buildEx(workoutId: 2365, fallbackName: 'Lat pulldown', sets: 3, reps: 10, durationMins: 10, note: 'Vertical back pull', fallbackMet: 4.5, fallbackImg: '/assets/workouts/lat_pulldown.jpg'),
            buildEx(workoutId: 632, fallbackName: 'Overhead shoulder press', sets: 3, reps: 10, durationMins: 10, note: 'Overhead shoulder press', fallbackMet: 4.5, fallbackImg: '/assets/workouts/shoulder_press.jpg'),
            buildEx(workoutId: 278, fallbackName: 'Plank tucks', sets: 3, reps: 15, durationMins: 6, note: 'Core finisher', fallbackMet: 4.0, fallbackImg: '/assets/workouts/plank_tucks.jpg'),
          ],
        ),
      );
    }

    if (!existingKeys.contains('arms_core')) {
      out.add(
        makeSplit(
          key: 'arms_core',
          title: 'Arms & Core',
          subtitle: 'Biceps, Triceps, Dips & Abs',
          targetMuscles: const ['Biceps', 'Triceps', 'Abs', 'Obliques'],
          exercises: [
            buildEx(workoutId: 333, fallbackName: 'Bicep curls', sets: 4, reps: 12, durationMins: 10, note: 'Barbell/Dumbbell curls', fallbackMet: 4.0, fallbackImg: '/assets/workouts/bicep_curl.jpg'),
            buildEx(workoutId: 329, fallbackName: 'Triceps extension', sets: 4, reps: 12, durationMins: 10, note: 'Overhead triceps extension', fallbackMet: 4.0, fallbackImg: '/assets/workouts/triceps.jpg'),
            buildEx(workoutId: 120, fallbackName: 'Dips', sets: 3, reps: 10, durationMins: 8, note: 'Bodyweight dips', fallbackMet: 8.0, fallbackImg: '/assets/workouts/triceps.jpg', fallbackSteps: const ['Support yourself on parallel bars with locked arms and chest slightly forward.', 'Lower body until shoulders dip below elbows cleanly.', 'Press back up smoothly to full lockout.']),
            buildEx(workoutId: 14, fallbackName: 'Situps/Crunches', sets: 3, reps: 20, durationMins: 8, note: 'Controlled crunches', fallbackMet: 2.8, fallbackImg: '/assets/workouts/plank_tucks.jpg', fallbackSteps: const ['Lie on mat with knees bent and fingertips lightly behind ears.', 'Curl upper torso up using abs without pulling neck.', 'Lower slowly with control.']),
            buildEx(workoutId: 271, fallbackName: 'Beginner side plank', sets: 3, reps: 12, durationMins: 8, note: 'Oblique side plank hold', fallbackMet: 2.8, fallbackImg: '/assets/workouts/plank_tucks.jpg', fallbackSteps: const ['Stack elbow directly under shoulder and lift hips into a straight line.', 'Brace obliques steadily without letting hips sag.']),
          ],
        ),
      );
    }

    if (!existingKeys.contains('hiit_burn')) {
      out.add(
        makeSplit(
          key: 'hiit_burn',
          title: 'HIIT & Fat Burn',
          subtitle: 'High-Output Conditioning & Cardio',
          targetMuscles: const ['Cardio', 'Full Body', 'Core'],
          exercises: [
            buildEx(workoutId: 57, fallbackName: 'Rope Skipping', sets: 4, reps: 0, durationMins: 10, note: 'High-tempo rope skipping', fallbackMet: 12.3, fallbackImg: '/assets/workouts/cardio_running.jpg', fallbackSteps: const ['Keep elbows tucked near ribs and turn rope from wrists.', 'Bounce lightly on balls of feet with soft knees.']),
            buildEx(workoutId: 123, fallbackName: 'Calisthenics circuit', sets: 4, reps: 15, durationMins: 12, note: 'Push ups, pull ups & jumping jacks', fallbackMet: 8.0, fallbackImg: '/assets/workouts/push_ups.jpg', fallbackSteps: const ['Move cleanly between push ups, jumping jacks, and bodyweight squats.', 'Keep rest brief (30s) between rounds.']),
            buildEx(workoutId: 36, fallbackName: 'Running', sets: 1, reps: 0, durationMins: 15, note: 'Steady aerobic run', fallbackMet: 6.0, fallbackImg: '/assets/workouts/cardio_running.jpg', fallbackSteps: const ['Maintain upright posture, soft midfoot strike, and steady breathing cadence.']),
            buildEx(workoutId: 278, fallbackName: 'Plank tucks', sets: 3, reps: 15, durationMins: 8, note: 'Plank tucks finisher', fallbackMet: 4.0, fallbackImg: '/assets/workouts/plank_tucks.jpg'),
          ],
        ),
      );
    }

    if (!existingKeys.contains('yoga_mobility')) {
      out.add(
        makeSplit(
          key: 'yoga_mobility',
          title: 'Yoga & Mobility',
          subtitle: 'Flexibility, Breath & Core Balance',
          targetMuscles: const ['Mobility', 'Spine', 'Core', 'Recovery'],
          exercises: [
            buildEx(workoutId: 52, fallbackName: 'Surya Namaskar (Yoga)', sets: 3, reps: 6, durationMins: 12, note: 'Surya Namaskar flow', fallbackMet: 3.3, fallbackImg: '/assets/workouts/yoga_flow.jpg', fallbackSteps: const ['Flow smoothly through 12 sun salutation postures coordinated with slow nasal breaths.']),
            buildEx(workoutId: 50, fallbackName: 'Power Yoga', sets: 1, reps: 0, durationMins: 15, note: 'Dynamic Power Yoga', fallbackMet: 4.0, fallbackImg: '/assets/workouts/yoga_flow.jpg', fallbackSteps: const ['Hold warrior, downward dog, and chair poses with steady breath and core engagement.']),
            buildEx(workoutId: 49, fallbackName: 'Hatha Yoga', sets: 1, reps: 0, durationMins: 12, note: 'Restorative Hatha Yoga', fallbackMet: 2.5, fallbackImg: '/assets/workouts/yoga_flow.jpg', fallbackSteps: const ['Focus on deep spinal lengthening, hip openers, and slow diaphragmatic breathing.']),
            buildEx(workoutId: 271, fallbackName: 'Beginner side plank', sets: 2, reps: 10, durationMins: 6, note: 'Side plank balance', fallbackMet: 2.8, fallbackImg: '/assets/workouts/plank_tucks.jpg'),
          ],
        ),
      );
    }

    return out;
  }

  Future<void> _loadYoga() async {
    try {
      final items = await widget.api.getYogaGuidelines();
      if (mounted) setState(() => _yoga = items);
    } catch (_) {}
  }

  Future<void> _runSearch(String q) async {
    setState(() => _loading = true);
    try {
      final items = await widget.api.searchWorkouts(
        query: q.trim(),
        category: _category.isEmpty ? null : _category,
      );
      if (mounted) setState(() => _results = items);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onQueryChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 260), () => _runSearch(v));
  }

  (double met, double kcal) _previewBurn(WorkoutItem w, double mins, double distKm, int reps) {
    final genderOffset = widget.user.gender.toLowerCase() == 'female' ? -161.0 : 5.0;
    final rmr = 10 * widget.user.weightKg + 6.25 * widget.user.heightCm - 5 * widget.user.age + genderOffset;
    var effMins = mins;
    if (effMins <= 0 && w.repsFlag && reps > 0) {
      effMins = (reps * (w.timePerRep > 0 ? w.timePerRep : 3.0)) / 60.0;
    }
    if (effMins <= 0) effMins = 30;
    var met = w.met > 0 ? w.met : (w.level.toLowerCase().contains('vigorous') ? 5.5 : 3.8);
    if (w.distanceFlag && distKm > 0 && effMins > 0 && w.linearCoeff != null) {
      final speed = distKm / (effMins / 60.0);
      final poly = (w.cubicCoeff ?? 0) * math.pow(speed, 3) +
          (w.squareCoeff ?? 0) * math.pow(speed, 2) +
          (w.linearCoeff ?? 0) * speed +
          (w.constant ?? 0);
      if (poly.isFinite && poly >= 1.2 && poly <= 25) met = poly;
    }
    return (met, (rmr / 24.0) * met * (effMins / 60.0));
  }

  Future<void> _openWorkoutSheet(WorkoutItem w) async {
    final minsCtrl = TextEditingController(text: '30');
    final distCtrl = TextEditingController(text: w.distanceFlag ? '3.0' : '0');
    final repsCtrl = TextEditingController(text: w.repsFlag ? '20' : '0');
    bool saving = false;

    final logged = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final mins = double.tryParse(minsCtrl.text) ?? 30;
          final dist = double.tryParse(distCtrl.text) ?? 0;
          final reps = int.tryParse(repsCtrl.text) ?? 0;
          final preview = _previewBurn(w, mins, dist, reps);
          final cs = Theme.of(ctx).colorScheme;

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.api.resolveUrl(w.imageUrl) != null) ...[
                  _buildWorkoutBanner(widget.api.resolveUrl(w.imageUrl)!, cs),
                  const SizedBox(height: 12),
                ],
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(w.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                          Text(
                            '${w.level} · ${w.category} · ${preview.$1.toStringAsFixed(1)} MET',
                            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: cs.secondary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          Text(
                            '-${preview.$2.toStringAsFixed(0)}',
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: cs.secondary),
                          ),
                          Text('kcal', style: TextStyle(fontSize: 11, color: cs.secondary)),
                        ],
                      ),
                    ),
                  ],
                ),
                if (w.steps.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _buildStepsList(w.steps, cs),
                ],
                const SizedBox(height: 14),
                TextField(
                  controller: minsCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Duration (minutes)', isDense: true),
                  onChanged: (_) => setSheetState(() {}),
                ),
                if (w.distanceFlag) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: distCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Distance (km)', isDense: true),
                    onChanged: (_) => setSheetState(() {}),
                  ),
                ],
                if (w.repsFlag) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: repsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Repetitions', isDense: true),
                    onChanged: (_) => setSheetState(() {}),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: saving
                        ? null
                        : () async {
                            setSheetState(() => saving = true);
                            try {
                              await widget.api.logWorkout(
                                diaryDate: widget.selectedDate,
                                workoutId: w.id,
                                durationMins: mins,
                                distanceKm: dist,
                                reps: reps,
                              );
                              if (ctx.mounted) Navigator.pop(ctx, true);
                            } finally {
                              if (ctx.mounted) setSheetState(() => saving = false);
                            }
                          },
                    icon: const Icon(Icons.fitness_center),
                    label: Text(saving ? 'Logging...' : 'Log Workout (-${preview.$2.toStringAsFixed(0)} kcal)'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (logged == true) {
      widget.onWorkoutChanged();
      if (mounted) setState(() => _addingMode = false);
    }
  }

  void _showYogaDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Yoga Practice Guidelines'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: _yoga
                  .map(
                    (g) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.self_improvement),
                      title: Text(g.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(g.description),
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  Widget _buildWorkoutBanner(String resolvedUrl, ColorScheme cs) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: double.infinity,
        color: const Color(0xFF121A16),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: InteractiveViewer(
            minScale: 1,
            maxScale: 3.5,
            child: Image.network(
              resolvedUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Center(
                child: Icon(Icons.fitness_center, size: 42, color: cs.primary),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWorkoutThumb(String? rawUrl, ColorScheme cs, {double width = 88, double height = 50}) {
    final resolved = widget.api.resolveUrl(rawUrl);
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: width,
        height: height,
        color: const Color(0xFF121A16),
        child: resolved != null
            ? Image.network(
                resolved,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Icon(Icons.fitness_center, color: cs.primary, size: 22),
              )
            : Icon(Icons.fitness_center, color: cs.primary, size: 22),
      ),
    );
  }

  Widget _buildStepsList(List<String> steps, ColorScheme cs) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Step-by-Step Form Guide',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: cs.primary),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == steps.length - 1 ? 0 : 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 11,
                    backgroundColor: cs.primary,
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: cs.onPrimary),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      steps[i],
                      style: const TextStyle(fontSize: 12.5, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showSplitExerciseGuide(SplitExercise ex) async {
    final cs = Theme.of(context).colorScheme;
    final resolved = widget.api.resolveUrl(ex.imageUrl);
    bool saving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(ex.name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                '${ex.sets} sets × ${ex.reps > 0 ? '${ex.reps} reps' : '${ex.durationMins} mins'} · ${ex.note} · ${ex.met.toStringAsFixed(1)} MET',
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              if (resolved != null) ...[
                _buildWorkoutBanner(resolved, cs),
                const SizedBox(height: 6),
                Text(
                  'Pinch or zoom illustration for detailed form.',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
              ],
              if (ex.steps.isNotEmpty) ...[
                _buildStepsList(ex.steps, cs),
                const SizedBox(height: 14),
              ],
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: saving
                      ? null
                      : () async {
                          setSheet(() => saving = true);
                          try {
                            await widget.api.logWorkout(
                              diaryDate: widget.selectedDate,
                              workoutId: ex.workoutId,
                              durationMins: ex.durationMins.toDouble(),
                              reps: ex.sets * ex.reps,
                            );
                            widget.onWorkoutChanged();
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) setState(() => _addingMode = false);
                          } finally {
                            if (ctx.mounted) setSheet(() => saving = false);
                          }
                        },
                  icon: const Icon(Icons.fitness_center),
                  label: Text(saving ? 'Logging...' : 'Log Exercise (-${ex.estimatedCaloriesBurned.round()} kcal)'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final totalBurned = widget.workoutLogs.fold<double>(0, (s, e) => s + e.caloriesBurned);

    final activeSplit = _splits.isEmpty
        ? null
        : _splits.firstWhere((s) => s.key == _selectedSplitKey, orElse: () => _splits.first);

    final splitsPane = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: _splits.map((s) {
              final isDefault = s.key == _defaultSplitKey;
              final isSelected = _selectedSplitKey == s.key;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  avatar: isDefault
                      ? Icon(
                          Icons.verified_rounded,
                          size: 15,
                          color: isSelected ? cs.onPrimary : cs.primary,
                        )
                      : null,
                  checkmarkColor: cs.onPrimary,
                  label: Text(s.title),
                  selected: isSelected,
                  onSelected: (_) => setState(() => _selectedSplitKey = s.key),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 10),
        if (_loadingSplits)
          const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
        else if (activeSplit == null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  const Expanded(child: Text('Workout splits are unavailable right now.')),
                  TextButton(onPressed: _loadSplits, child: const Text('Retry')),
                ],
              ),
            ),
          )
        else
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 84),
              children: [
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? MensuraTokens.surfaceMutedDark
                              : MensuraTokens.surfaceMutedLight,
                          border: Border(
                            bottom: BorderSide(
                              color: Theme.of(context).brightness == Brightness.dark
                                  ? MensuraTokens.borderDark
                                  : MensuraTokens.borderLight,
                            ),
                          ),
                        ),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('${activeSplit.title} Split', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                                    if (activeSplit.key == _defaultSplitKey) ...[
                                      const SizedBox(width: 6),
                                      Chip(
                                        visualDensity: VisualDensity.compact,
                                        avatar: Icon(Icons.verified_rounded, size: 14, color: cs.primary),
                                        label: const Text('Default', style: TextStyle(fontSize: 11)),
                                      ),
                                    ],
                                  ],
                                ),
                                Text(activeSplit.subtitle, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                              ],
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                if (activeSplit.key != _defaultSplitKey)
                                  OutlinedButton.icon(
                                    onPressed: () => _setDefaultSplit(activeSplit.key),
                                    icon: const Icon(Icons.verified_rounded, size: 16),
                                    label: const Text('Set Default'),
                                  ),
                                FilledButton.icon(
                                  onPressed: () async {
                                    try {
                                      await widget.api.logWorkoutSplit(
                                        splitKey: activeSplit.key,
                                        diaryDate: widget.selectedDate,
                                      );
                                    } catch (_) {
                                      for (final ex in activeSplit.exercises) {
                                        await widget.api.logWorkout(
                                          diaryDate: widget.selectedDate,
                                          workoutId: ex.workoutId,
                                          durationMins: ex.durationMins.toDouble(),
                                          reps: ex.sets * ex.reps,
                                        );
                                      }
                                    }
                                    widget.onWorkoutChanged();
                                    if (mounted) setState(() => _addingMode = false);
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('Logged full ${activeSplit.title} split (-${activeSplit.totalEstimatedCalories.round()} kcal)')),
                                      );
                                    }
                                  },
                                  icon: const Icon(Icons.playlist_add_check),
                                  label: Text('Log Split (-${activeSplit.totalEstimatedCalories.round()} kcal)'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                Chip(label: Text('${activeSplit.totalDurationMins} mins')),
                                ...activeSplit.targetMuscles.map((m) => Chip(label: Text(m))),
                              ],
                            ),
                            const SizedBox(height: 8),
                            const MensuraDashedDivider(),
                            const SizedBox(height: 4),
                            ...activeSplit.exercises.map(
                              (ex) => InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _showSplitExerciseGuide(ex),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      _buildWorkoutThumb(ex.imageUrl, cs, width: 92, height: 52),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(ex.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${ex.sets} sets × ${ex.reps > 0 ? '${ex.reps} reps' : '${ex.durationMins} mins'} · ${ex.note}',
                                              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              'Tap for step guide →',
                                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: cs.primary),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      FilledButton.tonal(
                                        onPressed: () async {
                                          await widget.api.logWorkout(
                                            diaryDate: widget.selectedDate,
                                            workoutId: ex.workoutId,
                                            durationMins: ex.durationMins.toDouble(),
                                            reps: ex.sets * ex.reps,
                                          );
                                          widget.onWorkoutChanged();
                                          if (mounted) setState(() => _addingMode = false);
                                        },
                                        child: Text('-${ex.estimatedCaloriesBurned.round()} kcal'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );

    final catalogPane = Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                onChanged: _onQueryChanged,
                decoration: const InputDecoration(
                  hintText: 'Search 2,292+ workouts (Running, Yoga, Cycling)...',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
            if (_yoga.isNotEmpty) ...[
              const SizedBox(width: 8),
              IconButton.filledTonal(
                onPressed: _showYogaDialog,
                icon: const Icon(Icons.self_improvement),
                tooltip: 'Yoga Guidelines',
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final c in [('', 'All'), ('Aerobic', 'Aerobic'), ('Anaerobic', 'Anaerobic'), ('Isometric', 'Isometric')])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(c.$2),
                    selected: _category == c.$1,
                    onSelected: (_) {
                      setState(() => _category = c.$1);
                      _runSearch(_searchCtrl.text);
                    },
                  ),
                ),
            ],
          ),
        ),
        if (_loading) const Padding(padding: EdgeInsets.only(top: 6), child: LinearProgressIndicator(minHeight: 2)),
        if (_searchCtrl.text.trim().isEmpty && _results.isNotEmpty) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Recent & Popular Workouts',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 84),
            itemCount: _results.length,
            itemBuilder: (_, i) {
              final w = _results[i];
              final est30 = _previewBurn(w, 30, w.distanceFlag ? 3 : 0, w.repsFlag ? 20 : 0);
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  onTap: () => _openWorkoutSheet(w),
                  leading: _buildWorkoutThumb(w.imageUrl, cs, width: 68, height: 42),
                  title: Text(w.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${w.level} · ${w.activityGroup} · ${est30.$1.toStringAsFixed(1)} MET'),
                  trailing: Text(
                    '-${est30.$2.toStringAsFixed(0)} kcal / 30m',
                    style: TextStyle(fontWeight: FontWeight.w700, color: cs.secondary),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );

    final totalMins = widget.workoutLogs.fold<double>(0, (s, e) => s + e.durationMins);
    final todayIso = DateTime.now().toIso8601String().substring(0, 10);
    final isPastDay = widget.selectedDate != todayIso;

    if (!_addingMode) {
      return RefreshIndicator(
        onRefresh: () async {
          if (widget.onRefresh != null) {
            await widget.onRefresh!();
          } else {
            widget.onWorkoutChanged();
          }
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
          children: [
            if (isPastDay) ...[
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome, size: 15, color: cs.primary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Viewing workouts for ${widget.selectedDate}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (widget.onBackToToday != null)
                      TextButton(
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                        onPressed: widget.onBackToToday,
                        child: const Text('Today'),
                      ),
                  ],
                ),
              ),
            ],
            MensuraCard(
              radius: 18,
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Workouts Done (${widget.selectedDate})',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${widget.workoutLogs.length} session(s) · ${totalMins.round()} mins',
                          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '-${totalBurned.toStringAsFixed(0)} kcal',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: cs.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: MensuraPrimaryButton(
                height: 52,
                leadingIcon: Icons.add,
                label: 'Add Workout',
                onPressed: () => setState(() => _addingMode = true),
              ),
            ),
            const SizedBox(height: 16),
            if (widget.workoutLogs.isEmpty)
              MensuraCard(
                radius: 18,
                padding: const EdgeInsets.all(22),
                child: Column(
                  children: [
                    Icon(Icons.fitness_center_outlined, size: 30, color: cs.onSurfaceVariant),
                    const SizedBox(height: 8),
                    Text(
                      'No workouts logged yet. Tap Add Workout above to pick a split or search exercises.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              )
            else
              MensuraCard(
                radius: 18,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Column(
                  children: [
                    for (var i = 0; i < widget.workoutLogs.length; i++) ...[
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          widget.workoutLogs[i].workoutName,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${widget.workoutLogs[i].durationMins.toStringAsFixed(0)} mins · ${widget.workoutLogs[i].met.toStringAsFixed(1)} MET',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '-${widget.workoutLogs[i].caloriesBurned.toStringAsFixed(0)} kcal',
                              style: TextStyle(fontWeight: FontWeight.w700, color: cs.primary),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 18),
                              onPressed: () async {
                                await widget.api.deleteWorkoutLog(widget.workoutLogs[i].id);
                                widget.onWorkoutChanged();
                              },
                            ),
                          ],
                        ),
                      ),
                      if (i < widget.workoutLogs.length - 1) const MensuraDashedDivider(),
                    ],
                  ],
                ),
              ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        children: [
          Row(
            children: [
              MensuraBackButton(
                size: 42,
                onPressed: () => setState(() => _addingMode = false),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Add Workout',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (isPastDay) ...[
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(Icons.auto_awesome, size: 15, color: cs.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Logging workouts for past date: ${widget.selectedDate}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (widget.onBackToToday != null)
                    TextButton(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: widget.onBackToToday,
                      child: const Text('Today'),
                    ),
                ],
              ),
            ),
          ],
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: true,
                  label: Text('Splits', overflow: TextOverflow.ellipsis),
                  icon: Icon(Icons.view_week_outlined),
                ),
                ButtonSegment(
                  value: false,
                  label: Text('All Workouts', overflow: TextOverflow.ellipsis),
                  icon: Icon(Icons.fitness_center),
                ),
              ],
              selected: {_showSplits},
              onSelectionChanged: (s) => setState(() => _showSplits = s.first),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(child: _showSplits ? splitsPane : catalogPane),
        ],
      ),
    );
  }
}
