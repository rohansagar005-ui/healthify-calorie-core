import 'dart:async';
import 'dart:math' as math;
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
  String _selectedDate = DateTime.now().toIso8601String().substring(0, 10);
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
    if (state == AppLifecycleState.resumed) {
      if (_stepsInitialized) {
        final todaySteps =
            _selectedDate == _todayIso ? (_trackers?.steps ?? 0) : 0;
        _stepController.onAppResumed(existingTodaySteps: todaySteps);
      }
      if (widget.api.isOffline) {
        unawaited(_tryReconnectAndRefresh());
      }
    }
  }

  Future<void> _tryReconnectAndRefresh() async {
    final backOnline = await widget.api.checkServerAndSync();
    if (backOnline && mounted) {
      await _loadData();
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
    if (widget.api.hasLocalDatabase) {
      try {
        final localResults = await Future.wait([
          widget.api.getDailyLog(_selectedDate, preferLocal: true),
          widget.api.getTrackersDaily(_selectedDate, preferLocal: true),
          widget.api.getWorkoutLogs(_selectedDate, preferLocal: true),
          widget.api.getHistory(days: 14, preferLocal: true),
          widget.api.getStreaks(preferLocal: true).catchError((_) => const StreakSummary()),
        ]);
        if (mounted) {
          setState(() {
            _summary = localResults[0] as DailySummary;
            _trackers = localResults[1] as TrackerDailyState;
            if (_selectedDate == _todayIso) {
              _todaySummary = _summary;
              _todayTrackers = _trackers;
            }
            _workoutLogs = localResults[2] as List<WorkoutLogEntry>;
            _history = localResults[3] as List<HistoryDay>;
            _streaks = localResults[4] as StreakSummary;
          });
        }
      } catch (_) {}
    }

    if (mounted) {
      setState(() => _loadingDaily = _summary == null);
    }
    try {
      if (widget.api.isOffline) {
        await widget.api.checkServerAndSync();
      }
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
      if (!widget.api.isOffline) {
        unawaited(widget.api.syncOnlineToOffline());
      }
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

  void _selectDate(String dateIso, {int? switchToTab}) {
    setState(() {
      _selectedDate = dateIso;
      if (switchToTab != null) _tabIndex = switchToTab;
    });
    _loadData();
  }

  Future<void> _openDatePicker() async {
    final iso = await showVitalDatePickerDialog(
      context,
      initialDateIso: _selectedDate,
    );
    if (iso != null) {
      _selectDate(iso);
    }
  }

  String _formatDateChip(String iso) {
    if (iso == _todayIso) return 'Today';
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[d.month - 1]} ${d.day}';
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      'Health Fuel',
      'Trackers',
      'Foods & Meals',
      'Workouts',
      'Profile',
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
                  streaks: _streaks,
                  gamification: gamification,
                  workouts: _workoutLogs,
                  loading: _loadingDaily,
                  selectedDate: _selectedDate,
                  onSelectDate: (d) => _selectDate(d),
                  onRefresh: _loadData,
                  onOpenWorkouts: () => setState(() => _tabIndex = 3),
                  onUpdateQuantity: (entry, newQty) async {
                    await widget.api.updateFoodLog(id: entry.id, quantity: newQty);
                    await _loadData();
                  },
                  onDeleteEntry: (id) async {
                    await widget.api.deleteFoodLog(id);
                    await _loadData();
                  },
                ),
                TrackersTab(
                  api: widget.api,
                  selectedDate: _selectedDate,
                  state: _trackers,
                  onChanged: _loadData,
                  onRefresh: _loadData,
                  stepController: _stepController,
                  onBackToToday: () => _selectDate(_todayIso),
                ),
                CalculatorTab(
                  api: widget.api,
                  initialMealType: 'B',
                  selectedDate: _selectedDate,
                  summary: _summary,
                  loadingSummary: _loadingDaily,
                  onRefresh: _loadData,
                  onBackToToday: () => _selectDate(_todayIso),
                  onFoodLogged: _loadData,
                  onUpdateQuantity: (entry, newQty) async {
                    await widget.api.updateFoodLog(id: entry.id, quantity: newQty);
                    await _loadData();
                  },
                  onDeleteEntry: (id) async {
                    await widget.api.deleteFoodLog(id);
                    await _loadData();
                  },
                ),
                WorkoutsTab(
                  api: widget.api,
                  user: _user,
                  selectedDate: _selectedDate,
                  workoutLogs: _workoutLogs,
                  onWorkoutChanged: _loadData,
                  onRefresh: _loadData,
                  onBackToToday: () => _selectDate(_todayIso),
                ),
                ProfileTab(
                  api: widget.api,
                  user: _user,
                  themeController: widget.themeController,
                  history: _history,
                  gamification: gamification,
                  onRefresh: _loadData,
                  onSelectHistoryDate: (d, {bool openFoods = false}) =>
                      _selectDate(
                    d,
                    switchToTab: openFoods ? 2 : 0,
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
        if (_tabIndex == 0)
          Positioned(
            right: 12,
            bottom: 24,
            child: StreakBuddy3DOverlay(
              snapshot: gamification,
              animate: widget.animateBuddy,
              onQuickLogFood: () => setState(() => _tabIndex = 2),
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
                if (!isWide || _tabIndex == 0) ...[
                  const HealthFuelLogo(size: 30, borderRadius: 9),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    titles[_tabIndex],
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            actions: [
              if (widget.api.isOffline)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(
                    onTap: _tryReconnectAndRefresh,
                    borderRadius: BorderRadius.circular(20),
                    child: Tooltip(
                      message: 'Using offline database. Tap to sync when online.',
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: cs.secondaryContainer,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.cloud_off_rounded,
                              size: 13,
                              color: cs.onSecondaryContainer,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Offline',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: cs.onSecondaryContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: InkWell(
                  onTap: _openDatePicker,
                  borderRadius: BorderRadius.circular(20),
                  child: Tooltip(
                    message: 'Change Date',
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? MensuraTokens.surfaceMutedDark
                            : MensuraTokens.surfaceMutedLight,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isDark
                              ? MensuraTokens.borderDark
                              : MensuraTokens.borderLight,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.view_week_outlined,
                            size: 14,
                            color: cs.onSurface,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            _formatDateChip(_selectedDate),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          body: isWide
              ? Row(
                  children: [
                    NavigationRail(
                      extended: isExtended,
                      selectedIndex: _tabIndex,
                      onDestinationSelected: (idx) =>
                          setState(() => _tabIndex = idx),
                      leading: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const HealthFuelLogo(size: 32, borderRadius: 10),
                            if (isExtended) ...[
                              const SizedBox(width: 10),
                              const Text(
                                'Health Fuel',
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
                      destinations: [
                        const NavigationRailDestination(
                          icon: Icon(Icons.pie_chart_outline),
                          selectedIcon: Icon(Icons.pie_chart),
                          label: Text('Home'),
                        ),
                        const NavigationRailDestination(
                          icon: Icon(Icons.track_changes_outlined),
                          selectedIcon: Icon(Icons.track_changes),
                          label: Text('Trackers'),
                        ),
                        NavigationRailDestination(
                          icon: _AnimatedFruitFoodIcon(
                            color: _tabIndex == 2
                                ? cs.primary
                                : MensuraTokens.inkHint,
                            size: 24,
                            animate: widget.animateBuddy,
                          ),
                          selectedIcon: _AnimatedFruitFoodIcon(
                            color: cs.primary,
                            size: 24,
                            animate: widget.animateBuddy,
                          ),
                          label: const Text('Foods'),
                        ),
                        const NavigationRailDestination(
                          icon: Icon(Icons.fitness_center_outlined),
                          selectedIcon: Icon(Icons.fitness_center),
                          label: Text('Workouts'),
                        ),
                        const NavigationRailDestination(
                          icon: Icon(Icons.person_outline),
                          selectedIcon: Icon(Icons.person),
                          label: Text('Profile'),
                        ),
                      ],
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: bodyContent),
                  ],
                )
              : bodyContent,
          bottomNavigationBar: isWide
              ? null
              : _MensuraBottomAppBar(
                  selectedIndex: _tabIndex,
                  onSelectTab: (idx) => setState(() => _tabIndex = idx),
                  animateFood: widget.animateBuddy,
                ),
        );
      },
    );
  }
}

class _MensuraBottomAppBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelectTab;
  final bool animateFood;

  const _MensuraBottomAppBar({
    required this.selectedIndex,
    required this.onSelectTab,
    this.animateFood = true,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final bgColor =
        isDark ? const Color(0xF5141414) : const Color(0xF5FFFFFF);
    final borderColor =
        isDark ? MensuraTokens.borderDark : MensuraTokens.borderStrongLight;

    final isMensura =
        (cs.primary.r - cs.primary.g).abs() < 0.08 &&
        (cs.primary.g - cs.primary.b).abs() < 0.08;
    final Gradient centerGrad = isMensura
        ? (isDark
            ? const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFF3F3F3), Color(0xFFDADADA)],
              )
            : MensuraTokens.darkButtonGradient)
        : LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(cs.primary, Colors.white, 0.14)!,
              cs.primary,
            ],
          );
    final Color centerBorder = isMensura
        ? (isDark ? const Color(0xFFE0E0E0) : MensuraTokens.pillBorder)
        : Color.lerp(cs.primary, isDark ? Colors.white : Colors.black, 0.16)!;
    final Color centerIconColor = isMensura
        ? (isDark ? MensuraTokens.inkDarker : Colors.white)
        : cs.onPrimary;

    Widget navItem({
      required int tabIdx,
      required String label,
      required IconData icon,
      required IconData selectedIcon,
    }) {
      final selected = selectedIndex == tabIdx;
      final color = selected ? cs.primary : MensuraTokens.inkHint;
      return Expanded(
        child: InkWell(
          onTap: () => onSelectTab(tabIdx),
          child: SizedBox(
            height: 66,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  selected ? selectedIcon : icon,
                  size: 22,
                  color: color,
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    letterSpacing: -0.2,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? cs.onSurface : MensuraTokens.inkHint,
                  ),
                ),
                const SizedBox(height: 2),
                Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? cs.primary : Colors.transparent,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        Container(
          padding: EdgeInsets.only(bottom: bottomPad),
          decoration: BoxDecoration(
            color: bgColor,
            border: Border(top: BorderSide(color: borderColor, width: 1)),
            boxShadow: isDark
                ? null
                : const [
                    BoxShadow(
                      color: Color(0x12000000),
                      blurRadius: 18,
                      offset: Offset(0, -4),
                    ),
                  ],
          ),
          child: Row(
            children: [
              navItem(
                tabIdx: 0,
                label: 'Home',
                icon: Icons.pie_chart_outline,
                selectedIcon: Icons.pie_chart,
              ),
              navItem(
                tabIdx: 1,
                label: 'Trackers',
                icon: Icons.track_changes_outlined,
                selectedIcon: Icons.track_changes,
              ),
              const SizedBox(width: 76),
              navItem(
                tabIdx: 3,
                label: 'Workouts',
                icon: Icons.fitness_center_outlined,
                selectedIcon: Icons.fitness_center,
              ),
              navItem(
                tabIdx: 4,
                label: 'Profile',
                icon: Icons.person_outline,
                selectedIcon: Icons.person,
              ),
            ],
          ),
        ),
        Positioned(
          top: -18,
          child: Tooltip(
            message: 'Scan Your Meal',
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: centerGrad,
                border: Border.all(
                  color: centerBorder,
                  width: selectedIndex == 2 ? 2.2 : 1.5,
                ),
              ),
              child: Material(
                type: MaterialType.transparency,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onSelectTab(2),
                  customBorder: const CircleBorder(),
                  child: Center(
                    child: _AnimatedFruitFoodIcon(
                      color: centerIconColor,
                      size: 32,
                      animate: animateFood,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AnimatedFruitFoodIcon extends StatefulWidget {
  final Color color;
  final double size;
  final bool animate;

  const _AnimatedFruitFoodIcon({
    required this.color,
    this.size = 28,
    this.animate = true,
  });

  @override
  State<_AnimatedFruitFoodIcon> createState() => _AnimatedFruitFoodIconState();
}

class _AnimatedFruitFoodIconState extends State<_AnimatedFruitFoodIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinCtrl;
  late final Animation<double> _turnAnim;
  Timer? _cycleTimer;
  int _foodIdx = 0;

  @override
  void initState() {
    super.initState();
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
    );
    _turnAnim = CurvedAnimation(
      parent: _spinCtrl,
      curve: Curves.easeInOutCubic,
    );
    if (widget.animate) {
      _startCycle();
    }
  }

  void _startCycle() {
    _cycleTimer?.cancel();
    _cycleTimer = Timer.periodic(const Duration(milliseconds: 2400), (_) {
      if (!mounted) return;
      _spinCtrl.forward(from: 0);
      setState(() => _foodIdx = (_foodIdx + 1) % 5);
    });
  }

  @override
  void didUpdateWidget(covariant _AnimatedFruitFoodIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate && !oldWidget.animate) {
      _startCycle();
    } else if (!widget.animate && oldWidget.animate) {
      _cycleTimer?.cancel();
      _spinCtrl.stop();
    }
  }

  @override
  void dispose() {
    _cycleTimer?.cancel();
    _spinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _turnAnim,
      builder: (context, child) {
        final angle = _turnAnim.value * 2 * math.pi;
        return Transform.rotate(
          angle: angle,
          child: child,
        );
      },
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 340),
        switchInCurve: Curves.easeOutBack,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, anim) => ScaleTransition(
          scale: Tween<double>(begin: 0.72, end: 1.0).animate(anim),
          child: FadeTransition(opacity: anim, child: child),
        ),
        child: CustomPaint(
          key: ValueKey<int>(_foodIdx),
          size: Size.square(widget.size),
          painter: _FruitFoodPainter(
            foodIndex: _foodIdx,
            color: widget.color,
          ),
        ),
      ),
    );
  }
}

class _FruitFoodPainter extends CustomPainter {
  final int foodIndex;
  final Color color;

  const _FruitFoodPainter({
    required this.foodIndex,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    final rimPaint = Paint()
      ..color = const Color(0x28000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.045
      ..strokeJoin = StrokeJoin.round;

    switch (foodIndex % 5) {
      case 0:
        // Juicy Red Apple with stem, emerald leaf, and specular shine
        final body = Path()
          ..moveTo(w * 0.50, h * 0.29)
          ..cubicTo(w * 0.30, h * 0.20, w * 0.14, h * 0.36, w * 0.18, h * 0.60)
          ..cubicTo(w * 0.21, h * 0.80, w * 0.36, h * 0.90, w * 0.46, h * 0.86)
          ..quadraticBezierTo(w * 0.50, h * 0.83, w * 0.54, h * 0.86)
          ..cubicTo(w * 0.64, h * 0.90, w * 0.79, h * 0.80, w * 0.82, h * 0.60)
          ..cubicTo(w * 0.86, h * 0.36, w * 0.70, h * 0.20, w * 0.50, h * 0.29)
          ..close();
        canvas.drawPath(
          body,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFF6B6B), Color(0xFFDC2626), Color(0xFF991B1B)],
            ).createShader(rect),
        );
        canvas.drawPath(body, rimPaint);
        canvas.drawLine(
          Offset(w * 0.50, h * 0.31),
          Offset(w * 0.52, h * 0.14),
          Paint()
            ..color = const Color(0xFF78350F)
            ..strokeWidth = w * 0.075
            ..strokeCap = StrokeCap.round,
        );
        final leaf = Path()
          ..moveTo(w * 0.52, h * 0.22)
          ..quadraticBezierTo(w * 0.71, h * 0.09, w * 0.77, h * 0.24)
          ..quadraticBezierTo(w * 0.63, h * 0.30, w * 0.52, h * 0.22)
          ..close();
        canvas.drawPath(
          leaf,
          Paint()
            ..shader = const LinearGradient(
              colors: [Color(0xFF4ADE80), Color(0xFF16A34A)],
            ).createShader(rect),
        );
        final shine = Path()
          ..moveTo(w * 0.31, h * 0.41)
          ..quadraticBezierTo(w * 0.26, h * 0.50, w * 0.29, h * 0.58);
        canvas.drawPath(
          shine,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.055
            ..strokeCap = StrokeCap.round,
        );
      case 1:
        // Sunny Orange with green leaf sprout & segment shine
        final center = Offset(w * 0.50, h * 0.55);
        final r = w * 0.34;
        canvas.drawCircle(
          center,
          r,
          Paint()
            ..shader = const RadialGradient(
              center: Alignment(-0.35, -0.35),
              radius: 1.0,
              colors: [Color(0xFFFDE047), Color(0xFFF97316), Color(0xFFC2410C)],
            ).createShader(Rect.fromCircle(center: center, radius: r)),
        );
        canvas.drawCircle(center, r, rimPaint);
        final topLeaf = Path()
          ..moveTo(w * 0.50, h * 0.22)
          ..quadraticBezierTo(w * 0.68, h * 0.08, w * 0.74, h * 0.20)
          ..quadraticBezierTo(w * 0.60, h * 0.27, w * 0.50, h * 0.22)
          ..close();
        canvas.drawPath(topLeaf, Paint()..color = const Color(0xFF22C55E));
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: r * 0.65),
          -math.pi * 0.82,
          math.pi * 0.42,
          false,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.65)
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.055
            ..strokeCap = StrokeCap.round,
        );
      case 2:
        // Fresh Watermelon Wedge with rind, pith, red flesh & seeds
        final rind = Path()
          ..moveTo(w * 0.12, h * 0.58)
          ..quadraticBezierTo(w * 0.50, h * 0.94, w * 0.88, h * 0.58)
          ..lineTo(w * 0.50, h * 0.16)
          ..close();
        canvas.drawPath(rind, Paint()..color = const Color(0xFF16A34A));
        canvas.drawPath(rind, rimPaint);
        final pith = Path()
          ..moveTo(w * 0.18, h * 0.55)
          ..quadraticBezierTo(w * 0.50, h * 0.85, w * 0.82, h * 0.55)
          ..lineTo(w * 0.50, h * 0.20)
          ..close();
        canvas.drawPath(pith, Paint()..color = const Color(0xFFDCFCE7));
        final flesh = Path()
          ..moveTo(w * 0.22, h * 0.53)
          ..quadraticBezierTo(w * 0.50, h * 0.78, w * 0.78, h * 0.53)
          ..lineTo(w * 0.50, h * 0.22)
          ..close();
        canvas.drawPath(
          flesh,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFB7185), Color(0xFFE11D48)],
            ).createShader(rect),
        );
        final seedPaint = Paint()..color = const Color(0xFF1F2937);
        for (final p in [
          Offset(w * 0.43, h * 0.48),
          Offset(w * 0.57, h * 0.48),
          Offset(w * 0.50, h * 0.57),
        ]) {
          canvas.drawOval(
            Rect.fromCenter(center: p, width: w * 0.05, height: h * 0.08),
            seedPaint,
          );
        }
      case 3:
        // Sliced Avocado with dark skin, lime flesh, and glossy brown pit
        final skin = Path()
          ..moveTo(w * 0.50, h * 0.12)
          ..cubicTo(w * 0.67, h * 0.12, w * 0.78, h * 0.46, w * 0.76, h * 0.66)
          ..cubicTo(w * 0.74, h * 0.84, w * 0.63, h * 0.90, w * 0.50, h * 0.90)
          ..cubicTo(w * 0.37, h * 0.90, w * 0.26, h * 0.84, w * 0.24, h * 0.66)
          ..cubicTo(w * 0.22, h * 0.46, w * 0.33, h * 0.12, w * 0.50, h * 0.12)
          ..close();
        canvas.drawPath(skin, Paint()..color = const Color(0xFF166534));
        canvas.drawPath(skin, rimPaint);
        final flesh = Path()
          ..moveTo(w * 0.50, h * 0.18)
          ..cubicTo(w * 0.63, h * 0.18, w * 0.71, h * 0.47, w * 0.70, h * 0.65)
          ..cubicTo(w * 0.68, h * 0.79, w * 0.60, h * 0.84, w * 0.50, h * 0.84)
          ..cubicTo(w * 0.40, h * 0.84, w * 0.32, h * 0.79, w * 0.30, h * 0.65)
          ..cubicTo(w * 0.29, h * 0.47, w * 0.37, h * 0.18, w * 0.50, h * 0.18)
          ..close();
        canvas.drawPath(
          flesh,
          Paint()
            ..shader = const RadialGradient(
              center: Alignment(0, 0.2),
              radius: 0.9,
              colors: [Color(0xFFECFCCB), Color(0xFFA3E635), Color(0xFF65A30D)],
            ).createShader(rect),
        );
        final pitCenter = Offset(w * 0.50, h * 0.62);
        canvas.drawCircle(
          pitCenter,
          w * 0.15,
          Paint()
            ..shader = const RadialGradient(
              center: Alignment(-0.3, -0.3),
              radius: 0.9,
              colors: [Color(0xFFD97706), Color(0xFF78350F)],
            ).createShader(Rect.fromCircle(center: pitCenter, radius: w * 0.15)),
        );
        canvas.drawCircle(
          Offset(w * 0.45, h * 0.57),
          w * 0.035,
          Paint()..color = Colors.white.withValues(alpha: 0.65),
        );
      default:
        // Golden Banana with brown stem, tip, and peel highlight
        final banana = Path()
          ..moveTo(w * 0.19, h * 0.71)
          ..cubicTo(w * 0.48, h * 0.77, w * 0.74, h * 0.54, w * 0.75, h * 0.22)
          ..quadraticBezierTo(w * 0.81, h * 0.16, w * 0.86, h * 0.24)
          ..cubicTo(w * 0.88, h * 0.64, w * 0.56, h * 0.91, w * 0.19, h * 0.80)
          ..quadraticBezierTo(w * 0.12, h * 0.76, w * 0.19, h * 0.71)
          ..close();
        canvas.drawPath(
          banana,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [Color(0xFFFEF08A), Color(0xFFFACC15), Color(0xFFCA8A04)],
            ).createShader(rect),
        );
        canvas.drawPath(banana, rimPaint);
        canvas.drawLine(
          Offset(w * 0.78, h * 0.21),
          Offset(w * 0.81, h * 0.12),
          Paint()
            ..color = const Color(0xFF78350F)
            ..strokeWidth = w * 0.07
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawCircle(
          Offset(w * 0.17, h * 0.76),
          w * 0.04,
          Paint()..color = const Color(0xFF78350F),
        );
        final ridge = Path()
          ..moveTo(w * 0.30, h * 0.76)
          ..cubicTo(w * 0.55, h * 0.77, w * 0.75, h * 0.58, w * 0.79, h * 0.34);
        canvas.drawPath(
          ridge,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.55)
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.04
            ..strokeCap = StrokeCap.round,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _FruitFoodPainter old) =>
      old.foodIndex != foodIndex || old.color != color;
}
