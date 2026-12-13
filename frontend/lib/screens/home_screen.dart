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
    if (state == AppLifecycleState.resumed && _stepsInitialized) {
      final todaySteps =
          _selectedDate == _todayIso ? (_trackers?.steps ?? 0) : 0;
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
      'VitalArc',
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
                  const VitalArcLogo(size: 30, borderRadius: 9),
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
    final List<BoxShadow>? centerShadow = isDark
        ? null
        : [
            BoxShadow(
              color: (isMensura ? Colors.black : cs.primary)
                  .withValues(alpha: 0.28),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ];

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
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                onTap: () => onSelectTab(2),
                customBorder: const CircleBorder(),
                child: Ink(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: centerGrad,
                    border: Border.all(
                      color: centerBorder,
                      width: selectedIndex == 2 ? 2.2 : 1.5,
                    ),
                    boxShadow: centerShadow,
                  ),
                  child: Center(
                    child: _AnimatedFruitFoodIcon(
                      color: centerIconColor,
                      size: 28,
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
      setState(() => _foodIdx = (_foodIdx + 1) % 4);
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
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.085
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (foodIndex % 4) {
      case 0:
        // Apple silhouette with leaf & stem
        final body = Path()
          ..moveTo(w * 0.50, h * 0.30)
          ..cubicTo(w * 0.32, h * 0.22, w * 0.16, h * 0.36, w * 0.19, h * 0.58)
          ..cubicTo(w * 0.21, h * 0.76, w * 0.35, h * 0.88, w * 0.45, h * 0.85)
          ..quadraticBezierTo(w * 0.50, h * 0.82, w * 0.55, h * 0.85)
          ..cubicTo(w * 0.65, h * 0.88, w * 0.79, h * 0.76, w * 0.81, h * 0.58)
          ..cubicTo(w * 0.84, h * 0.36, w * 0.68, h * 0.22, w * 0.50, h * 0.30)
          ..close();
        canvas.drawPath(body, fill);
        canvas.drawLine(
          Offset(w * 0.50, h * 0.31),
          Offset(w * 0.53, h * 0.14),
          stroke,
        );
        final leaf = Path()
          ..moveTo(w * 0.53, h * 0.22)
          ..quadraticBezierTo(w * 0.70, h * 0.11, w * 0.75, h * 0.24)
          ..quadraticBezierTo(w * 0.63, h * 0.29, w * 0.53, h * 0.22)
          ..close();
        canvas.drawPath(leaf, fill);
      case 1:
        // Citrus / Orange slice wheel
        final c = Offset(w * 0.5, h * 0.5);
        final r = w * 0.38;
        canvas.drawCircle(c, r, stroke);
        canvas.drawCircle(c, w * 0.06, fill);
        for (var i = 0; i < 6; i++) {
          final a = i * (math.pi / 3) - math.pi / 2;
          canvas.drawLine(
            Offset(c.dx + math.cos(a) * w * 0.08, c.dy + math.sin(a) * w * 0.08),
            Offset(c.dx + math.cos(a) * (r - w * 0.05), c.dy + math.sin(a) * (r - w * 0.05)),
            stroke..strokeWidth = w * 0.065,
          );
        }
      case 2:
        // Watermelon wedge with rind arc
        final slice = Path()
          ..moveTo(w * 0.50, h * 0.20)
          ..lineTo(w * 0.85, h * 0.67)
          ..quadraticBezierTo(w * 0.50, h * 0.84, w * 0.15, h * 0.67)
          ..close();
        canvas.drawPath(slice, stroke);
        final flesh = Path()
          ..moveTo(w * 0.50, h * 0.28)
          ..lineTo(w * 0.74, h * 0.61)
          ..quadraticBezierTo(w * 0.50, h * 0.73, w * 0.26, h * 0.61)
          ..close();
        canvas.drawPath(flesh, fill);
      default:
        // Curved banana with stem & tip
        final banana = Path()
          ..moveTo(w * 0.20, h * 0.72)
          ..cubicTo(w * 0.48, h * 0.78, w * 0.74, h * 0.56, w * 0.76, h * 0.24)
          ..quadraticBezierTo(w * 0.82, h * 0.18, w * 0.86, h * 0.26)
          ..cubicTo(w * 0.88, h * 0.64, w * 0.56, h * 0.90, w * 0.20, h * 0.80)
          ..quadraticBezierTo(w * 0.13, h * 0.77, w * 0.20, h * 0.72)
          ..close();
        canvas.drawPath(banana, fill);
        canvas.drawLine(
          Offset(w * 0.78, h * 0.23),
          Offset(w * 0.81, h * 0.14),
          stroke,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _FruitFoodPainter old) =>
      old.foodIndex != foodIndex || old.color != color;
}
