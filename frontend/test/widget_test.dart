import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:healthify_calorie_app/main.dart';
import 'package:healthify_calorie_app/models/models.dart';
import 'package:healthify_calorie_app/screens/calculator_tab.dart';
import 'package:healthify_calorie_app/screens/home_screen.dart';
import 'package:healthify_calorie_app/screens/onboarding_screen.dart';
import 'package:healthify_calorie_app/screens/workouts_tab.dart';
import 'package:healthify_calorie_app/services/api_client.dart';
import 'package:healthify_calorie_app/services/barcode_image_reader.dart';
import 'package:healthify_calorie_app/theme/app_theme.dart';
import 'package:healthify_calorie_app/widgets/calorie_widgets.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('renders branded NutriPulse auth screen without server switcher UI', (tester) async {
    await tester.pumpWidget(const HealthifyCalorieApp());
    await tester.pumpAndSettle();

    expect(find.text('NutriPulse'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
    expect(find.text('Sign Up'), findsOneWidget);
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
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.text('Daily Micronutrients'), findsOneWidget);

    // Switch to Foods -> verify complete unwrapped food name, Diet Plan, and Snap Photo
    await tester.tap(find.text('Foods').last);
    await tester.pumpAndSettle();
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

    // Switch to Workouts -> verify Push / Pull / Legs / Upper / Down (Lower) splits
    await tester.tap(find.text('Workouts').last);
    await tester.pumpAndSettle();
    for (final splitLabel in ['Push', 'Pull', 'Legs', 'Upper', 'Down (Lower)']) {
      expect(find.text(splitLabel), findsOneWidget);
    }

    // Web/Desktop viewport (1280x800) -> NavigationRail
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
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
}
