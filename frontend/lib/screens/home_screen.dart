import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../theme/app_theme.dart';
import '../widgets/calorie_widgets.dart';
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

  const HomeScreen({
    super.key,
    required this.api,
    required this.initialUser,
    required this.themeController,
    required this.onLoggedOut,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late UserProfile _user;
  int _tabIndex = 0;
  String _selectedDate = DateTime.now().toIso8601String().substring(0, 10);
  String _targetMealType = 'B';
  DailySummary? _summary;
  TrackerDailyState? _trackers;
  StreakSummary? _streaks;
  List<WorkoutLogEntry> _workoutLogs = [];
  List<HistoryDay> _history = [];
  bool _loadingDaily = false;

  @override
  void initState() {
    super.initState();
    _user = widget.initialUser;
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loadingDaily = true);
    try {
      final results = await Future.wait([
        widget.api.getDailyLog(_selectedDate),
        widget.api.getTrackersDaily(_selectedDate),
        widget.api.getWorkoutLogs(_selectedDate),
        widget.api.getHistory(days: 7),
        widget.api.getStreaks().catchError((_) => const StreakSummary()),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = results[0] as DailySummary;
        _trackers = results[1] as TrackerDailyState;
        _workoutLogs = results[2] as List<WorkoutLogEntry>;
        _history = results[3] as List<HistoryDay>;
        _streaks = results[4] as StreakSummary;
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingDaily = false);
    }
  }

  void _changeDate(int delta) {
    final current = DateTime.parse(_selectedDate);
    final next = current.add(Duration(days: delta));
    setState(() => _selectedDate = next.toIso8601String().substring(0, 10));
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

    final bodyContent = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120),
        child: IndexedStack(
          index: _tabIndex,
          children: [
            DiaryTab(
              summary: _summary,
              trackers: _trackers,
              streaks: _streaks,
              workouts: _workoutLogs,
              loading: _loadingDaily,
              selectedDate: _selectedDate,
              onChangeDate: _changeDate,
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
            ),
            TrackersTab(
              api: widget.api,
              selectedDate: _selectedDate,
              state: _trackers,
              onChanged: _loadData,
            ),
            ProfileTab(
              api: widget.api,
              user: _user,
              themeController: widget.themeController,
              history: _history,
              onProfileUpdated: (updated) {
                setState(() => _user = updated);
                _loadData();
              },
              onLoggedOut: widget.onLoggedOut,
            ),
          ],
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 760;
        final isExtended = constraints.maxWidth >= 1080;

        return Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                if (!isWide) ...[
                  const NutriPulseLogo(size: 30, borderRadius: 9),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    titles[_tabIndex],
                    style: const TextStyle(fontWeight: FontWeight.w800),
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
                icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
              ),
              IconButton(onPressed: _loadData, icon: const Icon(Icons.refresh)),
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
                            const NutriPulseLogo(size: 32, borderRadius: 10),
                            if (isExtended) ...[
                              const SizedBox(width: 10),
                              const Text('NutriPulse', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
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
              : NavigationBar(
                  selectedIndex: _tabIndex,
                  onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
                  destinations: const [
                    NavigationDestination(icon: Icon(Icons.pie_chart_outline), selectedIcon: Icon(Icons.pie_chart), label: 'Diary'),
                    NavigationDestination(icon: Icon(Icons.calculate_outlined), selectedIcon: Icon(Icons.calculate), label: 'Foods'),
                    NavigationDestination(icon: Icon(Icons.fitness_center_outlined), selectedIcon: Icon(Icons.fitness_center), label: 'Workouts'),
                    NavigationDestination(icon: Icon(Icons.track_changes_outlined), selectedIcon: Icon(Icons.track_changes), label: 'Trackers'),
                    NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
                  ],
                ),
        );
      },
    );
  }
}
