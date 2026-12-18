import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:healthify_calorie_app/main.dart';
import 'package:healthify_calorie_app/models/models.dart';
import 'package:healthify_calorie_app/screens/calculator_tab.dart';
import 'package:healthify_calorie_app/screens/diary_tab.dart';
import 'package:healthify_calorie_app/screens/home_screen.dart';
import 'package:healthify_calorie_app/screens/onboarding_screen.dart';
import 'package:healthify_calorie_app/screens/profile_tab.dart';
import 'package:healthify_calorie_app/screens/trackers_tab.dart';
import 'package:healthify_calorie_app/screens/workouts_tab.dart';
import 'package:healthify_calorie_app/services/api_client.dart';
import 'package:healthify_calorie_app/services/barcode_image_reader.dart';
import 'package:healthify_calorie_app/services/gamification_engine.dart';
import 'package:healthify_calorie_app/services/step_counter_service.dart';
import 'package:healthify_calorie_app/theme/app_theme.dart';
import 'package:healthify_calorie_app/widgets/calorie_widgets.dart';
import 'package:healthify_calorie_app/widgets/streak_buddy_3d.dart';

class _FakeStepCounterBridge implements StepCounterBridge {
  final StreamController<int> _controller = StreamController<int>.broadcast();
  bool supported;
  bool hasPermission;
  StepPermissionState permissionResult;
  int? currentSteps;
  bool settingsOpened = false;

  _FakeStepCounterBridge({
    this.supported = true,
    this.hasPermission = true,
    this.permissionResult = StepPermissionState.granted,
    this.currentSteps = 5000,
  });

  @override
  Future<StepSensorStatus> getStatus() async {
    return StepSensorStatus(
      supported: supported,
      hasPermission: hasPermission,
      sdkInt: 35,
    );
  }

  @override
  Future<StepPermissionState> requestPermission() async {
    hasPermission = permissionResult == StepPermissionState.granted;
    return permissionResult;
  }

  @override
  Future<bool> openAppSettings() async {
    settingsOpened = true;
    return true;
  }

  @override
  Future<int?> getCurrentSteps() async => currentSteps;

  @override
  Stream<int> get stepStream => _controller.stream;

  void emitSteps(int steps) {
    currentSteps = steps;
    _controller.add(steps);
  }

  Future<void> dispose() => _controller.close();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('renders branded Health Fuel auth screen without server switcher UI', (tester) async {
    await tester.pumpWidget(const HealthifyCalorieApp());
    await tester.pumpAndSettle();

    expect(find.text('Health Fuel'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
    expect(find.text('Sign Up'), findsOneWidget);
    expect(find.text('Continue Without Account (Offline)'), findsNothing);
    expect(find.text('OTP'), findsNothing);
    expect(find.textContaining('Server:'), findsNothing);
  });

  testWidgets('FoodCalculatorSheet computes scaled calories accurately', (tester) async {
    const paratha = FoodMeasure(
      measureId: 47452,
      foodId: 21,
      measureName: 'paratha',
      measureWeight: 50.0,
    );
    const food = FoodItem(
      foodId: 21,
      isCustomFood: false,
      foodName: 'Parantha',
      foodCategory: 'R',
      caloriesPer100g: 277.4,
      proteinPer100g: 8.5,
      fatsPer100g: 8.1,
      carbsPer100g: 46.4,
      fibrePer100g: 6.9,
      defaultMeasure: paratha,
      measures: [paratha],
      pfcf: PfcfRatio(
        proteinPct: 11.62,
        fatsPct: 24.91,
        carbsPct: 63.46,
        fibrePct: 9.44,
        proteinBalance: 'LOW',
        fatsBalance: 'LOW',
        carbsBalance: 'HIGH',
        fibreBalance: 'LOW',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FoodCalculatorSheet(
            food: food,
            initialMealType: 'B',
            onLogFood: (_, _, _) async {},
          ),
        ),
      ),
    );

    expect(find.text('138.7'), findsOneWidget);

    await tester.tap(find.text('2x'));
    await tester.pump();
    expect(find.text('277.4'), findsOneWidget);
  });

  testWidgets('FoodCalculatorSheet opens cleanly from parsed JSON food item', (tester) async {
    final food = FoodItem.fromJson({
      'food_id': 21,
      'is_custom_food': false,
      'food_name': 'Parantha',
      'food_category': 'R',
      'calories_per_100g': 277.4,
      'protein_per_100g': 8.5,
      'fats_per_100g': 8.1,
      'carbs_per_100g': 46.4,
      'fibre_per_100g': 6.9,
      'default_measure': {
        'measure_id': 47452,
        'food_id': 21,
        'measure_name': 'paratha',
        'measure_weight': 50.0,
      },
      'measures': [
        {'measure_id': 47452, 'food_id': 21, 'measure_name': 'paratha', 'measure_weight': 50.0},
        {'measure_id': 47453, 'food_id': 21, 'measure_name': 'grams', 'measure_weight': 1.0},
      ],
      'pfcf': {
        'percentages': {'protein': 11.6, 'fats': 24.9, 'carbs': 63.5, 'fibre': 9.4},
        'balance': {'protein': 'LOW', 'fats': 'LOW', 'carbs': 'HIGH', 'fibre': 'LOW'},
      },
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FoodCalculatorSheet(
            food: food,
            initialMealType: 'B',
            onLogFood: (_, _, _) async {},
          ),
        ),
      ),
    );
    expect(find.text('138.7'), findsOneWidget);
  });

  testWidgets('HomeScreen switches between phone NavigationBar and web NavigationRail', (tester) async {
    const user = UserProfile(
      id: 1,
      name: 'Test User',
      email: 'test@example.com',
      gender: 'male',
      age: 28,
      heightCm: 175,
      weightKg: 70,
      targetWeightKg: 65,
      activityLevel: 'moderate',
      goalType: 'lose',
      bmr: 1650,
      tdee: 2550,
      dailyCalorieBudget: 2050,
      proteinBudgetG: 102,
      carbsBudgetG: 256,
      fatsBudgetG: 68,
      fibreBudgetG: 29,
      waterGoalMl: 2500,
      stepsGoal: 8000,
      sleepGoalHours: 8,
      mealBudgets: [],
    );
    final tc = ThemeController();
    final mockApi = ApiClient(
      client: MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/foodlog/daily')) {
          return http.Response(
            jsonEncode({
              'date': '2026-12-03',
              'budget': {'calories': 2050, 'protein_g': 102, 'carbs_g': 256, 'fats_g': 68, 'fibre_g': 29},
              'consumed': {'calories': 0, 'protein': 0, 'fats': 0, 'carbs': 0, 'fibre': 0},
              'burned': {'workout_calories': 0, 'steps_calories': 0, 'total_calories': 0},
              'net_calories': 0,
              'remaining_calories': 2050,
              'pfcf': {'percentages': {}, 'balance': {}},
              'meals': [],
            }),
            200,
          );
        }
        if (p.endsWith('/trackers/daily')) {
          return http.Response(
            jsonEncode({
              'date': '2026-12-03',
              'water': {'amount_ml': 500, 'goal_ml': 2500},
              'sleep': {'duration_hours': 7.5, 'goal_hours': 8.0},
              'steps': {'steps': 4000, 'goal_steps': 8000, 'distance_km': 2.8, 'calories_burned': 160},
              'weight': {'current_kg': 70, 'target_kg': 65, 'bmi': 22.9, 'history': []},
              'fasting': {'active': null, 'history': []},
            }),
            200,
          );
        }
        if (p.endsWith('/workouts/logs')) {
          return http.Response(jsonEncode({'logs': []}), 200);
        }
        if (p.endsWith('/workouts/splits')) {
          return http.Response(
            jsonEncode({
              'splits': [
                {
                  'key': 'push',
                  'title': 'Push',
                  'subtitle': 'Chest, Shoulders & Triceps',
                  'target_muscles': ['Chest', 'Shoulders', 'Triceps'],
                  'total_duration_mins': 38,
                  'total_estimated_calories': 210,
                  'exercises': [
                    {
                      'workout_id': 608,
                      'name': 'Barbell Bench press',
                      'sets': 4,
                      'reps': 10,
                      'duration_mins': 12,
                      'note': 'Flat bench compound press',
                      'estimated_calories_burned': 90,
                    },
                  ],
                },
                {'key': 'pull', 'title': 'Pull', 'subtitle': 'Back & Biceps', 'target_muscles': ['Back'], 'total_duration_mins': 35, 'total_estimated_calories': 195, 'exercises': []},
                {'key': 'legs', 'title': 'Legs', 'subtitle': 'Quads & Hamstrings', 'target_muscles': ['Legs'], 'total_duration_mins': 42, 'total_estimated_calories': 260, 'exercises': []},
                {'key': 'upper', 'title': 'Upper', 'subtitle': 'Upper Body', 'target_muscles': ['Upper Body'], 'total_duration_mins': 40, 'total_estimated_calories': 225, 'exercises': []},
                {'key': 'down', 'title': 'Down (Lower)', 'subtitle': 'Lower Body & Core', 'target_muscles': ['Lower Body'], 'total_duration_mins': 40, 'total_estimated_calories': 245, 'exercises': []},
              ],
            }),
            200,
          );
        }
        if (p.endsWith('/foodlog/history')) {
          return http.Response(jsonEncode({'history': []}), 200);
        }
        if (p.endsWith('/trackers/progress-photos')) {
          return http.Response(jsonEncode({'photos': []}), 200);
        }
        if (p.endsWith('/trackers/streaks')) {
          return http.Response(
            jsonEncode({
              'current_streak_days': 3,
              'total_logged_days': 5,
              'water_goal_days': 2,
              'workouts_completed': 4,
              'progress_photos_count': 1,
              'badges': [
                {'key': 'first_bite', 'title': 'First Bite', 'unlocked': true},
              ],
            }),
            200,
          );
        }
        if (p.endsWith('/foods/search')) {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'food_id': 999,
                  'is_custom_food': false,
                  'food_name': 'Home Made High Protein Paneer Tikka Masala With Jeera Brown Rice',
                  'food_category': 'R',
                  'food_group': 'dairy',
                  'calories_per_100g': 160,
                  'protein_per_100g': 11,
                  'fats_per_100g': 6,
                  'carbs_per_100g': 16,
                  'fibre_per_100g': 2.5,
                  'default_measure': {'measure_id': 1, 'food_id': 999, 'measure_name': 'bowl', 'measure_weight': 200},
                  'measures': [
                    {'measure_id': 1, 'food_id': 999, 'measure_name': 'bowl', 'measure_weight': 200},
                  ],
                  'pfcf': {'percentages': {}, 'balance': {}},
                },
              ],
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'items': [], 'meals': []}), 200);
      }),
    );

    // Phone viewport (390x844) -> NavigationBar
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: tc.buildTheme(Brightness.light),
        home: HomeScreen(
          api: mockApi,
          initialUser: user,
          themeController: tc,
          onLoggedOut: () {},
          animateBuddy: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Simplified 4-tab bottom bar (Home, Trackers | center food button | Workouts, Profile) + Health Fuel title + top-right date button
    expect(find.text('Health Fuel'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Trackers'), findsOneWidget);
    expect(find.byTooltip('Scan Your Meal'), findsOneWidget);
    expect(find.text('Scan Your Meal'), findsNothing);
    expect(find.text('Workouts'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
    expect(find.byTooltip('Change Date'), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsNothing);
    expect(find.byTooltip('Toggle Light/Dark'), findsNothing);
    expect(find.byType(NavigationRail), findsNothing);
    // Trackers sits to the left of center; Workouts sits to the right of center
    expect(
      tester.getCenter(find.text('Trackers').last).dx,
      lessThan(tester.getCenter(find.byTooltip('Scan Your Meal')).dx),
    );
    expect(
      tester.getCenter(find.byTooltip('Scan Your Meal')).dx,
      lessThan(tester.getCenter(find.text('Workouts').last).dx),
    );

    await tester.scrollUntilVisible(
      find.text('Daily Micronutrients'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Daily Micronutrients'), findsOneWidget);

    // Switch to Foods Screen 1 (Meals overview) via center fruit button -> verify Breakfast..Dinner -> tap Breakfast -> Screen 2
    await tester.tap(find.byTooltip('Scan Your Meal'));
    await tester.pumpAndSettle();
    expect(find.text('Breakfast'), findsOneWidget);
    expect(find.text('Morning Snack'), findsOneWidget);
    expect(find.text('Lunch'), findsOneWidget);
    expect(find.text('Evening Snack'), findsOneWidget);
    await tester.drag(find.text('Lunch'), const Offset(0, -260));
    await tester.pumpAndSettle();
    expect(find.text('Dinner'), findsOneWidget);
    await tester.drag(find.text('Lunch'), const Offset(0, 260));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Breakfast'));
    await tester.pumpAndSettle();
    expect(find.text('Add to Breakfast'), findsOneWidget);
    expect(find.text('Recent & Suggested Foods'), findsOneWidget);
    final longFoodFinder = find.text('Home Made High Protein Paneer Tikka Masala With Jeera Brown Rice');
    expect(longFoodFinder, findsOneWidget);
    final longFoodWidget = tester.widget<Text>(longFoodFinder);
    expect(longFoodWidget.maxLines, isNull);
    expect(find.text('Snap Photo'), findsOneWidget);
    await tester.tap(find.byTooltip('Barcode Lookup'));
    await tester.pumpAndSettle();
    expect(find.text('Packaged Food Barcode'), findsOneWidget);
    expect(find.text('From Photo'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Snap Photo'));
    await tester.pumpAndSettle();
    expect(find.text('Detect Item'), findsOneWidget);

    // Switch to Trackers -> verify Daily Progress Photos renders
    await tester.tap(find.text('Trackers').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Daily Progress Photos'), 200);
    expect(find.text('Daily Progress Photos'), findsOneWidget);

    // Switch to Workouts -> Screen 1 (Done) -> tap Add Workout -> Screen 2 (Splits)
    await tester.tap(find.text('Workouts').last);
    await tester.pumpAndSettle();
    expect(find.text('Add Workout'), findsOneWidget);
    await tester.tap(find.text('Add Workout'));
    await tester.pumpAndSettle();
    for (final splitLabel in ['Push', 'Pull', 'Legs', 'Upper', 'Down (Lower)']) {
      expect(find.text(splitLabel), findsOneWidget);
    }

    // Switch to Profile -> verify Light/Dark mode & Theme presets live in Profile, and center button + chip contrasts hold
    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Design & Themes'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Design & Themes'), findsOneWidget);

    // Web/Desktop viewport (1280x800) -> NavigationRail (Trackers before Workouts)
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byTooltip('Scan Your Meal'), findsNothing);
    expect(
      tester.getCenter(find.text('Trackers').last).dy,
      lessThan(tester.getCenter(find.text('Workouts').last).dy),
    );
  });

  test('ThemeController guarantees readable contrast on selected/unselected chips, checkboxes, and segments in light & dark modes', () {
    double luminanceDiff(Color a, Color b) =>
        (a.computeLuminance() - b.computeLuminance()).abs();

    final tc = ThemeController();
    for (final preset in AppThemePreset.values) {
      tc.setPreset(preset);
      for (final b in [Brightness.light, Brightness.dark]) {
        final theme = tc.buildTheme(b);
        final selectedBg = theme.chipTheme.color!.resolve({WidgetState.selected})!;
        final unselectedBg = theme.chipTheme.color!.resolve({})!;
        final selectedFg = WidgetStateProperty.resolveAs<Color?>(
          theme.chipTheme.labelStyle!.color,
          {WidgetState.selected},
        );
        final unselectedFg = WidgetStateProperty.resolveAs<Color?>(
          theme.chipTheme.labelStyle!.color,
          {},
        );
        expect(selectedFg, isNotNull);
        expect(unselectedFg, isNotNull);
        expect(luminanceDiff(selectedFg!, selectedBg), greaterThan(0.2));
        expect(luminanceDiff(unselectedFg!, unselectedBg), greaterThan(0.2));
        expect(luminanceDiff(theme.chipTheme.checkmarkColor!, selectedBg), greaterThan(0.2));
        final checkFg = theme.checkboxTheme.checkColor?.resolve({WidgetState.selected});
        final checkBg = theme.checkboxTheme.fillColor?.resolve({WidgetState.selected});
        expect(luminanceDiff(checkFg!, checkBg!), greaterThan(0.2));
        final segBg = theme.segmentedButtonTheme.style!.backgroundColor!.resolve({WidgetState.selected})!;
        final segFg = theme.segmentedButtonTheme.style!.foregroundColor!.resolve({WidgetState.selected})!;
        expect(luminanceDiff(segFg, segBg), greaterThan(0.2));
      }
    }
  });

  testWidgets('Light and Dark themes render visible ChoiceChip, FilterChip, Chip, and SegmentedButton text', (tester) async {
    double luminanceDiff(Color a, Color b) =>
        (a.computeLuminance() - b.computeLuminance()).abs();

    final tc = ThemeController();
    for (final preset in [AppThemePreset.mensura, AppThemePreset.emerald]) {
      await tc.setPreset(preset);
      for (final b in [Brightness.light, Brightness.dark]) {
        final theme = tc.buildTheme(b);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Column(
                children: [
                  ChoiceChip(label: const Text('SelChoice'), selected: true, onSelected: (_) {}),
                  ChoiceChip(label: const Text('UnselChoice'), selected: false, onSelected: (_) {}),
                  FilterChip(label: const Text('SelFilter'), selected: true, onSelected: (_) {}),
                  FilterChip(label: const Text('UnselFilter'), selected: false, onSelected: (_) {}),
                  const Chip(label: Text('PlainChip')),
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 1, label: Text('SegOne')),
                      ButtonSegment(value: 2, label: Text('SegTwo')),
                    ],
                    selected: const {1},
                    onSelectionChanged: (_) {},
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final selectedChipBg = theme.chipTheme.color!.resolve({WidgetState.selected})!;
        final unselectedChipBg = theme.chipTheme.color!.resolve({})!;
        for (final label in ['SelChoice', 'SelFilter']) {
          final rp = tester.renderObject<RenderParagraph>(find.text(label));
          final color = rp.text.style!.color!;
          expect(
            luminanceDiff(color, selectedChipBg),
            greaterThan(0.2),
            reason: '$label in ${preset.key} $b had color $color on $selectedChipBg',
          );
        }
        for (final label in ['UnselChoice', 'UnselFilter', 'PlainChip']) {
          final rp = tester.renderObject<RenderParagraph>(find.text(label));
          final color = rp.text.style!.color!;
          expect(
            luminanceDiff(color, unselectedChipBg),
            greaterThan(0.2),
            reason: '$label in ${preset.key} $b had color $color on $unselectedChipBg',
          );
        }
        final segSelColor = tester.renderObject<RenderParagraph>(find.text('SegOne')).text.style!.color!;
        final segSelBg = theme.segmentedButtonTheme.style!.backgroundColor!.resolve({WidgetState.selected})!;
        expect(luminanceDiff(segSelColor, segSelBg), greaterThan(0.2));
        final segUnselColor = tester.renderObject<RenderParagraph>(find.text('SegTwo')).text.style!.color!;
        final segUnselBg = theme.segmentedButtonTheme.style!.backgroundColor!.resolve({})!;
        expect(luminanceDiff(segUnselColor, segUnselBg), greaterThan(0.2));
      }
    }
  });

  testWidgets('OnboardingScreen asks new user for goal, height, weight and goal weight', (tester) async {
    final user = UserProfile(
      id: 1,
      name: 'New User',
      gender: 'male',
      age: 26,
      heightCm: 175,
      weightKg: 75,
      targetWeightKg: 68,
      activityLevel: 'moderate',
      goalType: 'lose',
      bmr: 1700,
      tdee: 2635,
      dailyCalorieBudget: 2135,
      proteinBudgetG: 106,
      carbsBudgetG: 266,
      fatsBudgetG: 71,
      fibreBudgetG: 30,
      waterGoalMl: 2500,
      stepsGoal: 8000,
      sleepGoalHours: 8,
      onboardingCompleted: false,
      mealBudgets: const [],
    );

    final mockApi = ApiClient(
      client: MockClient((req) async {
        return http.Response(
          jsonEncode({
            'user': {
              'id': 1,
              'name': 'New User',
              'onboarding_completed': true,
              'daily_calorie_budget': 2135,
              'target_weight_kg': 68,
              'meal_budgets': [],
            },
          }),
          200,
        );
      }),
    );

    var completed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(
          api: mockApi,
          user: user,
          onCompleted: (u) => completed = u.onboardingCompleted,
          onLogout: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('What is your primary goal?'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    expect(find.text('Height (cm)'), findsOneWidget);
    expect(find.text('Current Weight'), findsOneWidget);
    expect(find.text('Goal Weight'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    expect(find.text('Activity & Daily Targets'), findsOneWidget);
    await tester.tap(find.textContaining('Start My Plan'));
    await tester.pumpAndSettle();
    expect(completed, isTrue);
  });

  test('BarcodeImageReader decodes EAN-13 (upright, reversed, rotated) and EAN-8 bitmaps', () {
    const lBits = [
      '0001101', '0011001', '0010011', '0111101', '0100011',
      '0110001', '0101111', '0111011', '0110111', '0001011',
    ];
    const gBits = [
      '0100111', '0110011', '0011011', '0100001', '0011101',
      '0111001', '0000101', '0010001', '0001001', '0010111',
    ];
    const rBits = [
      '1110010', '1100110', '1101100', '1000010', '1011100',
      '1001110', '1010000', '1000100', '1001000', '1110100',
    ];
    const parities = [
      'LLLLLL', 'LLGLGG', 'LLGGLG', 'LLGGGL', 'LGLLGG',
      'LGGLLG', 'LGGGLL', 'LGLGLG', 'LGLGGL', 'LGGLGL',
    ];

    String encodeEan13(String code) {
      final first = int.parse(code[0]);
      final par = parities[first];
      final sb = StringBuffer('00000000000101');
      for (var i = 0; i < 6; i++) {
        final d = int.parse(code[i + 1]);
        sb.write(par[i] == 'G' ? gBits[d] : lBits[d]);
      }
      sb.write('01010');
      for (var i = 0; i < 6; i++) {
        final d = int.parse(code[i + 7]);
        sb.write(rBits[d]);
      }
      sb.write('10100000000000');
      return sb.toString();
    }

    String encodeEan8(String code) {
      final sb = StringBuffer('000000000101');
      for (var i = 0; i < 4; i++) {
        sb.write(lBits[int.parse(code[i])]);
      }
      sb.write('01010');
      for (var i = 4; i < 8; i++) {
        sb.write(rBits[int.parse(code[i])]);
      }
      sb.write('101000000000');
      return sb.toString();
    }

    Uint8List renderBits(String bits, {int scale = 3, int height = 60, bool reverse = false, bool vertical = false}) {
      final seq = reverse ? bits.split('').reversed.join() : bits;
      final bw = seq.length * scale;
      final w = vertical ? height : bw;
      final h = vertical ? bw : height;
      final rgba = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final bitIdx = (vertical ? y : x) ~/ scale;
          final dark = seq[bitIdx] == '1';
          final val = dark ? 18 : 242;
          final p = (y * w + x) * 4;
          rgba[p] = val;
          rgba[p + 1] = val;
          rgba[p + 2] = val;
          rgba[p + 3] = 255;
        }
      }
      return rgba;
    }

    final maggiBits = encodeEan13('8901058851755');
    expect(BarcodeImageReader.decodeFromRgba(renderBits(maggiBits), maggiBits.length * 3, 60), '8901058851755');
    expect(
      BarcodeImageReader.decodeFromRgba(renderBits(maggiBits, reverse: true), maggiBits.length * 3, 60),
      '8901058851755',
    );
    expect(
      BarcodeImageReader.decodeFromRgba(renderBits(maggiBits, vertical: true), 60, maggiBits.length * 3),
      '8901058851755',
    );

    final nutellaBits = encodeEan13('3017620422003');
    expect(BarcodeImageReader.decodeFromRgba(renderBits(nutellaBits), nutellaBits.length * 3, 60), '3017620422003');

    final ean8Bits = encodeEan8('96385074');
    expect(BarcodeImageReader.decodeFromRgba(renderBits(ean8Bits), ean8Bits.length * 3, 60), '96385074');
  });

  testWidgets('missing barcode opens email request dialog instead of adding product', (tester) async {
    Map<String, dynamic>? requestBody;
    var registerCalled = false;
    var geminiCalled = false;

    final mockApi = ApiClient(
      client: MockClient((req) async {
        if (req.url.host.contains('googleapis.com')) geminiCalled = true;
        final p = req.url.path;
        if (p.endsWith('/foods/recent') || p.endsWith('/foods/search')) {
          return http.Response(jsonEncode({'foods': []}), 200);
        }
        if (p.endsWith('/foods/barcode/8901234567890')) {
          return http.Response(jsonEncode({'error': 'Not found'}), 404);
        }
        if (p.endsWith('/foods/barcode/register')) {
          registerCalled = true;
        }
        if (p.endsWith('/foods/request') && req.method == 'POST') {
          requestBody = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'ok': true,
              'delivery': 'saved_in_db',
              'owner_email': 'rohansagar005@gmail.com',
              'request': {'id': 1, ...requestBody!},
            }),
            201,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CalculatorTab(
            api: mockApi,
            initialMealType: 'B',
            selectedDate: '2026-12-04',
            onFoodLogged: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Breakfast'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.qr_code_scanner));
    await tester.pumpAndSettle();

    expect(find.text('Packaged Food Barcode'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '8901234567890');
    await tester.tap(find.text('Lookup'));
    await tester.pumpAndSettle();

    // Opens Request Missing Food dialog instead of self-add form
    expect(geminiCalled, isFalse);
    expect(registerCalled, isFalse);
    expect(find.text('Request Missing Food'), findsOneWidget);
    expect(find.text('New Packaged Food'), findsNothing);

    await tester.enterText(find.widgetWithText(TextField, 'Food / Product Name *'), 'Haldiram Ratlami Sev');
    await tester.enterText(find.widgetWithText(TextField, 'Brand (optional)'), 'Haldiram');
    await tester.enterText(find.widgetWithText(TextField, 'Pack / Weight (optional)'), '40g');

    final sendBtn = find.text('Send Request');
    await tester.ensureVisible(sendBtn);
    await tester.tap(sendBtn);
    await tester.pumpAndSettle();

    expect(geminiCalled, isFalse);
    expect(registerCalled, isFalse);
    expect(requestBody, isNotNull);
    expect(requestBody!['food_name'], 'Haldiram Ratlami Sev');
    expect(requestBody!['barcode'], '8901234567890');
    expect(requestBody!['brand'], 'Haldiram');
  });

  testWidgets('WorkoutsTab displays step guide hint and opens step-by-step form sheet', (tester) async {
    const user = UserProfile(
      id: 1,
      name: 'Test User',
      email: 'test@example.com',
      gender: 'male',
      age: 28,
      heightCm: 175,
      weightKg: 70,
      targetWeightKg: 65,
      activityLevel: 'moderate',
      goalType: 'lose',
      bmr: 1650,
      tdee: 2550,
      dailyCalorieBudget: 2050,
      proteinBudgetG: 102,
      carbsBudgetG: 256,
      fatsBudgetG: 68,
      fibreBudgetG: 29,
      waterGoalMl: 2500,
      stepsGoal: 8000,
      sleepGoalHours: 8,
      mealBudgets: [],
    );
    final api = ApiClient(
      client: MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/workouts/splits')) {
          return http.Response(
            jsonEncode({
              'splits': [
                {
                  'key': 'push',
                  'title': 'Push',
                  'subtitle': 'Chest, Shoulders & Triceps',
                  'target_muscles': ['Chest'],
                  'total_duration_mins': 15,
                  'total_estimated_calories': 90,
                  'exercises': [
                    {
                      'workout_id': 608,
                      'name': 'Barbell Bench press',
                      'sets': 4,
                      'reps': 10,
                      'duration_mins': 15,
                      'note': 'Flat compound press',
                      'estimated_calories_burned': 90,
                      'steps': [
                        'Lie flat on bench with eyes under bar.',
                        'Lower bar cleanly to mid-chest.',
                        'Press back up smoothly to lockout.',
                      ],
                    },
                  ],
                },
              ],
            }),
            200,
          );
        }
        if (p.endsWith('/workouts/search')) {
          return http.Response(jsonEncode({'items': []}), 200);
        }
        return http.Response(jsonEncode({'items': []}), 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkoutsTab(
            api: api,
            user: user,
            selectedDate: '2026-12-04',
            workoutLogs: const [],
            onWorkoutChanged: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add Workout'));
    await tester.pumpAndSettle();

    expect(find.text('Tap for step guide →'), findsOneWidget);
    await tester.tap(find.text('Barbell Bench press'));
    await tester.pumpAndSettle();

    expect(find.text('Step-by-Step Form Guide'), findsOneWidget);
    expect(find.text('Lower bar cleanly to mid-chest.'), findsOneWidget);
  });

  test('ApiClient.ocrNutritionLabel posts base64 image without calling Gemini', () async {
    String? postedPath;
    Map<String, dynamic>? postedBody;
    var geminiCalled = false;

    final api = ApiClient(
      client: MockClient((req) async {
        if (req.url.host.contains('googleapis.com')) geminiCalled = true;
        postedPath = req.url.path;
        postedBody = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'nutrition': {
              'basis': 'per_serving',
              'serve_grams': 30,
              'serving_name': 'bar',
              'calories': 140,
              'protein': 8.5,
              'carbs': 15.0,
              'fats': 5.0,
              'fibre': 3.0,
              'sugar': 4.0,
              'matched_fields': 6,
            },
          }),
          200,
        );
      }),
    );

    final result = await api.ocrNutritionLabel(Uint8List.fromList([137, 80, 78, 71]));
    expect(geminiCalled, isFalse);
    expect(postedPath, '/api/v1/foods/barcode/ocr-label');
    expect(postedBody?['image_base64'], base64Encode([137, 80, 78, 71]));
    expect(result['calories'], 140);
    expect(result['protein'], 8.5);
    expect(result['basis'], 'per_serving');
  });

  test('StepSyncTracker tracks daily delta, device reboot, midnight reset, and manual rebase', () async {
    final tracker = StepSyncTracker();

    // First reading today preserves existing steps and anchors baseline.
    final s1 = await tracker.applySensorReading(
      userId: 7,
      todayDate: '2026-12-12',
      sensorSteps: 5000,
      existingTodaySteps: 400,
    );
    expect(s1, 400);

    // User walks 850 steps.
    final s2 = await tracker.applySensorReading(
      userId: 7,
      todayDate: '2026-12-12',
      sensorSteps: 5850,
      existingTodaySteps: 400,
    );
    expect(s2, 1250);

    // Phone reboots: sensor resets below lastSensor (5850 -> 200).
    final s3 = await tracker.applySensorReading(
      userId: 7,
      todayDate: '2026-12-12',
      sensorSteps: 200,
      existingTodaySteps: 1250,
    );
    expect(s3, 1450);

    // Manual edit sets total to 3000; next 120 sensor steps add on top.
    await tracker.rebaseToManualSteps(
      userId: 7,
      todayDate: '2026-12-12',
      manualSteps: 3000,
      currentSensorSteps: 200,
    );
    final s4 = await tracker.applySensorReading(
      userId: 7,
      todayDate: '2026-12-12',
      sensorSteps: 320,
      existingTodaySteps: 3000,
    );
    expect(s4, 3120);

    // Midnight rollover resets baseline for the new day.
    final nextDay = await tracker.applySensorReading(
      userId: 7,
      todayDate: '2026-12-13',
      sensorSteps: 320,
      existingTodaySteps: 0,
    );
    expect(nextDay, 0);
  });

  testWidgets('StepCounterController syncs sensor steps and renders active status in TrackersTab', (tester) async {
    final uploadedSteps = <int>[];
    final fakeBridge = _FakeStepCounterBridge(
      supported: true,
      hasPermission: true,
      currentSteps: 10000,
    );
    final api = ApiClient(
      client: MockClient((req) async {
        if (req.url.path.endsWith('/trackers/steps')) {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          if (body['steps'] != null) {
            uploadedSteps.add((body['steps'] as num).toInt());
          }
          return http.Response(jsonEncode({'steps': {'steps': body['steps'] ?? 0}}), 200);
        }
        return http.Response(jsonEncode({'photos': []}), 200);
      }),
    );

    final today = DateTime.now().toIso8601String().substring(0, 10);
    final controller = StepCounterController(
      api: api,
      bridge: fakeBridge,
      todayProvider: () => today,
    );

    await controller.initialize(userId: 1, existingTodaySteps: 500);
    expect(controller.isActive, isTrue);

    fakeBridge.emitSteps(10250);
    await tester.pump(const Duration(milliseconds: 50));
    expect(uploadedSteps.last, 750);

    final state = TrackerDailyState(
      date: today,
      waterMl: 500,
      waterGoalMl: 2500,
      sleepHours: 7.5,
      sleepGoalHours: 8,
      bedTime: '23:00',
      wakeTime: '07:00',
      sleepQuality: 'Good',
      steps: 750,
      stepsGoal: 8000,
      stepsDistanceKm: 0.53,
      stepsCaloriesBurned: 30,
      currentWeightKg: 70,
      targetWeightKg: 65,
      bmi: 22.9,
      weightHistory: const [],
      activeFasting: null,
      fastingHistory: const [],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TrackersTab(
            api: api,
            selectedDate: today,
            state: state,
            onChanged: () {},
            stepController: controller,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Phone step counter active'), findsOneWidget);
    expect(find.text('750 / 8000'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    await fakeBridge.dispose();
  });

  testWidgets('TrackersTab shows Sync Phone Steps when permission denied then activates on grant', (tester) async {
    final fakeBridge = _FakeStepCounterBridge(
      supported: true,
      hasPermission: false,
      permissionResult: StepPermissionState.denied,
      currentSteps: 1200,
    );
    final api = ApiClient(
      client: MockClient((req) async {
        if (req.url.path.endsWith('/trackers/steps')) {
          return http.Response(jsonEncode({'steps': {'steps': 0}}), 200);
        }
        return http.Response(jsonEncode({'photos': []}), 200);
      }),
    );

    final today = DateTime.now().toIso8601String().substring(0, 10);
    final controller = StepCounterController(
      api: api,
      bridge: fakeBridge,
      todayProvider: () => today,
    );
    await controller.initialize(userId: 2, existingTodaySteps: 0);
    expect(controller.isActive, isFalse);

    final state = TrackerDailyState(
      date: today,
      waterMl: 0,
      waterGoalMl: 2500,
      sleepHours: 0,
      sleepGoalHours: 8,
      bedTime: '23:00',
      wakeTime: '07:00',
      sleepQuality: 'Good',
      steps: 0,
      stepsGoal: 8000,
      stepsDistanceKm: 0,
      stepsCaloriesBurned: 0,
      currentWeightKg: 70,
      targetWeightKg: 65,
      bmi: 22.9,
      weightHistory: const [],
      activeFasting: null,
      fastingHistory: const [],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TrackersTab(
            api: api,
            selectedDate: today,
            state: state,
            onChanged: () {},
            stepController: controller,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sync Phone Steps'), findsOneWidget);

    fakeBridge.permissionResult = StepPermissionState.granted;
    await tester.tap(find.text('Sync Phone Steps'));
    await tester.pumpAndSettle();

    expect(controller.isActive, isTrue);
    expect(find.textContaining('Phone step counter active'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    await fakeBridge.dispose();
  });

  test('GamificationEngine computes weekly/monthly projections and happy vs sad streak states', () {
    const user = UserProfile(
      id: 1,
      name: 'Alex',
      email: 'alex@example.com',
      gender: 'male',
      age: 28,
      heightCm: 175,
      weightKg: 75,
      targetWeightKg: 68,
      activityLevel: 'moderate',
      goalType: 'lose',
      bmr: 1700,
      tdee: 2500,
      dailyCalorieBudget: 2000,
      proteinBudgetG: 110,
      carbsBudgetG: 240,
      fatsBudgetG: 65,
      fibreBudgetG: 30,
      waterGoalMl: 2500,
      stepsGoal: 8000,
      sleepGoalHours: 8,
      mealBudgets: [],
    );

    final sadSnap = GamificationEngine.evaluate(
      user: user,
      summary: null,
      trackers: null,
      streaks: const StreakSummary(currentStreakDays: 0, totalLoggedDays: 2),
      history: const [],
      todayIso: '2026-12-12',
    );
    expect(sadSnap.buddyHappy, isFalse);
    expect(sadSnap.projection.weeklyChangeKg, lessThan(-0.4));
    expect(sadSnap.projection.monthlyChangeKg, lessThan(-1.8));

    final happySnap = GamificationEngine.evaluate(
      user: user,
      summary: null,
      trackers: null,
      streaks: const StreakSummary(currentStreakDays: 4, totalLoggedDays: 6, workoutsCompleted: 2),
      history: const [
        HistoryDay(diaryDate: '2026-12-11', calories: 1950, protein: 110, fats: 55, carbs: 230, fibre: 28, entryCount: 4),
        HistoryDay(diaryDate: '2026-12-10', calories: 1900, protein: 112, fats: 52, carbs: 225, fibre: 26, entryCount: 4),
      ],
      todayIso: '2026-12-12',
    );
    expect(happySnap.buddyHappy, isTrue);
    expect(happySnap.streakDays, 4);
    expect(happySnap.xp, greaterThan(sadSnap.xp));
    expect(happySnap.projection.projectedMonthWeightKg, lessThan(73.5));
  });

  testWidgets('WorkoutsTab loads extended splits and persists default split choice', (tester) async {
    const user = UserProfile(
      id: 9,
      name: 'Test User',
      email: 'test@example.com',
      gender: 'male',
      age: 28,
      heightCm: 175,
      weightKg: 70,
      targetWeightKg: 65,
      activityLevel: 'moderate',
      goalType: 'lose',
      bmr: 1650,
      tdee: 2550,
      dailyCalorieBudget: 2050,
      proteinBudgetG: 102,
      carbsBudgetG: 256,
      fatsBudgetG: 68,
      fibreBudgetG: 29,
      waterGoalMl: 2500,
      stepsGoal: 8000,
      sleepGoalHours: 8,
      mealBudgets: [],
    );

    final api = ApiClient(
      client: MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/workouts/splits')) {
          return http.Response(
            jsonEncode({
              'splits': [
                {'key': 'push', 'title': 'Push', 'subtitle': 'Chest', 'target_muscles': ['Chest'], 'total_duration_mins': 30, 'total_estimated_calories': 180, 'exercises': []},
              ],
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'items': []}), 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkoutsTab(
            api: api,
            user: user,
            selectedDate: '2026-12-12',
            workoutLogs: const [],
            onWorkoutChanged: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add Workout'));
    await tester.pumpAndSettle();

    expect(find.text('Full Body'), findsOneWidget);
    expect(find.text('HIIT & Fat Burn'), findsOneWidget);
    expect(find.text('Yoga & Mobility'), findsOneWidget);

    await tester.tap(find.text('Full Body'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set Default'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('default_workout_split_v1_9'), 'full_body');
  });

  testWidgets('ProfileTab Recent Intake History opens selected past date and StreakBuddy3DOverlay opens forecast', (tester) async {
    String? openedDate;
    bool? openedFoods;

    const user = UserProfile(
      id: 1,
      name: 'Test User',
      email: 'test@example.com',
      gender: 'male',
      age: 28,
      heightCm: 175,
      weightKg: 75,
      targetWeightKg: 68,
      activityLevel: 'moderate',
      goalType: 'lose',
      bmr: 1700,
      tdee: 2500,
      dailyCalorieBudget: 2000,
      proteinBudgetG: 110,
      carbsBudgetG: 240,
      fatsBudgetG: 65,
      fibreBudgetG: 30,
      waterGoalMl: 2500,
      stepsGoal: 8000,
      sleepGoalHours: 8,
      mealBudgets: [],
    );

    final snap = GamificationEngine.evaluate(
      user: user,
      summary: null,
      trackers: null,
      streaks: const StreakSummary(currentStreakDays: 3, totalLoggedDays: 5),
      history: const [
        HistoryDay(diaryDate: '2026-12-11', calories: 1850, protein: 100, fats: 55, carbs: 220, fibre: 25, entryCount: 4),
      ],
      todayIso: '2026-12-12',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              ProfileTab(
                api: ApiClient(client: MockClient((_) async => http.Response('{}', 200))),
                user: user,
                themeController: ThemeController(),
                history: const [
                  HistoryDay(diaryDate: '2026-12-11', calories: 1850, protein: 100, fats: 55, carbs: 220, fibre: 25, entryCount: 4),
                ],
                gamification: snap,
                onSelectHistoryDate: (d, {bool openFoods = false}) {
                  openedDate = d;
                  openedFoods = openFoods;
                },
                onProfileUpdated: (_) {},
                onLoggedOut: () {},
              ),
              Positioned(
                right: 12,
                bottom: 12,
                child: StreakBuddy3DOverlay(
                  snapshot: snap,
                  onQuickLogFood: () {},
                  onOpenDiary: () {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.scrollUntilVisible(
      find.text('2026-12-11'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('2026-12-11'));
    await tester.pump();
    expect(openedDate, '2026-12-11');
    expect(openedFoods, isFalse);

    await tester.tap(find.text('3d'));
    await tester.pump();
    expect(find.text('3-Day Streak Active!'), findsOneWidget);
  });

  testWidgets('DiaryTab shows separate workout, walking, food eaten, and remaining food budget on Home', (tester) async {
    const summary = DailySummary(
      date: '2026-12-18',
      budgetCalories: 2000,
      budgetProteinG: 120,
      budgetCarbsG: 220,
      budgetFatsG: 65,
      budgetFibreG: 30,
      consumedCalories: 1200,
      consumedProtein: 75,
      consumedFats: 35,
      consumedCarbs: 140,
      consumedFibre: 18,
      workoutBurnedCalories: 320,
      stepsBurnedCalories: 140,
      totalBurnedCalories: 460,
      netCalories: 740,
      remainingCalories: 1260,
      pfcf: PfcfRatio(proteinPct: 25, carbsPct: 50, fatsPct: 25, fibrePct: 10),
      meals: [],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeController().buildTheme(Brightness.light),
        home: Scaffold(
          body: DiaryTab(
            userName: 'Rohan',
            summary: summary,
            workouts: const [],
            loading: false,
            selectedDate: '2026-12-18',
            onRefresh: () {},
            onOpenWorkouts: () {},
            onUpdateQuantity: (_, _) async {},
            onDeleteEntry: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Food Eaten'), findsOneWidget);
    expect(find.text('Base Budget'), findsOneWidget);
    expect(find.text('2000 kcal'), findsOneWidget);
    expect(find.text('+ Workout Burn'), findsOneWidget);
    expect(find.text('+320 kcal'), findsOneWidget);
    expect(find.text('+ Walking Burn'), findsOneWidget);
    expect(find.text('+140 kcal'), findsOneWidget);
    expect(find.text('- Food Eaten'), findsOneWidget);
    expect(find.text('-1200 kcal'), findsOneWidget);
    expect(find.text('Can Spend on Food'), findsOneWidget);
    expect(find.text('1260 / 2460 kcal'), findsOneWidget);
    expect(find.text('1260 kcal left'), findsOneWidget);
  });

  testWidgets('ProfileTab Delete Account & Data confirms and invokes DELETE /api/v1/auth/account', (tester) async {
    bool deleteCalled = false;
    bool loggedOut = false;

    const user = UserProfile(
      id: 1,
      name: 'Test User',
      email: 'test@example.com',
      gender: 'male',
      age: 28,
      heightCm: 175,
      weightKg: 75,
      targetWeightKg: 68,
      activityLevel: 'moderate',
      goalType: 'lose',
      bmr: 1700,
      tdee: 2500,
      dailyCalorieBudget: 2000,
      proteinBudgetG: 110,
      carbsBudgetG: 240,
      fatsBudgetG: 65,
      fibreBudgetG: 30,
      waterGoalMl: 2500,
      stepsGoal: 8000,
      sleepGoalHours: 8,
      mealBudgets: [],
    );

    final mockApi = ApiClient(
      client: MockClient((req) async {
        if (req.method == 'DELETE' && req.url.path.endsWith('/auth/account')) {
          deleteCalled = true;
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        return http.Response('{}', 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeController().buildTheme(Brightness.light),
        home: Scaffold(
          body: ProfileTab(
            api: mockApi,
            user: user,
            themeController: ThemeController(),
            history: const [],
            onProfileUpdated: (_) {},
            onLoggedOut: () => loggedOut = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Delete Account & Data'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Privacy Policy'), findsOneWidget);
    await tester.tap(find.text('Delete Account & Data'));
    await tester.pumpAndSettle();

    expect(find.text('Delete Account & Data?'), findsOneWidget);
    await tester.tap(find.text('Delete Permanently'));
    await tester.pumpAndSettle();

    expect(deleteCalled, isTrue);
    expect(loggedOut, isTrue);
  });

  testWidgets('loads cached last-online user when offline on launch instead of returning to AuthScreen', (tester) async {
    SharedPreferences.setMockInitialValues({
      'access_token': 'online-jwt-token',
      'refresh_token': 'online-refresh-token',
      'cached_user_id': 42,
      'cached_user_json': jsonEncode({
        'id': 42,
        'name': 'Offline Cached User',
        'email': 'cached@example.com',
        'gender': 'male',
        'age': 29,
        'height_cm': 176,
        'weight_kg': 72,
        'target_weight_kg': 68,
        'activity_level': 'moderate',
        'goal_type': 'lose',
        'bmr': 1700,
        'tdee': 2600,
        'daily_calorie_budget': 2100,
        'protein_budget_g': 110,
        'carbs_budget_g': 250,
        'fats_budget_g': 70,
        'fibre_budget_g': 30,
        'water_goal_ml': 2500,
        'steps_goal': 8000,
        'sleep_goal_hours': 8,
        'onboarding_completed': true,
        'meal_budgets': [],
      }),
    });

    final offlineApi = ApiClient(
      client: MockClient((req) async {
        throw Exception('No internet connection');
      }),
    );

    await tester.pumpWidget(HealthifyCalorieApp(apiClient: offlineApi));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Continue Without Account (Offline)'), findsNothing);
    expect(find.text('Sign In'), findsNothing);
    expect(offlineApi.isAuthenticated, isTrue);
  });
}
