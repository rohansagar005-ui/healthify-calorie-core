import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/gamification_engine.dart';
import '../services/step_counter_service.dart';
import '../theme/app_theme.dart';
import '../widgets/calorie_widgets.dart';
import '../widgets/streak_buddy_3d.dart';
import 'calculator_tab.dart';
import 'diary_tab.dart';
import 'profile_tab.dart';
import 'trackers_tab.dart';
import 'workouts_tab.dart';

class HomeScreen extends StatefulWidget {
  final ApiClient api;
  final UserProfile initialUser;
  final ThemeController themeController;
  final VoidCallback onLoggedOut;
  final StepCounterController? stepController;
  final bool animateBuddy;

  const HomeScreen({
    super.key,
    required this.api,
    required this.initialUser,
    required this.themeController,
    required this.onLoggedOut,
    this.stepController,
    this.animateBuddy = true,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late UserProfile _user;
  late final StepCounterController _stepController;
  late final bool _ownsStepController;
  int _tabIndex = 0;
  int _snapTrigger = 0;
  String _selectedDate = DateTime.now().toIso8601String().substring(0, 10);
  String _targetMealType = 'B';
  DailySummary? _summary;
  TrackerDailyState? _trackers;
  DailySummary? _todaySummary;
  TrackerDailyState? _todayTrackers;
  StreakSummary? _streaks;
  List<WorkoutLogEntry> _workoutLogs = [];
  List<HistoryDay> _history = [];
  bool _loadingDaily = false;
  bool _stepsInitialized = false;

  String get _todayIso => DateTime.now().toIso8601String().substring(0, 10);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _user = widget.initialUser;
    _ownsStepController = widget.stepController == null;
    _stepController = widget.stepController ??
        StepCounterController(
          api: widget.api,
          onStepsSynced: _refreshAfterStepSync,
        );
    _loadData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsStepController) {
      _stepController.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _stepsInitialized) {
      final todaySteps = _selectedDate == _todayIso ? (_trackers?.steps ?? 0) : 0;
      _stepController.onAppResumed(existingTodaySteps: todaySteps);
    }
  }

  Future<void> _refreshAfterStepSync() async {
    if (!mounted || _selectedDate != _todayIso) return;
    try {
      final results = await Future.wait([
        widget.api.getDailyLog(_selectedDate),
        widget.api.getTrackersDaily(_selectedDate),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = results[0] as DailySummary;
        _trackers = results[1] as TrackerDailyState;
        if (_selectedDate == _todayIso) {
          _todaySummary = _summary;
          _todayTrackers = _trackers;
        }
      });
    } catch (_) {}
  }

  Future<void> _loadData() async {
    setState(() => _loadingDaily = true);
    try {
      final results = await Future.wait([
        widget.api.getDailyLog(_selectedDate),
        widget.api.getTrackersDaily(_selectedDate),
        widget.api.getWorkoutLogs(_selectedDate),
        widget.api.getHistory(days: 14),
        widget.api.getStreaks().catchError((_) => const StreakSummary()),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = results[0] as DailySummary;
        _trackers = results[1] as TrackerDailyState;
        if (_selectedDate == _todayIso) {
          _todaySummary = _summary;
          _todayTrackers = _trackers;
        }
        _workoutLogs = results[2] as List<WorkoutLogEntry>;
        _history = results[3] as List<HistoryDay>;
        _streaks = results[4] as StreakSummary;
      });
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() => _loadingDaily = false);
        if (!_stepsInitialized) {
          _stepsInitialized = true;
          final existingToday =
              _selectedDate == _todayIso ? (_trackers?.steps ?? 0) : 0;
          _stepController.initialize(
            userId: _user.id,
            existingTodaySteps: existingToday,
          );
        }
      }
    }
  }

  void _changeDate(int delta) {
    final current = DateTime.parse(_selectedDate);
    final next = current.add(Duration(days: delta));
    final nextIso = next.toIso8601String().substring(0, 10);
    if (nextIso.compareTo(_todayIso) > 0) return;
    _selectDate(nextIso);
  }

  void _selectDate(String dateIso, {int? switchToTab}) {
    setState(() {
      _selectedDate = dateIso;
      if (switchToTab != null) _tabIndex = switchToTab;
    });
    _loadData();
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      'Calorie Diary',
      'Food Calculator',
      'Workouts & Burn',
      'Health Trackers',
      'Profile & Themes',
    ];
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    assert(cs.primary.toARGB32() >= 0);

    final gamification = GamificationEngine.evaluate(
      user: _user,
      summary: _todaySummary ?? _summary,
      trackers: _todayTrackers ?? _trackers,
      streaks: _streaks,
      history: _history,
      todayIso: _todayIso,
    );

    final bodyContent = Stack(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: IndexedStack(
              index: _tabIndex,
              children: [
                DiaryTab(
                  userName: _user.name,
                  summary: _summary,
                  trackers: _trackers,
                  streaks: _streaks,
                  gamification: gamification,
                  history: _history,
                  workouts: _workoutLogs,
                  loading: _loadingDaily,
                  selectedDate: _selectedDate,
                  onChangeDate: _changeDate,
                  onSelectDate: (d) => _selectDate(d),
                  onRefresh: _loadData,
                  onAddToMeal: (mealType) {
                    setState(() {
                      _targetMealType = mealType;
                      _tabIndex = 1;
                    });
                  },
                  onOpenWorkouts: () => setState(() => _tabIndex = 2),
                  onOpenTrackers: () => setState(() => _tabIndex = 3),
                  onQuickWater: (deltaMl) async {
                    await widget.api.updateWater(date: _selectedDate, deltaMl: deltaMl);
                    await _loadData();
                  },
                  onUpdateQuantity: (entry, newQty) async {
                    await widget.api.updateFoodLog(id: entry.id, quantity: newQty);
                    await _loadData();
                  },
                  onDeleteEntry: (id) async {
                    await widget.api.deleteFoodLog(id);
                    await _loadData();
                  },
                ),
                CalculatorTab(
                  api: widget.api,
                  initialMealType: _targetMealType,
                  selectedDate: _selectedDate,
                  snapTrigger: _snapTrigger,
                  onBackToToday: () => _selectDate(_todayIso),
                  onFoodLogged: () {
                    _loadData();
                    setState(() => _tabIndex = 0);
                  },
                ),
                WorkoutsTab(
                  api: widget.api,
                  user: _user,
                  selectedDate: _selectedDate,
                  workoutLogs: _workoutLogs,
                  onWorkoutChanged: _loadData,
                  onBackToToday: () => _selectDate(_todayIso),
                ),
                TrackersTab(
                  api: widget.api,
                  selectedDate: _selectedDate,
                  state: _trackers,
                  onChanged: _loadData,
                  stepController: _stepController,
                  onBackToToday: () => _selectDate(_todayIso),
                ),
                ProfileTab(
                  api: widget.api,
                  user: _user,
                  themeController: widget.themeController,
                  history: _history,
                  gamification: gamification,
                  onSelectHistoryDate: (d, {bool openFoods = false}) => _selectDate(
                    d,
                    switchToTab: openFoods ? 1 : 0,
                  ),
                  onProfileUpdated: (updated) {
                    setState(() => _user = updated);
                    _loadData();
                  },
                  onLoggedOut: widget.onLoggedOut,
                ),
              ],
            ),
          ),
        ),
        if (_tabIndex != 1)
          Positioned(
            left: 16,
            bottom: 14,
            child: MensuraPrimaryButton(
              height: 48,
              pill: true,
              leadingIcon: Icons.qr_code_scanner,
              label: 'Scan Your Meal',
              onPressed: () {
                setState(() {
                  _snapTrigger++;
                  _tabIndex = 1;
                });
              },
            ),
          ),
        Positioned(
          right: 12,
          bottom: 12,
          child: StreakBuddy3DOverlay(
            snapshot: gamification,
            animate: widget.animateBuddy,
            onQuickLogFood: () => setState(() => _tabIndex = 1),
            onOpenDiary: () => setState(() => _tabIndex = 0),
          ),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 760;
        final isExtended = constraints.maxWidth >= 1080;

        return Scaffold(
          appBar: AppBar(
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Divider(
                height: 1,
                color: isDark
                    ? MensuraTokens.borderDark
                    : MensuraTokens.borderLight,
              ),
            ),
            title: Row(
              children: [
                if (!isWide) ...[
                  const VitalArcLogo(size: 30, borderRadius: 9),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    titles[_tabIndex],
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Toggle Light/Dark',
                onPressed: () => widget.themeController.setMode(
                  isDark ? ThemeMode.light : ThemeMode.dark,
                ),
                icon: Icon(
                  isDark
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                ),
              ),
              IconButton(
                onPressed: _loadData,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: isWide
              ? Row(
                  children: [
                    NavigationRail(
                      extended: isExtended,
                      selectedIndex: _tabIndex,
                      onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
                      leading: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const VitalArcLogo(size: 32, borderRadius: 10),
                            if (isExtended) ...[
                              const SizedBox(width: 10),
                              const Text(
                                'VitalArc',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 18,
                                  letterSpacing: -0.5,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      destinations: const [
                        NavigationRailDestination(icon: Icon(Icons.pie_chart_outline), selectedIcon: Icon(Icons.pie_chart), label: Text('Diary')),
                        NavigationRailDestination(icon: Icon(Icons.calculate_outlined), selectedIcon: Icon(Icons.calculate), label: Text('Foods')),
                        NavigationRailDestination(icon: Icon(Icons.fitness_center_outlined), selectedIcon: Icon(Icons.fitness_center), label: Text('Workouts')),
                        NavigationRailDestination(icon: Icon(Icons.track_changes_outlined), selectedIcon: Icon(Icons.track_changes), label: Text('Trackers')),
                        NavigationRailDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: Text('Profile')),
                      ],
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: bodyContent),
                  ],
                )
              : bodyContent,
          bottomNavigationBar: isWide
              ? null
              : Container(
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: isDark
                            ? MensuraTokens.borderDark
                            : MensuraTokens.borderStrongLight,
                      ),
                    ),
                  ),
                  child: NavigationBar(
                    selectedIndex: _tabIndex,
                    onDestinationSelected: (idx) =>
                        setState(() => _tabIndex = idx),
                    destinations: const [
                      NavigationDestination(icon: Icon(Icons.pie_chart_outline), selectedIcon: Icon(Icons.pie_chart), label: 'Diary'),
                      NavigationDestination(icon: Icon(Icons.calculate_outlined), selectedIcon: Icon(Icons.calculate), label: 'Foods'),
                      NavigationDestination(icon: Icon(Icons.fitness_center_outlined), selectedIcon: Icon(Icons.fitness_center), label: 'Workouts'),
                      NavigationDestination(icon: Icon(Icons.track_changes_outlined), selectedIcon: Icon(Icons.track_changes), label: 'Trackers'),
                      NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
                    ],
                  ),
                ),
        );
      },
    );
  }
}
