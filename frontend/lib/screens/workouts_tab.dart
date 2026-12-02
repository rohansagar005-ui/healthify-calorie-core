import 'dart:async';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../services/api_client.dart';

class WorkoutsTab extends StatefulWidget {
  final ApiClient api;
  final UserProfile user;
  final String selectedDate;
  final List<WorkoutLogEntry> workoutLogs;
  final VoidCallback onWorkoutChanged;

  const WorkoutsTab({
    super.key,
    required this.api,
    required this.user,
    required this.selectedDate,
    required this.workoutLogs,
    required this.onWorkoutChanged,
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
  bool _showSplits = true;
  String _category = '';
  bool _loading = false;
  bool _loadingSplits = true;

  @override
  void initState() {
    super.initState();
    _loadSplits();
    _runSearch('');
    _loadYoga();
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
      final splits = await widget.api.getWorkoutSplits();
      if (mounted) setState(() => _splits = splits);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingSplits = false);
    }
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

          return Padding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
            children: ['push', 'pull', 'legs', 'upper', 'down'].map((k) {
              final label = switch (k) {
                'push' => 'Push',
                'pull' => 'Pull',
                'legs' => 'Legs',
                'upper' => 'Upper',
                _ => 'Down (Lower)',
              };
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(label),
                  selected: _selectedSplitKey == k,
                  onSelected: (_) => setState(() => _selectedSplitKey = k),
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
              children: [
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [cs.primary.withValues(alpha: 0.16), cs.secondary.withValues(alpha: 0.14)],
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
                                Text('${activeSplit.title} Split', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                                Text(activeSplit.subtitle, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                              ],
                            ),
                            FilledButton.icon(
                              onPressed: () async {
                                await widget.api.logWorkoutSplit(
                                  splitKey: activeSplit.key,
                                  diaryDate: widget.selectedDate,
                                );
                                widget.onWorkoutChanged();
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
                            ...activeSplit.exercises.map(
                              (ex) => ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(ex.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text(
                                  '${ex.sets} sets × ${ex.reps > 0 ? '${ex.reps} reps' : '${ex.durationMins} mins'} · ${ex.note}',
                                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                                ),
                                trailing: FilledButton.tonal(
                                  onPressed: () async {
                                    await widget.api.logWorkout(
                                      diaryDate: widget.selectedDate,
                                      workoutId: ex.workoutId,
                                      durationMins: ex.durationMins.toDouble(),
                                      reps: ex.sets * ex.reps,
                                    );
                                    widget.onWorkoutChanged();
                                  },
                                  child: Text('-${ex.estimatedCaloriesBurned.round()} kcal'),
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
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            itemCount: _results.length,
            itemBuilder: (_, i) {
              final w = _results[i];
              final est30 = _previewBurn(w, 30, w.distanceFlag ? 3 : 0, w.repsFlag ? 20 : 0);
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  onTap: () => _openWorkoutSheet(w),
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

    final logsPane = Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Workouts (${widget.selectedDate})',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '-${totalBurned.toStringAsFixed(0)} kcal',
                  style: TextStyle(fontWeight: FontWeight.w800, color: cs.secondary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (widget.workoutLogs.isEmpty)
              Text('No workouts logged yet. Choose a split or exercise.', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant))
            else
              ...widget.workoutLogs.map(
                (l) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.workoutName, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${l.durationMins.toStringAsFixed(0)} mins · ${l.met.toStringAsFixed(1)} MET'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('-${l.caloriesBurned.toStringAsFixed(0)} kcal', style: TextStyle(fontWeight: FontWeight.w700, color: cs.secondary)),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18),
                        onPressed: () async {
                          await widget.api.deleteWorkoutLog(l.id);
                          widget.onWorkoutChanged();
                        },
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    final leftContent = Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Splits', overflow: TextOverflow.ellipsis), icon: Icon(Icons.view_week_outlined)),
              ButtonSegment(value: false, label: Text('All Workouts', overflow: TextOverflow.ellipsis), icon: Icon(Icons.fitness_center)),
            ],
            selected: {_showSplits},
            onSelectionChanged: (s) => setState(() => _showSplits = s.first),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(child: _showSplits ? splitsPane : catalogPane),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 800;
        if (isWide) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: leftContent),
                const SizedBox(width: 16),
                Expanded(flex: 2, child: SingleChildScrollView(child: logsPane)),
              ],
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              logsPane,
              const SizedBox(height: 10),
              Expanded(child: leftContent),
            ],
          ),
        );
      },
    );
  }
}
