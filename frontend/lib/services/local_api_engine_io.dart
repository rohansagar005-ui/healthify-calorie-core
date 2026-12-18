import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'local_api_exception.dart';

class _MealMeta {
  final String mealType;
  final int mealTypeInt;
  final String displayName;
  final double defaultPercent;

  const _MealMeta(this.mealType, this.mealTypeInt, this.displayName, this.defaultPercent);
}

class _SplitExerciseSpec {
  final int workoutId;
  final int sets;
  final int reps;
  final int durationMins;
  final String note;

  const _SplitExerciseSpec({
    required this.workoutId,
    required this.sets,
    required this.reps,
    required this.durationMins,
    required this.note,
  });
}

class _WorkoutSplitSpec {
  final String key;
  final String title;
  final String subtitle;
  final List<String> targetMuscles;
  final List<_SplitExerciseSpec> exercises;

  const _WorkoutSplitSpec({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.targetMuscles,
    required this.exercises,
  });
}

class LocalApiEngine {
  Database? _foodsDb;
  Database? _appDb;
  bool _initialized = false;
  Future<void>? _initFuture;
  List<dynamic>? _yogaCache;

  static const List<_MealMeta> _mealTypes = [
    _MealMeta('B', 0, 'Breakfast', 0.25),
    _MealMeta('SM', 1, 'Morning Snack', 0.10),
    _MealMeta('L', 2, 'Lunch', 0.30),
    _MealMeta('S', 3, 'Evening Snack', 0.10),
    _MealMeta('D', 4, 'Dinner', 0.25),
  ];

  static const Map<String, double> _activityMultipliers = {
    'sedentary': 1.2,
    'light': 1.375,
    'moderate': 1.55,
    'active': 1.725,
    'very_active': 1.9,
  };

  static const Map<String, int> _goalAdjustments = {
    'lose': -500,
    'mild_lose': -250,
    'maintain': 0,
    'gain': 300,
  };

  static const Map<String, double> _microTargets = {
    'sugar': 36,
    'saturated_fats': 20,
    'cholesterol': 300,
    'sodium': 2300,
    'calcium': 1000,
    'iron': 18,
    'vitamin_c': 90,
    'vitamin_a': 900,
    'magnesium': 400,
    'zinc': 11,
  };

  static const List<_WorkoutSplitSpec> _splits = [
    _WorkoutSplitSpec(
      key: 'push',
      title: 'Push',
      subtitle: 'Chest, Shoulders & Triceps',
      targetMuscles: ['Chest', 'Front/Side Delts', 'Triceps'],
      exercises: [
        _SplitExerciseSpec(workoutId: 608, sets: 4, reps: 10, durationMins: 15, note: 'Flat compound press'),
        _SplitExerciseSpec(workoutId: 632, sets: 3, reps: 10, durationMins: 12, note: 'Overhead shoulder strength'),
        _SplitExerciseSpec(workoutId: 15, sets: 3, reps: 15, durationMins: 8, note: 'Bodyweight chest finisher'),
        _SplitExerciseSpec(workoutId: 329, sets: 3, reps: 12, durationMins: 10, note: 'Triceps isolation'),
      ],
    ),
    _WorkoutSplitSpec(
      key: 'pull',
      title: 'Pull',
      subtitle: 'Back, Biceps & Rear Delts',
      targetMuscles: ['Lats', 'Mid Back', 'Biceps'],
      exercises: [
        _SplitExerciseSpec(workoutId: 2365, sets: 4, reps: 10, durationMins: 12, note: 'Lat width & pull control'),
        _SplitExerciseSpec(workoutId: 117, sets: 3, reps: 8, durationMins: 10, note: 'Bodyweight vertical pull'),
        _SplitExerciseSpec(workoutId: 34, sets: 1, reps: 0, durationMins: 12, note: 'Horizontal pull & cardio'),
        _SplitExerciseSpec(workoutId: 333, sets: 3, reps: 12, durationMins: 10, note: 'Biceps hypertrophy'),
      ],
    ),
    _WorkoutSplitSpec(
      key: 'legs',
      title: 'Legs',
      subtitle: 'Quads, Hamstrings & Calves',
      targetMuscles: ['Quads', 'Glutes', 'Calves'],
      exercises: [
        _SplitExerciseSpec(workoutId: 664, sets: 4, reps: 8, durationMins: 15, note: 'Primary lower compound'),
        _SplitExerciseSpec(workoutId: 670, sets: 3, reps: 10, durationMins: 10, note: 'Unilateral leg drive'),
        _SplitExerciseSpec(workoutId: 820, sets: 3, reps: 12, durationMins: 10, note: 'Quad hypertrophy press'),
        _SplitExerciseSpec(workoutId: 694, sets: 4, reps: 15, durationMins: 8, note: 'Standing calf raises'),
      ],
    ),
    _WorkoutSplitSpec(
      key: 'upper',
      title: 'Upper',
      subtitle: 'Full Upper Body Strength',
      targetMuscles: ['Chest', 'Back', 'Shoulders', 'Arms'],
      exercises: [
        _SplitExerciseSpec(workoutId: 608, sets: 3, reps: 10, durationMins: 12, note: 'Chest press'),
        _SplitExerciseSpec(workoutId: 2365, sets: 3, reps: 10, durationMins: 12, note: 'Lat pulldown'),
        _SplitExerciseSpec(workoutId: 632, sets: 3, reps: 10, durationMins: 10, note: 'Shoulder press'),
        _SplitExerciseSpec(workoutId: 334, sets: 3, reps: 12, durationMins: 8, note: 'Biceps superset'),
        _SplitExerciseSpec(workoutId: 330, sets: 3, reps: 12, durationMins: 8, note: 'Triceps superset'),
      ],
    ),
    _WorkoutSplitSpec(
      key: 'down',
      title: 'Down (Lower)',
      subtitle: 'Posterior Chain, Legs & Core',
      targetMuscles: ['Hamstrings', 'Glutes', 'Quads', 'Core'],
      exercises: [
        _SplitExerciseSpec(workoutId: 628, sets: 4, reps: 6, durationMins: 15, note: 'Posterior chain hinge'),
        _SplitExerciseSpec(workoutId: 118, sets: 3, reps: 15, durationMins: 10, note: 'Squat volume'),
        _SplitExerciseSpec(workoutId: 116, sets: 3, reps: 12, durationMins: 10, note: 'Dynamic lunges'),
        _SplitExerciseSpec(workoutId: 774, sets: 3, reps: 15, durationMins: 7, note: 'Dumbbell calf raises'),
        _SplitExerciseSpec(workoutId: 278, sets: 3, reps: 15, durationMins: 8, note: 'Core stability finisher'),
      ],
    ),
    _WorkoutSplitSpec(
      key: 'full_body',
      title: 'Full Body',
      subtitle: 'Balanced Compound Strength & Core',
      targetMuscles: ['Legs', 'Chest', 'Back', 'Shoulders', 'Core'],
      exercises: [
        _SplitExerciseSpec(workoutId: 664, sets: 3, reps: 8, durationMins: 12, note: 'Lower body compound'),
        _SplitExerciseSpec(workoutId: 608, sets: 3, reps: 10, durationMins: 12, note: 'Horizontal chest push'),
        _SplitExerciseSpec(workoutId: 2365, sets: 3, reps: 10, durationMins: 10, note: 'Vertical back pull'),
        _SplitExerciseSpec(workoutId: 632, sets: 3, reps: 10, durationMins: 10, note: 'Overhead shoulder press'),
        _SplitExerciseSpec(workoutId: 278, sets: 3, reps: 15, durationMins: 6, note: 'Core finisher'),
      ],
    ),
    _WorkoutSplitSpec(
      key: 'arms_core',
      title: 'Arms & Core',
      subtitle: 'Biceps, Triceps, Dips & Abs',
      targetMuscles: ['Biceps', 'Triceps', 'Abs', 'Obliques'],
      exercises: [
        _SplitExerciseSpec(workoutId: 333, sets: 4, reps: 12, durationMins: 10, note: 'Barbell/Dumbbell curls'),
        _SplitExerciseSpec(workoutId: 329, sets: 4, reps: 12, durationMins: 10, note: 'Overhead triceps extension'),
        _SplitExerciseSpec(workoutId: 120, sets: 3, reps: 10, durationMins: 8, note: 'Bodyweight dips'),
        _SplitExerciseSpec(workoutId: 14, sets: 3, reps: 20, durationMins: 8, note: 'Controlled crunches'),
        _SplitExerciseSpec(workoutId: 271, sets: 3, reps: 12, durationMins: 8, note: 'Oblique side plank hold'),
      ],
    ),
    _WorkoutSplitSpec(
      key: 'hiit_burn',
      title: 'HIIT & Fat Burn',
      subtitle: 'High-Output Conditioning & Cardio',
      targetMuscles: ['Cardio', 'Full Body', 'Core'],
      exercises: [
        _SplitExerciseSpec(workoutId: 57, sets: 4, reps: 0, durationMins: 10, note: 'High-tempo rope skipping'),
        _SplitExerciseSpec(workoutId: 123, sets: 4, reps: 15, durationMins: 12, note: 'Calisthenics circuit'),
        _SplitExerciseSpec(workoutId: 36, sets: 1, reps: 0, durationMins: 15, note: 'Steady aerobic run'),
        _SplitExerciseSpec(workoutId: 278, sets: 3, reps: 15, durationMins: 8, note: 'Plank tucks finisher'),
      ],
    ),
    _WorkoutSplitSpec(
      key: 'yoga_mobility',
      title: 'Yoga & Mobility',
      subtitle: 'Flexibility, Breath & Core Balance',
      targetMuscles: ['Mobility', 'Spine', 'Core', 'Recovery'],
      exercises: [
        _SplitExerciseSpec(workoutId: 52, sets: 3, reps: 6, durationMins: 12, note: 'Surya Namaskar flow'),
        _SplitExerciseSpec(workoutId: 50, sets: 1, reps: 0, durationMins: 15, note: 'Dynamic Power Yoga'),
        _SplitExerciseSpec(workoutId: 49, sets: 1, reps: 0, durationMins: 12, note: 'Restorative Hatha Yoga'),
        _SplitExerciseSpec(workoutId: 271, sets: 2, reps: 10, durationMins: 6, note: 'Side plank balance'),
      ],
    ),
  ];

  Future<void> init() {
    if (_initialized) return Future.value();
    return _initFuture ??= _doInit();
  }

  Future<void> _doInit() async {
    final dbDir = await getDatabasesPath();
    await Directory(dbDir).create(recursive: true);

    final foodsPath = p.join(dbDir, 'healthify_foods.db');
    final foodsFile = File(foodsPath);
    if (!await foodsFile.exists() || await foodsFile.length() < 100000) {
      final data = await rootBundle.load('assets/data/healthify_foods.db');
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final tmpFile = File('$foodsPath.tmp');
      await tmpFile.writeAsBytes(bytes, flush: true);
      await tmpFile.rename(foodsPath);
    }

    _foodsDb = await openDatabase(foodsPath, readOnly: true);

    final appPath = p.join(dbDir, 'healthify_app.db');
    _appDb = await openDatabase(
      appPath,
      version: 3,
      onCreate: (db, _) async {
        await _createSchema(db);
      },
      onUpgrade: (db, _, _) async {
        await _createSchema(db);
      },
    );
    await _ensureExtraColumns(_appDb!);
    _initialized = true;
  }

  Future<void> _createSchema(Database db) async {
    const statements = [
      '''CREATE TABLE IF NOT EXISTS users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        email TEXT UNIQUE,
        phone TEXT UNIQUE,
        password_hash TEXT,
        gender TEXT NOT NULL DEFAULT 'male',
        age INTEGER NOT NULL DEFAULT 28,
        height_cm REAL NOT NULL DEFAULT 170,
        weight_kg REAL NOT NULL DEFAULT 70,
        target_weight_kg REAL NOT NULL DEFAULT 65,
        activity_level TEXT NOT NULL DEFAULT 'moderate',
        goal_type TEXT NOT NULL DEFAULT 'maintain',
        bmr REAL NOT NULL DEFAULT 1649,
        tdee REAL NOT NULL DEFAULT 2556,
        daily_calorie_budget INTEGER NOT NULL DEFAULT 2000,
        protein_budget_g REAL NOT NULL DEFAULT 100,
        carbs_budget_g REAL NOT NULL DEFAULT 250,
        fats_budget_g REAL NOT NULL DEFAULT 67,
        fibre_budget_g REAL NOT NULL DEFAULT 28,
        water_goal_ml INTEGER NOT NULL DEFAULT 2500,
        steps_goal INTEGER NOT NULL DEFAULT 8000,
        sleep_goal_hours REAL NOT NULL DEFAULT 8.0,
        onboarding_completed INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL DEFAULT (datetime('now')),
        updated_at TEXT NOT NULL DEFAULT (datetime('now'))
      )''',
      '''CREATE TABLE IF NOT EXISTS otp_codes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        identifier TEXT NOT NULL,
        code TEXT NOT NULL,
        expires_at TEXT NOT NULL,
        used INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL DEFAULT (datetime('now'))
      )''',
      '''CREATE TABLE IF NOT EXISTS user_meal_preferences (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        meal_type TEXT NOT NULL,
        meal_type_int INTEGER NOT NULL,
        display_name TEXT NOT NULL,
        calories INTEGER NOT NULL,
        calories_percent REAL NOT NULL,
        protein_budget REAL NOT NULL,
        carbs_budget REAL NOT NULL,
        fats_budget REAL NOT NULL,
        fibre_budget REAL NOT NULL,
        UNIQUE(user_id, meal_type_int)
      )''',
      '''CREATE TABLE IF NOT EXISTS custom_foods (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        food_name TEXT NOT NULL,
        food_category TEXT NOT NULL DEFAULT 'C',
        calories REAL NOT NULL DEFAULT 0,
        protein REAL NOT NULL DEFAULT 0,
        fats REAL NOT NULL DEFAULT 0,
        carbs REAL NOT NULL DEFAULT 0,
        fibre REAL NOT NULL DEFAULT 0,
        sugar REAL DEFAULT NULL,
        saturated_fats REAL DEFAULT NULL,
        cholesterol REAL DEFAULT NULL,
        sodium REAL DEFAULT NULL,
        calcium REAL DEFAULT NULL,
        iron REAL DEFAULT NULL,
        vitamin_c REAL DEFAULT NULL,
        vitamin_a REAL DEFAULT NULL,
        magnesium REAL DEFAULT NULL,
        zinc REAL DEFAULT NULL,
        measure_name TEXT NOT NULL DEFAULT 'serve',
        measure_weight REAL NOT NULL DEFAULT 100,
        created_at TEXT NOT NULL DEFAULT (datetime('now'))
      )''',
      '''CREATE TABLE IF NOT EXISTS food_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        diary_date TEXT NOT NULL,
        meal_type TEXT NOT NULL,
        meal_type_int INTEGER NOT NULL,
        food_id INTEGER NOT NULL,
        is_custom_food INTEGER NOT NULL DEFAULT 0,
        food_name TEXT NOT NULL,
        measure_id INTEGER,
        measure_name TEXT NOT NULL,
        measure_weight REAL NOT NULL,
        quantity REAL NOT NULL,
        calories REAL NOT NULL DEFAULT 0,
        protein REAL NOT NULL DEFAULT 0,
        fats REAL NOT NULL DEFAULT 0,
        carbs REAL NOT NULL DEFAULT 0,
        fibre REAL NOT NULL DEFAULT 0,
        sugar REAL NOT NULL DEFAULT 0,
        saturated_fats REAL NOT NULL DEFAULT 0,
        cholesterol REAL NOT NULL DEFAULT 0,
        sodium REAL NOT NULL DEFAULT 0,
        calcium REAL NOT NULL DEFAULT 0,
        iron REAL NOT NULL DEFAULT 0,
        vitamin_c REAL NOT NULL DEFAULT 0,
        vitamin_a REAL NOT NULL DEFAULT 0,
        magnesium REAL NOT NULL DEFAULT 0,
        zinc REAL NOT NULL DEFAULT 0,
        consumed_at TEXT NOT NULL DEFAULT (datetime('now')),
        created_at TEXT NOT NULL DEFAULT (datetime('now'))
      )''',
      '''CREATE TABLE IF NOT EXISTS my_meals (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        meal_type TEXT NOT NULL DEFAULT 'L',
        items_json TEXT NOT NULL,
        total_calories REAL NOT NULL DEFAULT 0,
        total_protein REAL NOT NULL DEFAULT 0,
        total_fats REAL NOT NULL DEFAULT 0,
        total_carbs REAL NOT NULL DEFAULT 0,
        total_fibre REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL DEFAULT (datetime('now'))
      )''',
      '''CREATE TABLE IF NOT EXISTS workout_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        diary_date TEXT NOT NULL,
        workout_id INTEGER NOT NULL,
        workout_name TEXT NOT NULL,
        level TEXT NOT NULL DEFAULT '',
        category TEXT NOT NULL DEFAULT '',
        duration_mins REAL NOT NULL DEFAULT 0,
        distance_km REAL NOT NULL DEFAULT 0,
        reps INTEGER NOT NULL DEFAULT 0,
        met REAL NOT NULL DEFAULT 0,
        calories_burned REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL DEFAULT (datetime('now'))
      )''',
      '''CREATE TABLE IF NOT EXISTS water_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        diary_date TEXT NOT NULL,
        amount_ml INTEGER NOT NULL DEFAULT 0,
        goal_ml INTEGER NOT NULL DEFAULT 2500,
        updated_at TEXT NOT NULL DEFAULT (datetime('now')),
        UNIQUE(user_id, diary_date)
      )''',
      '''CREATE TABLE IF NOT EXISTS weight_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        diary_date TEXT NOT NULL,
        weight_kg REAL NOT NULL,
        bmi REAL NOT NULL DEFAULT 0,
        note TEXT DEFAULT '',
        created_at TEXT NOT NULL DEFAULT (datetime('now')),
        UNIQUE(user_id, diary_date)
      )''',
      '''CREATE TABLE IF NOT EXISTS sleep_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        diary_date TEXT NOT NULL,
        duration_hours REAL NOT NULL DEFAULT 0,
        bed_time TEXT DEFAULT '23:00',
        wake_time TEXT DEFAULT '07:00',
        quality TEXT DEFAULT 'Good',
        updated_at TEXT NOT NULL DEFAULT (datetime('now')),
        UNIQUE(user_id, diary_date)
      )''',
      '''CREATE TABLE IF NOT EXISTS steps_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        diary_date TEXT NOT NULL,
        steps INTEGER NOT NULL DEFAULT 0,
        goal_steps INTEGER NOT NULL DEFAULT 8000,
        distance_km REAL NOT NULL DEFAULT 0,
        calories_burned REAL NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL DEFAULT (datetime('now')),
        UNIQUE(user_id, diary_date)
      )''',
      '''CREATE TABLE IF NOT EXISTS fasting_sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        plan_name TEXT NOT NULL DEFAULT '16:8',
        fasting_hours INTEGER NOT NULL DEFAULT 16,
        eating_hours INTEGER NOT NULL DEFAULT 8,
        started_at TEXT NOT NULL,
        target_end_at TEXT NOT NULL,
        ended_at TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        is_goal_met INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL DEFAULT (datetime('now'))
      )''',
      '''CREATE TABLE IF NOT EXISTS progress_photos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        diary_date TEXT NOT NULL,
        image_base64 TEXT NOT NULL,
        weight_kg REAL DEFAULT NULL,
        note TEXT DEFAULT '',
        created_at TEXT NOT NULL DEFAULT (datetime('now'))
      )''',
      '''CREATE TABLE IF NOT EXISTS local_state (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS food_history_cache (
        user_id INTEGER NOT NULL,
        diary_date TEXT NOT NULL,
        calories REAL NOT NULL DEFAULT 0,
        protein REAL NOT NULL DEFAULT 0,
        fats REAL NOT NULL DEFAULT 0,
        carbs REAL NOT NULL DEFAULT 0,
        fibre REAL NOT NULL DEFAULT 0,
        entry_count INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (user_id, diary_date)
      )''',
      '''CREATE TABLE IF NOT EXISTS endpoint_cache (
        user_id INTEGER NOT NULL,
        cache_key TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        updated_at TEXT NOT NULL DEFAULT (datetime('now')),
        PRIMARY KEY (user_id, cache_key)
      )''',
      '''CREATE TABLE IF NOT EXISTS pending_sync_ops (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        method TEXT NOT NULL,
        path TEXT NOT NULL,
        body_json TEXT NOT NULL,
        local_id INTEGER,
        entity_type TEXT,
        created_at TEXT NOT NULL DEFAULT (datetime('now'))
      )''',
    ];
    for (final sql in statements) {
      await db.execute(sql);
    }
  }

  Future<void> _ensureExtraColumns(Database db) async {
    const microCols = [
      'sugar',
      'saturated_fats',
      'cholesterol',
      'sodium',
      'calcium',
      'iron',
      'vitamin_c',
      'vitamin_a',
      'magnesium',
      'zinc',
    ];
    Future<void> ensure(String table, List<List<String>> defs) async {
      final cols = await db.rawQuery('PRAGMA table_info($table)');
      final names = cols.map((c) => c['name']?.toString()).toSet();
      for (final d in defs) {
        if (!names.contains(d[0])) {
          await db.execute('ALTER TABLE $table ADD COLUMN ${d[0]} ${d[1]}');
        }
      }
    }

    await ensure('food_logs', microCols.map((c) => [c, 'REAL NOT NULL DEFAULT 0']).toList());
    await ensure('custom_foods', microCols.map((c) => [c, 'REAL DEFAULT NULL']).toList());
    await ensure('users', [
      ['onboarding_completed', 'INTEGER NOT NULL DEFAULT 1'],
    ]);
  }

  Future<String?> _getLocalState(String key) async {
    final rows = await _appDb!.query('local_state', where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isNotEmpty ? rows.first['value']?.toString() : null;
  }

  Future<void> _setLocalState(String key, String value) async {
    await _appDb!.insert(
      'local_state',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> _nextLocalId() async {
    final raw = await _getLocalState('next_local_id');
    final curr = int.tryParse(raw ?? '') ?? -1;
    final next = curr <= -1 ? curr : -1;
    await _setLocalState('next_local_id', '${next - 1}');
    return next;
  }

  static double _round2(dynamic n) => ((_num(n) * 100).round()) / 100.0;

  static double _num(dynamic v, [double fallback = 0]) {
    if (v == null) return fallback;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? fallback;
  }

  static String _todayIso() => DateTime.now().toIso8601String().substring(0, 10);

  static String _hashPassword(String raw) {
    final digest = sha256.convert(utf8.encode('hfc_local_salt::$raw')).toString();
    return 'sha256:$digest';
  }

  static bool _verifyPassword(String raw, String? stored) {
    if (stored == null) return false;
    return stored == _hashPassword(raw);
  }

  static Map<String, String> _issueTokens(int userId) {
    final token = 'local:$userId:${sha256.convert(utf8.encode('u:$userId')).toString().substring(0, 12)}';
    return {'access_token': token, 'refresh_token': 'refresh:$token', 'token_type': 'Bearer'};
  }

  static double _factored(dynamic basePer100g, double quantity, double measureWeight) {
    if (measureWeight <= 0 || quantity <= 0) return 0;
    return (_num(basePer100g) * quantity * measureWeight) / 100.0;
  }

  static Map<String, dynamic> _pfcf(double p, double f, double c, double fib) {
    final pCal = p * 4.0;
    final fCal = f * 9.0;
    final cCal = c * 4.0;
    final fibCal = fib * 4.0;
    final total = pCal + fCal + cCal;
    if (total <= 0) {
      return {
        'percentages': {'protein': 0, 'fats': 0, 'carbs': 0, 'fibre': 0},
        'balance': {'protein': null, 'fats': null, 'carbs': null, 'fibre': null},
      };
    }
    final pPct = (pCal / total) * 100.0;
    final fPct = (fCal / total) * 100.0;
    final cPct = (cCal / total) * 100.0;
    final fibPct = (fibCal / total) * 100.0;

    String? classify(double pct, double lowMax, double highMin) {
      if (pct <= 0) return null;
      if (pct < lowMax) return 'LOW';
      if (pct > highMin) return 'HIGH';
      return 'BALANCED';
    }

    return {
      'percentages': {
        'protein': _round2(pPct),
        'fats': _round2(fPct),
        'carbs': _round2(cPct),
        'fibre': _round2(fibPct),
      },
      'balance': {
        'protein': classify(pPct, 15.0, 25.0),
        'fats': classify(fPct, 25.0, 35.0),
        'carbs': classify(cPct, 45.0, 55.0),
        'fibre': classify(fibPct, 10.0, 20.0),
      },
    };
  }

  static Map<String, dynamic> _resolveMicros(Map<String, dynamic> food) {
    const keys = [
      'sugar',
      'saturated_fats',
      'cholesterol',
      'sodium',
      'calcium',
      'iron',
      'vitamin_c',
      'vitamin_a',
      'magnesium',
      'zinc',
    ];
    final hasExplicit = keys.any((k) => food[k] != null);
    if (hasExplicit) {
      return {for (final k in keys) k: _round2(food[k]), 'is_estimated': false};
    }

    final name = (food['food_name'] ?? '').toString().toLowerCase();
    final cat = (food['food_category'] ?? 'I').toString().toUpperCase();
    final p = _num(food['protein']);
    final f = _num(food['fats']);
    final c = _num(food['carbs']);
    final fib = _num(food['fibre']);

    final isDairy = RegExp(r'milk|curd|yogurt|paneer|cheese|butter|ghee|lassi|khoya|cream').hasMatch(name);
    final isAnimal = RegExp(r'egg|chicken|fish|mutton|prawn|salmon|tuna|meat|lamb|turkey').hasMatch(name);
    final isVegOrFruit = RegExp(r'spinach|palak|broccoli|carrot|tomato|orange|lemon|apple|banana|mango|berry|salad|greens|kale|pepper|guava|amla').hasMatch(name);
    final isSweet = RegExp(r'cake|sweet|sugar|jam|tart|chocolate|cookie|biscuit|ice cream|halwa|laddu|gulab|juice|cola').hasMatch(name);
    final isPackagedOrRest = cat == 'PF' || cat == 'RF' || cat == 'R';

    final sugar = isSweet
        ? math.max(0.0, c * 0.65)
        : isVegOrFruit
            ? math.max(0.0, (c - fib) * 0.45)
            : math.max(0.0, (c - fib) * 0.12);
    final satFat = (isDairy || isAnimal) ? f * 0.55 : f * 0.25;
    final chol = isAnimal
        ? (name.contains('egg') ? 370.0 : 65.0 + p * 1.2)
        : isDairy
            ? math.min(120.0, f * 3.0)
            : 0.0;
    final sodium = isPackagedOrRest ? 240.0 + f * 8 + p * 6 : isDairy ? 55.0 : 28.0 + p * 3;
    final calcium = isDairy ? 140.0 + p * 14 : isVegOrFruit ? 45.0 + fib * 8 : 18.0 + p * 1.5 + fib * 4;
    final iron = isVegOrFruit || RegExp(r'dal|lentil|chickpea|rajma|bean|oats|ragi|parantha|roti').hasMatch(name)
        ? 1.1 + fib * 0.35 + p * 0.12
        : isAnimal
            ? 1.4 + p * 0.08
            : 0.4 + fib * 0.2;
    final vitC = isVegOrFruit ? 18.0 + fib * 4.5 : (cat == 'I' && fib > 1) ? 6.0 + fib * 1.5 : 1.5;
    final vitA = isDairy ? 45.0 + f * 8 : isVegOrFruit ? 90.0 + fib * 12 : isAnimal ? 35.0 : 8.0;
    final mag = 12.0 + fib * 8 + p * 1.8;
    final zinc = isAnimal ? 1.5 + p * 0.12 : 0.35 + p * 0.09 + fib * 0.12;

    return {
      'sugar': _round2(sugar),
      'saturated_fats': _round2(satFat),
      'cholesterol': _round2(chol),
      'sodium': _round2(sodium),
      'calcium': _round2(calcium),
      'iron': _round2(iron),
      'vitamin_c': _round2(vitC),
      'vitamin_a': _round2(vitA),
      'magnesium': _round2(mag),
      'zinc': _round2(zinc),
      'is_estimated': true,
    };
  }

  static Map<String, dynamic> _calcFoodNutrition(Map<String, dynamic> food, double qty, double measureWeight) {
    final cal = _round2(_factored(food['calories'], qty, measureWeight));
    final p = _round2(_factored(food['protein'], qty, measureWeight));
    final f = _round2(_factored(food['fats'], qty, measureWeight));
    final c = _round2(_factored(food['carbs'], qty, measureWeight));
    final fib = _round2(_factored(food['fibre'], qty, measureWeight));
    final m100 = _resolveMicros(food);

    return {
      'calories': cal,
      'protein': p,
      'fats': f,
      'carbs': c,
      'fibre': fib,
      'totalGrams': _round2(qty * measureWeight),
      'micros': {
        for (final k in _microTargets.keys) k: _round2(_factored(m100[k], qty, measureWeight)),
        'is_estimated': m100['is_estimated'],
      },
      'micro_targets': _microTargets,
      'pfcf': _pfcf(p, f, c, fib),
    };
  }

  static double _computeRmr(String gender, int age, double heightCm, double weightKg) {
    final offset = gender.toLowerCase() == 'female' ? -161.0 : 5.0;
    return 10 * weightKg + 6.25 * heightCm - 5 * age + offset;
  }

  static Map<String, dynamic> _calcBudget({
    required String gender,
    required int age,
    required double heightCm,
    required double weightKg,
    required String activityLevel,
    required String goalType,
    int? customCalorieBudget,
  }) {
    final bmr = _computeRmr(gender, age, heightCm, weightKg).round();
    final mult = _activityMultipliers[activityLevel] ?? 1.55;
    final tdee = (bmr * mult).round();
    final delta = _goalAdjustments[goalType] ?? 0;
    final rawTarget = customCalorieBudget ?? (tdee + delta);
    final dailyBudget = math.max(1200, rawTarget);
    final pG = _round2((dailyBudget * 0.2) / 4);
    final cG = _round2((dailyBudget * 0.5) / 4);
    final fG = _round2((dailyBudget * 0.3) / 9);
    final fibG = _round2((dailyBudget / 1000.0) * 14);

    final mealBudgets = _mealTypes.map((m) {
      return {
        'mealType': m.mealType,
        'mealTypeInt': m.mealTypeInt,
        'displayName': m.displayName,
        'caloriesPercent': m.defaultPercent * 100,
        'calories': (dailyBudget * m.defaultPercent).round(),
        'proteinBudget': _round2(pG * m.defaultPercent),
        'carbsBudget': _round2(cG * m.defaultPercent),
        'fatsBudget': _round2(fG * m.defaultPercent),
        'fibreBudget': _round2(fibG * m.defaultPercent),
      };
    }).toList();

    return {
      'bmr': bmr,
      'tdee': tdee,
      'dailyCalorieBudget': dailyBudget,
      'proteinBudgetG': pG,
      'carbsBudgetG': cG,
      'fatsBudgetG': fG,
      'fibreBudgetG': fibG,
      'mealBudgets': mealBudgets,
    };
  }

  static _MealMeta _resolveMeal(dynamic input) {
    final u = (input ?? 'B').toString().trim().toUpperCase();
    for (final m in _mealTypes) {
      if (m.mealType == u || m.mealTypeInt.toString() == u || m.displayName.toUpperCase() == u) {
        return m;
      }
    }
    return _mealTypes.first;
  }

  Future<void> _upsertMealBudgets(Database db, int userId, List<Map<String, dynamic>> budgets) async {
    for (final m in budgets) {
      final existing = await db.query(
        'user_meal_preferences',
        where: 'user_id = ? AND meal_type_int = ?',
        whereArgs: [userId, m['mealTypeInt']],
        limit: 1,
      );
      final values = {
        'user_id': userId,
        'meal_type': m['mealType'],
        'meal_type_int': m['mealTypeInt'],
        'display_name': m['displayName'],
        'calories': m['calories'],
        'calories_percent': m['caloriesPercent'],
        'protein_budget': m['proteinBudget'],
        'carbs_budget': m['carbsBudget'],
        'fats_budget': m['fatsBudget'],
        'fibre_budget': m['fibreBudget'],
      };
      if (existing.isEmpty) {
        await db.insert('user_meal_preferences', values);
      } else {
        await db.update('user_meal_preferences', values, where: 'id = ?', whereArgs: [existing.first['id']]);
      }
    }
  }

  Future<Map<String, dynamic>> _requireUser(String? token) async {
    int userId = 0;
    if (token != null && token.startsWith('local:')) {
      final parts = token.split(':');
      userId = int.tryParse(parts.length >= 2 ? parts[1] : '') ?? 0;
    } else {
      final activeRaw = await _getLocalState('active_user_id');
      userId = int.tryParse(activeRaw ?? '') ?? 0;
    }
    if (userId > 0) {
      final rows = await _appDb!.query('users', where: 'id = ?', whereArgs: [userId], limit: 1);
      if (rows.isNotEmpty) return rows.first;
    }
    final fallback = await _appDb!.query(
      'users',
      where: "email IS NULL OR email != 'demo@healthifycore.local'",
      orderBy: 'updated_at DESC',
      limit: 1,
    );
    if (fallback.isNotEmpty) return fallback.first;
    throw const LocalApiException(401, 'Not signed in locally');
  }

  Future<Map<String, dynamic>> _sanitizeUser(Map<String, dynamic> row) async {
    final prefs = await _appDb!.query(
      'user_meal_preferences',
      where: 'user_id = ?',
      whereArgs: [row['id']],
      orderBy: 'meal_type_int ASC',
    );
    return {
      'id': row['id'],
      'name': row['name'],
      'email': row['email'],
      'phone': row['phone'],
      'gender': row['gender'],
      'age': row['age'],
      'height_cm': row['height_cm'],
      'weight_kg': row['weight_kg'],
      'target_weight_kg': row['target_weight_kg'] ?? 65,
      'activity_level': row['activity_level'],
      'goal_type': row['goal_type'],
      'bmr': row['bmr'],
      'tdee': row['tdee'],
      'daily_calorie_budget': row['daily_calorie_budget'],
      'protein_budget_g': row['protein_budget_g'],
      'carbs_budget_g': row['carbs_budget_g'],
      'fats_budget_g': row['fats_budget_g'],
      'fibre_budget_g': row['fibre_budget_g'],
      'water_goal_ml': row['water_goal_ml'] ?? 2500,
      'steps_goal': row['steps_goal'] ?? 8000,
      'sleep_goal_hours': row['sleep_goal_hours'] ?? 8.0,
      'onboarding_completed': _num(row['onboarding_completed'], 1).toInt() != 0,
      'meal_budgets': prefs,
      'created_at': row['created_at'],
    };
  }

  Future<Map<String, dynamic>> handle(
    String method,
    String pathWithQuery, {
    Map<String, dynamic>? body,
    String? token,
  }) async {
    await init();
    final uri = Uri.parse('http://local$pathWithQuery');
    final path = uri.path;
    final q = uri.queryParameters;
    final reqBody = body ?? <String, dynamic>{};

    // Auth routes
    if (method == 'POST' && path == '/api/v1/auth/signup') {
      return _signup(reqBody);
    }
    if (method == 'POST' && path == '/api/v1/auth/login') {
      return _login(reqBody);
    }
    if (method == 'POST' && path == '/api/v1/auth/otp/send') {
      return _sendOtp(reqBody);
    }
    if (method == 'POST' && path == '/api/v1/auth/otp/verify') {
      return _verifyOtp(reqBody);
    }
    if (method == 'POST' && path == '/api/v1/auth/logout') {
      return {'ok': true};
    }

    final user = await _requireUser(token);
    final userId = _num(user['id']).toInt();

    if (method == 'GET' && path == '/api/v1/auth/me') {
      return {'user': await _sanitizeUser(user)};
    }
    if (method == 'PUT' && path == '/api/v1/auth/profile') {
      return _updateProfile(user, reqBody);
    }
    if (method == 'DELETE' && path == '/api/v1/auth/account') {
      await deleteCachedUserData(userId);
      return {'ok': true, 'deleted_user_id': userId};
    }

    // Foods
    if (method == 'GET' && path == '/api/v1/foods/search') {
      return _searchFoods(
        userId: userId,
        query: q['q'] ?? '',
        mealType: (q['meal_type'] ?? 'B').toUpperCase(),
        category: q['category']?.toUpperCase(),
        limit: int.tryParse(q['limit'] ?? '25') ?? 25,
        offset: int.tryParse(q['offset'] ?? '0') ?? 0,
      );
    }
    if (method == 'GET' && path == '/api/v1/foods/diet-plan') {
      final cached = await _getEndpointCache(userId, 'diet_plan');
      if (cached != null) return cached;
      return _getDietPlan(user);
    }
    if (method == 'GET' && path.startsWith('/api/v1/foods/barcode/')) {
      final code = path.split('/').last.replaceAll(RegExp(r'[^0-9A-Za-z]'), '').trim();
      final cached = await _getEndpointCache(userId, 'barcode:$code');
      if (cached != null) return cached;
      return _lookupBarcode(userId, code);
    }
    if (method == 'POST' && path == '/api/v1/foods/snap-analyze') {
      return _snapAnalyze(reqBody);
    }
    if (method == 'POST' && path == '/api/v1/foods/custom') {
      return _createCustomFood(userId, reqBody);
    }

    // Foodlog
    if (method == 'GET' && path == '/api/v1/foodlog/daily') {
      return _getDailyFoodLog(user, q['date'] ?? _todayIso());
    }
    if (method == 'GET' && path == '/api/v1/foodlog/history') {
      return _getHistory(userId, int.tryParse(q['days'] ?? '7') ?? 7);
    }
    if (method == 'POST' && path == '/api/v1/foodlog') {
      return _logFood(userId, reqBody);
    }
    if (method == 'PATCH' && path.startsWith('/api/v1/foodlog/')) {
      final id = int.tryParse(path.split('/').last) ?? 0;
      return _updateFoodLog(userId, id, reqBody);
    }
    if (method == 'DELETE' && path.startsWith('/api/v1/foodlog/')) {
      final id = int.tryParse(path.split('/').last) ?? 0;
      final existing = await _appDb!.query('food_logs', where: 'id = ? AND user_id = ?', whereArgs: [id, userId], limit: 1);
      await _appDb!.delete('food_logs', where: 'id = ? AND user_id = ?', whereArgs: [id, userId]);
      if (existing.isNotEmpty) {
        await _refreshHistoryCacheForDate(userId, (existing.first['diary_date'] ?? _todayIso()).toString());
      }
      return {'ok': true};
    }

    // Workouts
    if (method == 'GET' && path == '/api/v1/workouts/yoga-guidelines') {
      final cached = await _getEndpointCache(userId, 'yoga_guidelines');
      if (cached != null) return cached;
      _yogaCache ??= jsonDecode(await rootBundle.loadString('assets/data/yoga_guidelines.json')) as List<dynamic>;
      return {'items': _yogaCache};
    }
    if (method == 'GET' && path == '/api/v1/workouts/splits') {
      final cached = await _getEndpointCache(userId, 'workout_splits');
      if (cached != null) return cached;
      return _getSplits(user);
    }
    if (method == 'POST' && path.startsWith('/api/v1/workouts/splits/') && path.endsWith('/log')) {
      final segs = path.split('/');
      final key = segs.length >= 2 ? segs[segs.length - 2] : '';
      return _logSplit(user, key, reqBody);
    }
    if (method == 'GET' && path == '/api/v1/workouts/search') {
      return _searchWorkouts(userId, q['q'] ?? '', q['category'], int.tryParse(q['limit'] ?? '30') ?? 30);
    }
    if (method == 'GET' && path == '/api/v1/workouts/logs') {
      final date = (q['date'] ?? _todayIso()).substring(0, 10);
      final logs = await _appDb!.query(
        'workout_logs',
        where: 'user_id = ? AND diary_date = ?',
        whereArgs: [userId, date],
        orderBy: 'id DESC',
      );
      return {'date': date, 'logs': logs};
    }
    if (method == 'POST' && path == '/api/v1/workouts/logs') {
      return _logWorkout(user, reqBody);
    }
    if (method == 'DELETE' && path.startsWith('/api/v1/workouts/logs/')) {
      final id = int.tryParse(path.split('/').last) ?? 0;
      await _appDb!.delete('workout_logs', where: 'id = ? AND user_id = ?', whereArgs: [id, userId]);
      return {'ok': true};
    }

    // Saved meals
    if (method == 'GET' && path == '/api/v1/meals') {
      final rows = await _appDb!.query('my_meals', where: 'user_id = ?', whereArgs: [userId], orderBy: 'id DESC');
      return {
        'meals': rows.map((r) {
          final m = Map<String, dynamic>.from(r);
          m['items'] = jsonDecode((r['items_json'] ?? '[]').toString());
          return m;
        }).toList(),
      };
    }
    if (method == 'POST' && path == '/api/v1/meals') {
      return _createSavedMeal(userId, reqBody);
    }
    if (method == 'POST' && path.startsWith('/api/v1/meals/') && path.endsWith('/log')) {
      final segs = path.split('/');
      final id = int.tryParse(segs[segs.length - 2]) ?? 0;
      return _logSavedMeal(userId, id, reqBody);
    }
    if (method == 'DELETE' && path.startsWith('/api/v1/meals/')) {
      final id = int.tryParse(path.split('/').last) ?? 0;
      await _appDb!.delete('my_meals', where: 'id = ? AND user_id = ?', whereArgs: [id, userId]);
      return {'ok': true};
    }

    // Trackers
    if (method == 'GET' && path == '/api/v1/trackers/daily') {
      return _getTrackersDaily(user, (q['date'] ?? _todayIso()).substring(0, 10));
    }
    if (method == 'POST' && path == '/api/v1/trackers/water') {
      return _updateWater(user, reqBody);
    }
    if (method == 'POST' && path == '/api/v1/trackers/weight') {
      return _logWeight(user, reqBody);
    }
    if (method == 'POST' && path == '/api/v1/trackers/sleep') {
      return _logSleep(userId, reqBody);
    }
    if (method == 'POST' && path == '/api/v1/trackers/steps') {
      return _updateSteps(user, reqBody);
    }
    if (method == 'POST' && path == '/api/v1/trackers/fasting/start') {
      return _startFasting(userId, reqBody);
    }
    if (method == 'POST' && path == '/api/v1/trackers/fasting/end') {
      return _endFasting(userId);
    }
    if (method == 'GET' && path == '/api/v1/trackers/progress-photos') {
      return _getProgressPhotos(userId);
    }
    if (method == 'POST' && path == '/api/v1/trackers/progress-photos') {
      return _addProgressPhoto(userId, reqBody);
    }
    if (method == 'DELETE' && path.startsWith('/api/v1/trackers/progress-photos/')) {
      final id = int.tryParse(path.split('/').last) ?? 0;
      await _appDb!.delete('progress_photos', where: 'id = ? AND user_id = ?', whereArgs: [id, userId]);
      return {'ok': true};
    }
    if (method == 'GET' && path == '/api/v1/trackers/streaks') {
      return _getStreaks(userId);
    }

    throw LocalApiException(404, 'Offline route not found: $method $path');
  }

  Future<Map<String, dynamic>> _signup(Map<String, dynamic> b) async {
    final name = (b['name'] ?? '').toString().trim();
    final email = b['email']?.toString().trim().toLowerCase();
    final phone = b['phone']?.toString().trim();
    final password = (b['password'] ?? '').toString();
    if (name.isEmpty || ((email == null || email.isEmpty) && (phone == null || phone.isEmpty)) || password.length < 6) {
      throw const LocalApiException(400, 'Name, email/phone, and password (min 6 chars) are required');
    }
    if (email != null && email.isNotEmpty) {
      final existing = await _appDb!.query('users', where: 'email = ?', whereArgs: [email], limit: 1);
      if (existing.isNotEmpty) throw const LocalApiException(409, 'Email already registered');
    }
    final gender = (b['gender'] ?? 'male').toString();
    final age = _num(b['age'], 28).toInt();
    final heightCm = _num(b['height_cm'], 170);
    final weightKg = _num(b['weight_kg'], 70);
    final activity = (b['activity_level'] ?? 'moderate').toString();
    final goal = (b['goal_type'] ?? 'maintain').toString();
    final calc = _calcBudget(
      gender: gender,
      age: age,
      heightCm: heightCm,
      weightKg: weightKg,
      activityLevel: activity,
      goalType: goal,
    );
    final id = await _appDb!.insert('users', {
      'name': name,
      'email': email,
      'phone': phone,
      'password_hash': _hashPassword(password),
      'gender': gender,
      'age': age,
      'height_cm': heightCm,
      'weight_kg': weightKg,
      'activity_level': activity,
      'goal_type': goal,
      'bmr': calc['bmr'],
      'tdee': calc['tdee'],
      'daily_calorie_budget': calc['dailyCalorieBudget'],
      'protein_budget_g': calc['proteinBudgetG'],
      'carbs_budget_g': calc['carbsBudgetG'],
      'fats_budget_g': calc['fatsBudgetG'],
      'fibre_budget_g': calc['fibreBudgetG'],
      'onboarding_completed': b['onboarding_completed'] == true ? 1 : 0,
    });
    await _upsertMealBudgets(_appDb!, id, calc['mealBudgets'] as List<Map<String, dynamic>>);
    final row = (await _appDb!.query('users', where: 'id = ?', whereArgs: [id], limit: 1)).first;
    return {..._issueTokens(id), 'user': await _sanitizeUser(row)};
  }

  Future<Map<String, dynamic>> _login(Map<String, dynamic> b) async {
    final raw = (b['identifier'] ?? b['email'] ?? b['phone'] ?? '').toString().trim();
    final password = (b['password'] ?? '').toString();
    if (raw.isEmpty || password.isEmpty) throw const LocalApiException(400, 'Credentials required');
    final rows = await _appDb!.rawQuery(
      'SELECT * FROM users WHERE lower(email) = lower(?) OR phone = ? LIMIT 1',
      [raw, raw],
    );
    if (rows.isEmpty || !_verifyPassword(password, rows.first['password_hash']?.toString())) {
      throw const LocalApiException(401, 'Invalid credentials');
    }
    final user = rows.first;
    return {..._issueTokens(_num(user['id']).toInt()), 'user': await _sanitizeUser(user)};
  }

  Future<Map<String, dynamic>> _sendOtp(Map<String, dynamic> b) async {
    throw const LocalApiException(
      503,
      'Email OTP requires a remote server with SMTP email configured. Please use Password Sign Up / Sign In.',
    );
  }

  Future<Map<String, dynamic>> _verifyOtp(Map<String, dynamic> b) async {
    final identifier = (b['identifier'] ?? '').toString().trim().toLowerCase();
    final code = (b['code'] ?? '').toString().trim();
    final otpRows = await _appDb!.rawQuery(
      'SELECT * FROM otp_codes WHERE identifier = ? AND code = ? AND used = 0 ORDER BY id DESC LIMIT 1',
      [identifier, code],
    );
    if (otpRows.isEmpty) throw const LocalApiException(401, 'Invalid OTP');
    await _appDb!.update('otp_codes', {'used': 1}, where: 'id = ?', whereArgs: [otpRows.first['id']]);

    final existing = await _appDb!.rawQuery(
      'SELECT * FROM users WHERE lower(email) = lower(?) OR phone = ? LIMIT 1',
      [identifier, identifier],
    );
    Map<String, dynamic> userRow;
    if (existing.isEmpty) {
      final bcalc = _calcBudget(
        gender: 'male',
        age: 28,
        heightCm: 170,
        weightKg: 70,
        activityLevel: 'moderate',
        goalType: 'maintain',
      );
      final id = await _appDb!.insert('users', {
        'name': (b['name'] ?? identifier.split('@').first).toString(),
        'email': identifier.contains('@') ? identifier : null,
        'phone': identifier.contains('@') ? null : identifier,
        'bmr': bcalc['bmr'],
        'tdee': bcalc['tdee'],
        'daily_calorie_budget': bcalc['dailyCalorieBudget'],
        'protein_budget_g': bcalc['proteinBudgetG'],
        'carbs_budget_g': bcalc['carbsBudgetG'],
        'fats_budget_g': bcalc['fatsBudgetG'],
        'fibre_budget_g': bcalc['fibreBudgetG'],
      });
      await _upsertMealBudgets(_appDb!, id, bcalc['mealBudgets'] as List<Map<String, dynamic>>);
      userRow = (await _appDb!.query('users', where: 'id = ?', whereArgs: [id], limit: 1)).first;
    } else {
      userRow = existing.first;
    }
    return {..._issueTokens(_num(userRow['id']).toInt()), 'user': await _sanitizeUser(userRow)};
  }

  Future<Map<String, dynamic>> _updateProfile(Map<String, dynamic> user, Map<String, dynamic> b) async {
    final userId = _num(user['id']).toInt();
    final name = (b['name'] ?? user['name']).toString().trim();
    final gender = (b['gender'] ?? user['gender']).toString();
    final age = _num(b['age'], _num(user['age'])).toInt();
    final heightCm = _num(b['height_cm'], _num(user['height_cm']));
    final weightKg = _num(b['weight_kg'], _num(user['weight_kg']));
    final targetWeightKg = _num(b['target_weight_kg'], _num(user['target_weight_kg'], 65));
    final activity = (b['activity_level'] ?? user['activity_level']).toString();
    final goal = (b['goal_type'] ?? user['goal_type']).toString();
    final waterGoal = _num(b['water_goal_ml'], _num(user['water_goal_ml'], 2500)).toInt();
    final stepsGoal = _num(b['steps_goal'], _num(user['steps_goal'], 8000)).toInt();
    final sleepGoal = _num(b['sleep_goal_hours'], _num(user['sleep_goal_hours'], 8.0));
    final customCal = b['daily_calorie_budget'] != null ? _num(b['daily_calorie_budget']).toInt() : null;

    final calc = _calcBudget(
      gender: gender,
      age: age,
      heightCm: heightCm,
      weightKg: weightKg,
      activityLevel: activity,
      goalType: goal,
      customCalorieBudget: customCal,
    );

    await _appDb!.update(
      'users',
      {
        'name': name,
        'gender': gender,
        'age': age,
        'height_cm': heightCm,
        'weight_kg': weightKg,
        'target_weight_kg': targetWeightKg,
        'activity_level': activity,
        'goal_type': goal,
        'bmr': calc['bmr'],
        'tdee': calc['tdee'],
        'daily_calorie_budget': calc['dailyCalorieBudget'],
        'protein_budget_g': calc['proteinBudgetG'],
        'carbs_budget_g': calc['carbsBudgetG'],
        'fats_budget_g': calc['fatsBudgetG'],
        'fibre_budget_g': calc['fibreBudgetG'],
        'water_goal_ml': waterGoal,
        'steps_goal': stepsGoal,
        'sleep_goal_hours': sleepGoal,
        'onboarding_completed': 1,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [userId],
    );
    await _upsertMealBudgets(_appDb!, userId, calc['mealBudgets'] as List<Map<String, dynamic>>);
    final updated = (await _appDb!.query('users', where: 'id = ?', whereArgs: [userId], limit: 1)).first;
    return {'user': await _sanitizeUser(updated)};
  }

  Future<Map<int, List<Map<String, dynamic>>>> _measuresForFoodIds(List<int> ids) async {
    if (ids.isEmpty) return {};
    final placeholders = List.filled(ids.length, '?').join(',');
    final rows = await _foodsDb!.rawQuery(
      '''SELECT _id AS measure_id, food_id, measure_name, measure_weight, measure_volume, measure_rank
         FROM foodmeasuretoweightmaps
         WHERE food_id IN ($placeholders)
         ORDER BY food_id ASC, measure_rank ASC''',
      ids,
    );
    final out = <int, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      final fid = _num(r['food_id']).toInt();
      out.putIfAbsent(fid, () => []).add(Map<String, dynamic>.from(r));
    }
    return out;
  }

  static String _classifyFoodGroup(String foodName, String category) {
    final n = foodName.toLowerCase();
    if (RegExp(r'egg|omelette|bhurji').hasMatch(n)) return 'egg';
    if (RegExp(r'chicken|fish|mutton|prawn|salmon|tuna|meat|turkey|kebab|biryani').hasMatch(n)) return 'chicken';
    if (RegExp(r'whey|protein|shake|smoothie|creatine').hasMatch(n)) return 'fitness';
    if (RegExp(r'milk|curd|yogurt|paneer|cheese|butter|ghee|lassi').hasMatch(n)) return 'dairy';
    if (RegExp(r'dal|lentil|rajma|chana|chole|chickpea|sambar|soya|moong').hasMatch(n)) return 'dal';
    if (RegExp(r'roti|chapati|paratha|parantha|dosa|idli|rice|poha|upma|oats|bread|pulao|khichdi').hasMatch(n)) return 'grain';
    if (RegExp(r'apple|banana|mango|orange|berry|salad|spinach|palak|broccoli|carrot|tomato|guava|fruit|veg').hasMatch(n)) return 'fruit_veg';
    if (RegExp(r'tea|coffee|chai|juice|cola|water|soup').hasMatch(n)) return 'beverage';
    if (RegExp(r'cake|sweet|halwa|laddu|gulab|chocolate|ice cream|cookie|biscuit|samosa|pizza|burger|momos').hasMatch(n)) return 'snack_sweet';
    if (category == 'RF' || category == 'R') return 'restaurant';
    return 'meal';
  }

  Map<String, dynamic> _formatCatalogFood(Map<String, dynamic> row, List<Map<String, dynamic>> measures) {
    final defM = measures.isNotEmpty
        ? measures.first
        : <String, dynamic>{
            'measure_id': null,
            'food_id': row['food_id'],
            'measure_name': 'grams',
            'measure_weight': 1.0,
            'measure_volume': -1.0,
            'measure_rank': 1,
          };
    final perDefault = _calcFoodNutrition(row, 1.0, _num(defM['measure_weight'], 100));
    final m100 = _resolveMicros(row);
    final p = _num(row['protein']);
    final f = _num(row['fats']);
    final c = _num(row['carbs']);
    final fib = _num(row['fibre']);
    final cat = (row['food_category'] ?? 'I').toString();
    return {
      'food_id': row['food_id'],
      'is_custom_food': false,
      'food_name': row['food_name'],
      'canonical_food_name': row['canonical_food_name'],
      'food_category': cat,
      'food_group': _classifyFoodGroup((row['food_name'] ?? '').toString(), cat),
      'image_url': null,
      'calories_per_100g': _round2(row['calories']),
      'protein_per_100g': _round2(p),
      'fats_per_100g': _round2(f),
      'carbs_per_100g': _round2(c),
      'fibre_per_100g': _round2(fib),
      'micros_per_100g': m100,
      'micro_targets': _microTargets,
      'default_measure': defM,
      'default_serving_nutrition': perDefault,
      'measures': measures,
      'pfcf': _pfcf(p, f, c, fib),
    };
  }

  Map<String, dynamic> _formatCustomFood(Map<String, dynamic> row) {
    final defM = <String, dynamic>{
      'measure_id': null,
      'food_id': row['id'],
      'measure_name': row['measure_name'] ?? 'serve',
      'measure_weight': _num(row['measure_weight'], 100),
      'measure_volume': -1,
      'measure_rank': 1,
    };
    final measures = [
      defM,
      <String, dynamic>{
        'measure_id': null,
        'food_id': row['id'],
        'measure_name': 'grams',
        'measure_weight': 1.0,
        'measure_volume': -1,
        'measure_rank': 2,
      },
    ];
    final p = _num(row['protein']);
    final f = _num(row['fats']);
    final c = _num(row['carbs']);
    final fib = _num(row['fibre']);
    final cat = (row['food_category'] ?? 'C').toString();
    return {
      'food_id': row['id'],
      'is_custom_food': true,
      'food_name': row['food_name'],
      'canonical_food_name': row['food_name'],
      'food_category': cat,
      'food_group': _classifyFoodGroup((row['food_name'] ?? '').toString(), cat),
      'image_url': null,
      'calories_per_100g': _round2(row['calories']),
      'protein_per_100g': _round2(p),
      'fats_per_100g': _round2(f),
      'carbs_per_100g': _round2(c),
      'fibre_per_100g': _round2(fib),
      'micros_per_100g': _resolveMicros(row),
      'micro_targets': _microTargets,
      'default_measure': defM,
      'default_serving_nutrition': _calcFoodNutrition(row, 1.0, _num(defM['measure_weight'], 100)),
      'measures': measures,
      'pfcf': _pfcf(p, f, c, fib),
    };
  }

  Future<List<Map<String, dynamic>>> _searchCatalogRows(String q, String mealType, String? category, int limit, int offset) async {
    const relMap = {
      'B': 'food_relevance_breakfast',
      'SM': 'food_relevance_snack',
      'L': 'food_relevance_lunch',
      'S': 'food_relevance_snack',
      'D': 'food_relevance_dinner',
    };
    final relCol = relMap[mealType] ?? 'food_relevance_breakfast';
    final cleanQ = q.trim();
    final tokens = cleanQ.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final whereParts = <String>['1=1'];
    final args = <dynamic>[];
    for (final tok in tokens) {
      whereParts.add("(fn.food_name LIKE ? OR COALESCE(fn.canonical_food_name, '') LIKE ?)");
      args.addAll(['%$tok%', '%$tok%']);
    }
    if (category != null && ['I', 'R', 'PF', 'RF'].contains(category)) {
      whereParts.add('f.food_category = ?');
      args.add(category);
    }
    final orderClause = tokens.isNotEmpty
        ? '''CASE
               WHEN lower(fn.food_name) = lower(?) THEN 0
               WHEN lower(fn.food_name) LIKE lower(?) THEN 1
               WHEN lower(fn.food_name) LIKE lower(?) THEN 2
               ELSE 3
             END ASC,
             CASE WHEN fn.food_name LIKE '%,%' THEN 1 ELSE 0 END ASC,
             COALESCE(f.$relCol, 0) DESC,
             COALESCE(f.food_rank, 999999) ASC,
             length(fn.food_name) ASC'''
        : 'COALESCE(f.$relCol, 0) DESC, COALESCE(f.food_rank, 999999) ASC';
    if (tokens.isNotEmpty) {
      args.addAll([cleanQ, '$cleanQ%', '% $cleanQ%']);
    }
    args.add((offset + limit) * 3);

    final rawRows = await _foodsDb!.rawQuery(
      '''SELECT fn._id AS name_id, fn.food_id, fn.food_name, fn.canonical_food_name,
                f.food_category, f.food_rank, f.calories, f.protein, f.fats, f.carbs, f.fibre
         FROM foodnames_v2 fn
         JOIN foods f ON fn.food_id = f._id
         WHERE ${whereParts.join(' AND ')}
         ORDER BY $orderClause
         LIMIT ?''',
      args,
    );

    final seenIds = <int>{};
    final deduped = <Map<String, dynamic>>[];
    for (final r in rawRows) {
      final fid = _num(r['food_id']).toInt();
      if (seenIds.add(fid)) {
        deduped.add(r);
      }
    }
    final sliced = deduped.skip(offset).take(limit).toList();
    final mMap = await _measuresForFoodIds(sliced.map((r) => _num(r['food_id']).toInt()).toList());
    return sliced.map((r) => _formatCatalogFood(r, mMap[_num(r['food_id']).toInt()] ?? [])).toList();
  }

  Future<List<Map<String, dynamic>>> _getRecentLoggedFoods(int userId, String? category) async {
    final recentLogs = await _appDb!.rawQuery(
      '''SELECT food_id, is_custom_food, MAX(id) AS last_id
         FROM food_logs
         WHERE user_id = ?
         GROUP BY food_id, is_custom_food
         ORDER BY last_id DESC
         LIMIT 20''',
      [userId],
    );
    if (recentLogs.isEmpty) return [];
    final catIds = recentLogs
        .where((r) => _num(r['is_custom_food']).toInt() == 0 && _num(r['food_id']).toInt() > 0)
        .map((r) => _num(r['food_id']).toInt())
        .toList();
    final mMap = await _measuresForFoodIds(catIds);
    final items = <Map<String, dynamic>>[];
    for (final row in recentLogs) {
      if (items.length >= 12) break;
      final fid = _num(row['food_id']).toInt();
      final isCustom = _num(row['is_custom_food']).toInt() == 1;
      if (isCustom) {
        final cf = await _appDb!.query('custom_foods', where: 'id = ? AND user_id = ?', whereArgs: [fid, userId], limit: 1);
        if (cf.isNotEmpty) {
          final fmt = _formatCustomFood(cf.first);
          if (category == null || category.isEmpty || fmt['food_category'] == category) items.add(fmt);
        }
      } else if (fid > 0) {
        final cat = await _foodsDb!.rawQuery(
          '''SELECT fn._id AS name_id, fn.food_id, fn.food_name, fn.canonical_food_name,
                    f.food_category, f.food_rank, f.calories, f.protein, f.fats, f.carbs, f.fibre
             FROM foods f
             JOIN foodnames_v2 fn ON fn.food_id = f._id
             WHERE f._id = ?
             LIMIT 1''',
          [fid],
        );
        if (cat.isNotEmpty) {
          final fmt = _formatCatalogFood(cat.first, mMap[fid] ?? []);
          if (category == null || category.isEmpty || fmt['food_category'] == category) items.add(fmt);
        }
      }
    }
    return items;
  }

  Future<Map<String, dynamic>> _searchFoods({
    required int userId,
    required String query,
    required String mealType,
    String? category,
    required int limit,
    required int offset,
  }) async {
    final trimmed = query.trim();
    final recentFmt = (trimmed.isEmpty && offset == 0)
        ? await _getRecentLoggedFoods(userId, category)
        : <Map<String, dynamic>>[];

    final customRows = offset == 0
        ? (trimmed.isNotEmpty
            ? await _appDb!.rawQuery(
                'SELECT * FROM custom_foods WHERE user_id = ? AND food_name LIKE ? ORDER BY id DESC LIMIT 10',
                [userId, '%$trimmed%'],
              )
            : await _appDb!.query('custom_foods', where: 'user_id = ?', whereArgs: [userId], orderBy: 'id DESC', limit: 10))
        : <Map<String, dynamic>>[];

    final customFmt = customRows.map(_formatCustomFood).toList();
    final catFmt = await _searchCatalogRows(trimmed, mealType, category, limit.clamp(1, 60), math.max(0, offset));

    final seen = <String>{};
    final combined = <Map<String, dynamic>>[];
    for (final item in [...recentFmt, ...customFmt, ...catFmt]) {
      final key = '${item['is_custom_food'] == true ? 'c' : 'f'}:${item['food_id']}';
      if (seen.add(key)) combined.add(item);
    }

    return {
      'query': trimmed,
      'meal_type': mealType,
      'recent_count': recentFmt.length,
      'count': combined.length,
      'items': combined,
    };
  }

  Future<Map<String, dynamic>> _snapAnalyze(Map<String, dynamic> b) async {
    final imgB64 = (b['image_base64'] ?? '').toString();
    final filename = (b['filename'] ?? '').toString();
    final hint = (b['hint'] ?? '').toString();
    final mlLabels = ((b['detected_labels'] as List<dynamic>?) ?? [])
        .map((e) => e.toString().trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final mealType = (b['meal_type'] ?? 'L').toString().toUpperCase();
    if (imgB64.isEmpty && hint.isEmpty && mlLabels.isEmpty) {
      throw const LocalApiException(400, 'Provide an image or food hint');
    }

    final stopWords = {'img', 'image', 'photo', 'pic', 'camera', 'snap', 'whatsapp', 'screenshot', 'pxl', 'dcim', 'jpg', 'jpeg', 'png', 'webp', 'food', 'meal', 'plate', 'dish', 'scaled'};
    final cleaned = '$hint $filename'
        .replaceAll(RegExp(r'\.[a-z0-9]+$', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'[^a-zA-Z0-9 ]+'), ' ')
        .trim();
    final tokens = cleaned
        .split(RegExp(r'\s+'))
        .map((t) => t.toLowerCase())
        .where((t) => t.length >= 3 && !stopWords.contains(t) && !RegExp(r'^\d+$').hasMatch(t))
        .toList();

    late String mode;
    late String detectedLabel;
    late List<String> terms;
    late double confidence;
    late String notes;

    if (mlLabels.isNotEmpty) {
      mode = 'ml_kit_vision';
      detectedLabel = mlLabels.take(2).join(' · ');
      terms = [...mlLabels, if (hint.trim().isNotEmpty) hint.trim()];
      confidence = 0.82;
      notes = 'Identified on-device via Google ML Kit Vision';
    } else if (tokens.isNotEmpty) {
      mode = 'local_smart_match';
      detectedLabel = tokens.join(' ');
      terms = [detectedLabel, ...tokens];
      confidence = 0.78;
      notes = 'Matched locally against Health Fuel 16,810-food database';
    } else {
      mode = 'needs_hint';
      detectedLabel = 'Type dish name or paste free Gemini key for photo AI';
      terms = ['Roti', 'Rice', 'Dal', 'Boiled Egg', 'Paneer', 'Chicken'];
      confidence = 0.25;
      notes = 'Type the dish name above to match exact calories, or add a free Gemini AI key.';
    }

    final seenIds = <int>{};
    final matched = <Map<String, dynamic>>[];
    for (final term in terms) {
      final hits = await _searchCatalogRows(term, mealType, null, 6, 0);
      for (final h in hits) {
        final fid = _num(h['food_id']).toInt();
        if (seenIds.add(fid)) matched.add(h);
      }
      if (matched.length >= 12) break;
    }

    return {
      'mode': mode,
      'detected_label': detectedLabel,
      'confidence': confidence,
      'notes': notes,
      'items': matched.take(12).toList(),
    };
  }

  Future<Map<String, dynamic>> _createCustomFood(int userId, Map<String, dynamic> b) async {
    final name = (b['food_name'] ?? '').toString().trim();
    if (name.isEmpty || b['calories_per_100g'] == null) {
      throw const LocalApiException(400, 'food_name and calories_per_100g are required');
    }
    final localId = await _nextLocalId();
    await _appDb!.insert('custom_foods', {
      'id': localId,
      'user_id': userId,
      'food_name': name,
      'calories': _num(b['calories_per_100g']),
      'protein': _num(b['protein_per_100g']),
      'fats': _num(b['fats_per_100g']),
      'carbs': _num(b['carbs_per_100g']),
      'fibre': _num(b['fibre_per_100g']),
      'measure_name': (b['measure_name'] ?? 'serve').toString().trim(),
      'measure_weight': _num(b['measure_weight'], 100) > 0 ? _num(b['measure_weight'], 100) : 100,
    });
    final row = (await _appDb!.query('custom_foods', where: 'id = ?', whereArgs: [localId], limit: 1)).first;
    return {'food': _formatCustomFood(row)};
  }

  Future<Map<String, dynamic>?> _lookupFoodAndMeasure({
    required int userId,
    required int foodId,
    required bool isCustom,
    int? measureId,
    double? measureWeightOverride,
    String? measureNameOverride,
  }) async {
    if (isCustom) {
      final rows = await _appDb!.query('custom_foods', where: 'id = ? AND user_id = ?', whereArgs: [foodId, userId], limit: 1);
      if (rows.isEmpty) return null;
      final cf = rows.first;
      return {
        'foodRow': cf,
        'foodName': cf['food_name'],
        'measureId': null,
        'measureName': measureNameOverride ?? cf['measure_name'] ?? 'serve',
        'measureWeight': measureWeightOverride ?? _num(cf['measure_weight'], 100),
      };
    }

    final foodRows = await _foodsDb!.rawQuery(
      '''SELECT fn.food_id, fn.food_name, f.food_category, f.calories, f.protein, f.fats, f.carbs, f.fibre
         FROM foods f JOIN foodnames_v2 fn ON fn.food_id = f._id
         WHERE f._id = ? LIMIT 1''',
      [foodId],
    );
    if (foodRows.isEmpty) return null;
    final foodRow = foodRows.first;

    Map<String, dynamic>? m;
    if (measureId != null) {
      final mRows = await _foodsDb!.query('foodmeasuretoweightmaps', where: '_id = ? AND food_id = ?', whereArgs: [measureId, foodId], limit: 1);
      if (mRows.isNotEmpty) m = mRows.first;
    }
    if (m == null) {
      final mRows = await _foodsDb!.query('foodmeasuretoweightmaps', where: 'food_id = ?', whereArgs: [foodId], orderBy: 'measure_rank ASC', limit: 1);
      if (mRows.isNotEmpty) m = mRows.first;
    }

    return {
      'foodRow': foodRow,
      'foodName': foodRow['food_name'],
      'measureId': m?['_id'],
      'measureName': measureNameOverride ?? m?['measure_name'] ?? 'grams',
      'measureWeight': measureWeightOverride ?? (m != null ? _num(m['measure_weight'], 100) : 100.0),
    };
  }

  Future<Map<String, dynamic>> _getDailyFoodLog(Map<String, dynamic> user, String date) async {
    final d = date.substring(0, 10);
    final userId = _num(user['id']).toInt();
    final mealPrefs = await _appDb!.query('user_meal_preferences', where: 'user_id = ?', whereArgs: [userId], orderBy: 'meal_type_int ASC');
    final prefMap = {for (final p in mealPrefs) p['meal_type'].toString(): p};

    final logs = await _appDb!.query(
      'food_logs',
      where: 'user_id = ? AND diary_date = ?',
      whereArgs: [userId, d],
      orderBy: 'meal_type_int ASC, id ASC',
    );
    final wBurnRows = await _appDb!.rawQuery(
      'SELECT COALESCE(SUM(calories_burned), 0) AS burned FROM workout_logs WHERE user_id = ? AND diary_date = ?',
      [userId, d],
    );
    final sBurnRows = await _appDb!.rawQuery(
      'SELECT COALESCE(calories_burned, 0) AS burned FROM steps_logs WHERE user_id = ? AND diary_date = ?',
      [userId, d],
    );
    final workoutBurned = _round2(wBurnRows.isNotEmpty ? wBurnRows.first['burned'] : 0);
    final stepsBurned = _round2(sBurnRows.isNotEmpty ? sBurnRows.first['burned'] : 0);
    final totalBurned = _round2(workoutBurned + stepsBurned);

    final microTotals = {for (final k in _microTargets.keys) k: 0.0};
    for (final item in logs) {
      for (final k in _microTargets.keys) {
        microTotals[k] = microTotals[k]! + _num(item[k]);
      }
    }
    for (final k in _microTargets.keys) {
      microTotals[k] = _round2(microTotals[k]);
    }

    var totalCal = 0.0, totalP = 0.0, totalF = 0.0, totalC = 0.0, totalFib = 0.0;
    final dailyBudget = _num(user['daily_calorie_budget'], 2000).toInt();

    final meals = _mealTypes.map((mt) {
      final pref = prefMap[mt.mealType];
      final entries = logs.where((l) => l['meal_type'] == mt.mealType).toList();
      var mCal = 0.0, mP = 0.0, mF = 0.0, mC = 0.0, mFib = 0.0;
      for (final e in entries) {
        mCal += _num(e['calories']);
        mP += _num(e['protein']);
        mF += _num(e['fats']);
        mC += _num(e['carbs']);
        mFib += _num(e['fibre']);
      }
      totalCal += mCal;
      totalP += mP;
      totalF += mF;
      totalC += mC;
      totalFib += mFib;

      return {
        'meal_type': mt.mealType,
        'meal_type_int': mt.mealTypeInt,
        'display_name': mt.displayName,
        'calorie_budget': pref != null ? _num(pref['calories']).round() : (dailyBudget * mt.defaultPercent).round(),
        'calories_consumed': _round2(mCal),
        'protein': _round2(mP),
        'fats': _round2(mF),
        'carbs': _round2(mC),
        'fibre': _round2(mFib),
        'entries': entries,
      };
    }).toList();

    final rCal = _round2(totalCal);
    final rP = _round2(totalP);
    final rF = _round2(totalF);
    final rC = _round2(totalC);
    final rFib = _round2(totalFib);
    final netCalories = _round2(rCal - totalBurned);

    return {
      'date': d,
      'budget': {
        'calories': dailyBudget,
        'protein_g': _num(user['protein_budget_g']),
        'carbs_g': _num(user['carbs_budget_g']),
        'fats_g': _num(user['fats_budget_g']),
        'fibre_g': _num(user['fibre_budget_g']),
      },
      'consumed': {'calories': rCal, 'protein': rP, 'fats': rF, 'carbs': rC, 'fibre': rFib},
      'consumed_micros': microTotals,
      'micro_targets': _microTargets,
      'burned': {
        'workout_calories': workoutBurned,
        'steps_calories': stepsBurned,
        'total_calories': totalBurned,
      },
      'net_calories': netCalories,
      'remaining_calories': _round2(dailyBudget - netCalories),
      'pfcf': _pfcf(rP, rF, rC, rFib),
      'meals': meals,
    };
  }

  Future<void> _refreshHistoryCacheForDate(int userId, String date) async {
    final d = date.substring(0, 10);
    final rows = await _appDb!.rawQuery(
      '''SELECT ROUND(COALESCE(SUM(calories), 0), 2) AS calories,
                ROUND(COALESCE(SUM(protein), 0), 2) AS protein,
                ROUND(COALESCE(SUM(fats), 0), 2) AS fats,
                ROUND(COALESCE(SUM(carbs), 0), 2) AS carbs,
                ROUND(COALESCE(SUM(fibre), 0), 2) AS fibre,
                COUNT(*) AS entry_count
         FROM food_logs WHERE user_id = ? AND diary_date = ?''',
      [userId, d],
    );
    final r = rows.first;
    final cnt = _num(r['entry_count']).toInt();
    if (cnt <= 0) {
      await _appDb!.delete('food_history_cache', where: 'user_id = ? AND diary_date = ?', whereArgs: [userId, d]);
    } else {
      await _appDb!.insert(
        'food_history_cache',
        {
          'user_id': userId,
          'diary_date': d,
          'calories': _num(r['calories']),
          'protein': _num(r['protein']),
          'fats': _num(r['fats']),
          'carbs': _num(r['carbs']),
          'fibre': _num(r['fibre']),
          'entry_count': cnt,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<Map<String, dynamic>> _getHistory(int userId, int days) async {
    final maxDays = days.clamp(1, 30);
    final liveRows = await _appDb!.rawQuery(
      '''SELECT diary_date,
                ROUND(SUM(calories), 2) AS calories,
                ROUND(SUM(protein), 2) AS protein,
                ROUND(SUM(fats), 2) AS fats,
                ROUND(SUM(carbs), 2) AS carbs,
                ROUND(SUM(fibre), 2) AS fibre,
                COUNT(*) AS entry_count
         FROM food_logs WHERE user_id = ?
         GROUP BY diary_date''',
      [userId],
    );
    final cachedRows = await _appDb!.query(
      'food_history_cache',
      where: 'user_id = ? AND entry_count > 0',
      whereArgs: [userId],
    );
    final byDate = <String, Map<String, dynamic>>{};
    for (final r in cachedRows) {
      final d = (r['diary_date'] ?? '').toString();
      if (d.isNotEmpty) byDate[d] = Map<String, dynamic>.from(r);
    }
    for (final r in liveRows) {
      final d = (r['diary_date'] ?? '').toString();
      if (d.isNotEmpty) byDate[d] = Map<String, dynamic>.from(r);
    }
    final merged = byDate.values.toList()
      ..sort((a, b) => (b['diary_date'] ?? '').toString().compareTo((a['diary_date'] ?? '').toString()));
    return {'days': days, 'history': merged.take(maxDays).toList()};
  }

  Future<Map<String, dynamic>> _logFood(int userId, Map<String, dynamic> b) async {
    final foodId = _num(b['food_id'], 0).toInt();
    final qty = _num(b['quantity'], 1);
    final isCustom = b['is_custom_food'] == true;
    if (foodId == 0 || qty <= 0) throw const LocalApiException(400, 'food_id and positive quantity required');

    final resolved = await _lookupFoodAndMeasure(
      userId: userId,
      foodId: foodId,
      isCustom: isCustom,
      measureId: b['measure_id'] != null ? _num(b['measure_id']).toInt() : null,
      measureWeightOverride: b['measure_weight'] != null ? _num(b['measure_weight']) : null,
      measureNameOverride: b['measure_name']?.toString(),
    );
    if (resolved == null) throw const LocalApiException(404, 'Food not found');

    final mt = _resolveMeal(b['meal_type']);
    final nutr = _calcFoodNutrition(resolved['foodRow'] as Map<String, dynamic>, qty, _num(resolved['measureWeight']));
    final m = nutr['micros'] as Map<String, dynamic>;
    final diaryDate = (b['diary_date'] ?? _todayIso()).toString().substring(0, 10);
    final localId = await _nextLocalId();

    await _appDb!.insert('food_logs', {
      'id': localId,
      'user_id': userId,
      'diary_date': diaryDate,
      'meal_type': mt.mealType,
      'meal_type_int': mt.mealTypeInt,
      'food_id': foodId,
      'is_custom_food': isCustom ? 1 : 0,
      'food_name': resolved['foodName'],
      'measure_id': resolved['measureId'],
      'measure_name': resolved['measureName'],
      'measure_weight': resolved['measureWeight'],
      'quantity': qty,
      'calories': nutr['calories'],
      'protein': nutr['protein'],
      'fats': nutr['fats'],
      'carbs': nutr['carbs'],
      'fibre': nutr['fibre'],
      for (final k in _microTargets.keys) k: m[k],
    });
    await _refreshHistoryCacheForDate(userId, diaryDate);
    final row = (await _appDb!.query('food_logs', where: 'id = ?', whereArgs: [localId], limit: 1)).first;
    return {'entry': row};
  }

  Future<Map<String, dynamic>> _updateFoodLog(int userId, int id, Map<String, dynamic> b) async {
    final rows = await _appDb!.query('food_logs', where: 'id = ? AND user_id = ?', whereArgs: [id, userId], limit: 1);
    if (rows.isEmpty) throw const LocalApiException(404, 'Food log not found');
    final existing = rows.first;
    final qty = b['quantity'] != null ? _num(b['quantity']) : _num(existing['quantity']);
    if (qty <= 0) throw const LocalApiException(400, 'quantity must be > 0');

    final mt = b['meal_type'] != null ? _resolveMeal(b['meal_type']) : _resolveMeal(existing['meal_type']);
    final resolved = await _lookupFoodAndMeasure(
      userId: userId,
      foodId: _num(existing['food_id']).toInt(),
      isCustom: _num(existing['is_custom_food']).toInt() == 1,
      measureId: existing['measure_id'] != null ? _num(existing['measure_id']).toInt() : null,
      measureWeightOverride: _num(existing['measure_weight']),
      measureNameOverride: existing['measure_name']?.toString(),
    );

    late double newCal, newP, newF, newC, newFib;
    late Map<String, dynamic> newMicros;
    if (resolved != null) {
      final nutr = _calcFoodNutrition(resolved['foodRow'] as Map<String, dynamic>, qty, _num(resolved['measureWeight']));
      newCal = _num(nutr['calories']);
      newP = _num(nutr['protein']);
      newF = _num(nutr['fats']);
      newC = _num(nutr['carbs']);
      newFib = _num(nutr['fibre']);
      newMicros = nutr['micros'] as Map<String, dynamic>;
    } else {
      final oldQty = _num(existing['quantity'], 1);
      final ratio = oldQty > 0 ? qty / oldQty : 1.0;
      newCal = _round2(_num(existing['calories']) * ratio);
      newP = _round2(_num(existing['protein']) * ratio);
      newF = _round2(_num(existing['fats']) * ratio);
      newC = _round2(_num(existing['carbs']) * ratio);
      newFib = _round2(_num(existing['fibre']) * ratio);
      newMicros = {for (final k in _microTargets.keys) k: _round2(_num(existing[k]) * ratio)};
    }

    await _appDb!.update(
      'food_logs',
      {
        'meal_type': mt.mealType,
        'meal_type_int': mt.mealTypeInt,
        'quantity': qty,
        'calories': newCal,
        'protein': newP,
        'fats': newF,
        'carbs': newC,
        'fibre': newFib,
        for (final k in _microTargets.keys) k: newMicros[k],
      },
      where: 'id = ? AND user_id = ?',
      whereArgs: [id, userId],
    );
    await _refreshHistoryCacheForDate(userId, (existing['diary_date'] ?? _todayIso()).toString());
    final updated = (await _appDb!.query('food_logs', where: 'id = ?', whereArgs: [id], limit: 1)).first;
    return {'entry': updated};
  }

  Future<double?> _lookupBurnMapPerMin(double weightKg, String level) async {
    final w = weightKg.round();
    final lvl = level.toLowerCase();
    final intensity = lvl.contains('vigorous')
        ? 'Vigorous'
        : lvl.contains('circuit')
            ? 'Circuit Training'
            : 'Moderate';
    final rows = await _foodsDb!.rawQuery(
      'SELECT calories FROM calorieburnmap WHERE intensity = ? AND ? BETWEEN weight_lower_limit AND weight_upper_limit LIMIT 1',
      [intensity, w],
    );
    return rows.isNotEmpty ? _num(rows.first['calories']) : null;
  }

  Map<String, double> _calcWorkoutBurn({
    required Map<String, dynamic> workout,
    required Map<String, dynamic> user,
    required double durationMins,
    double distanceKm = 0,
    int reps = 0,
    double? burnMapPerMin,
  }) {
    final rmr = _computeRmr(
      (user['gender'] ?? 'male').toString(),
      _num(user['age'], 28).toInt(),
      _num(user['height_cm'], 170),
      _num(user['weight_kg'], 70),
    );
    var effMins = durationMins;
    if (effMins <= 0 && _num(workout['reps_flag']) == 1 && reps > 0) {
      final tpr = _num(workout['time_per_rep'], 3) > 0 ? _num(workout['time_per_rep'], 3) : 3.0;
      effMins = (reps * tpr) / 60.0;
    }
    if (effMins <= 0) effMins = 30.0;

    var met = _num(workout['met']);
    if (met <= 0) {
      if (burnMapPerMin != null && burnMapPerMin > 0) {
        final kcal = _round2(burnMapPerMin * effMins);
        final derived = _round2((kcal / (rmr / 24.0)) / (effMins / 60.0));
        return {'durationMins': _round2(effMins), 'met': derived, 'caloriesBurned': kcal};
      }
      final lvl = (workout['level'] ?? '').toString().toLowerCase();
      met = lvl.contains('vigorous') ? 5.5 : 3.8;
    }

    if (_num(workout['distance_flag']) == 1 && distanceKm > 0 && effMins > 0 && workout['linear_coeff'] != null) {
      final speed = distanceKm / (effMins / 60.0);
      final poly = _num(workout['cubic_coeff']) * math.pow(speed, 3) +
          _num(workout['square_coeff']) * math.pow(speed, 2) +
          _num(workout['linear_coeff']) * speed +
          _num(workout['constant']);
      if (poly.isFinite && poly >= 1.2 && poly <= 25) met = poly.toDouble();
    }

    final kcal = _round2((rmr / 24.0) * met * (effMins / 60.0));
    return {'durationMins': _round2(effMins), 'met': _round2(met), 'caloriesBurned': kcal};
  }

  Future<Map<String, dynamic>> _getSplits(Map<String, dynamic> user) async {
    final ids = _splits.expand((s) => s.exercises.map((e) => e.workoutId)).toSet().toList();
    final placeholders = List.filled(ids.length, '?').join(',');
    final rows = await _foodsDb!.rawQuery('SELECT * FROM workout_workoutdb WHERE id IN ($placeholders)', ids);
    final byId = {for (final r in rows) _num(r['id']).toInt(): r};
    final weightKg = _num(user['weight_kg'], 70);

    final out = <Map<String, dynamic>>[];
    for (final s in _splits) {
      final exercises = <Map<String, dynamic>>[];
      var totalDur = 0;
      var totalCal = 0.0;
      for (final ex in s.exercises) {
        final w = byId[ex.workoutId];
        if (w == null) continue;
        final burnMap = await _lookupBurnMapPerMin(weightKg, (w['level'] ?? '').toString());
        final calc = _calcWorkoutBurn(
          workout: w,
          user: user,
          durationMins: ex.durationMins.toDouble(),
          reps: ex.sets * ex.reps,
          burnMapPerMin: burnMap,
        );
        totalDur += ex.durationMins;
        totalCal += calc['caloriesBurned']!;
        exercises.add({
          'workout_id': ex.workoutId,
          'name': w['name'],
          'sets': ex.sets,
          'reps': ex.reps,
          'duration_mins': ex.durationMins,
          'note': ex.note,
          'met': calc['met'],
          'estimated_calories_burned': calc['caloriesBurned'],
        });
      }
      out.add({
        'key': s.key,
        'title': s.title,
        'subtitle': s.subtitle,
        'target_muscles': s.targetMuscles,
        'total_duration_mins': totalDur,
        'total_estimated_calories': _round2(totalCal),
        'exercises': exercises,
      });
    }
    return {'splits': out};
  }

  Future<Map<String, dynamic>> _logSplit(Map<String, dynamic> user, String splitKey, Map<String, dynamic> b) async {
    final match = _splits.where((s) => s.key == splitKey.toLowerCase()).toList();
    if (match.isEmpty) throw const LocalApiException(404, 'Split not found');
    final split = match.first;
    final date = (b['diary_date'] ?? _todayIso()).toString().substring(0, 10);
    final userId = _num(user['id']).toInt();
    final weightKg = _num(user['weight_kg'], 70);

    for (final ex in split.exercises) {
      final rows = await _foodsDb!.query('workout_workoutdb', where: 'id = ?', whereArgs: [ex.workoutId], limit: 1);
      if (rows.isEmpty) continue;
      final w = rows.first;
      final burnMap = await _lookupBurnMapPerMin(weightKg, (w['level'] ?? '').toString());
      final totalReps = ex.sets * ex.reps;
      final calc = _calcWorkoutBurn(
        workout: w,
        user: user,
        durationMins: ex.durationMins.toDouble(),
        reps: totalReps,
        burnMapPerMin: burnMap,
      );
      final localId = await _nextLocalId();
      await _appDb!.insert('workout_logs', {
        'id': localId,
        'user_id': userId,
        'diary_date': date,
        'workout_id': w['id'],
        'workout_name': '${w['name']} (${split.title})',
        'level': w['level'] ?? '',
        'category': w['category'] ?? '',
        'duration_mins': calc['durationMins'],
        'distance_km': 0,
        'reps': totalReps,
        'met': calc['met'],
        'calories_burned': calc['caloriesBurned'],
      });
    }
    return {'ok': true, 'split': split.key};
  }

  Future<Map<String, dynamic>> _searchWorkouts(int userId, String q, String? category, int limit) async {
    final trimmed = q.trim();
    final recentItems = <Map<String, dynamic>>[];
    if (trimmed.isEmpty) {
      final recentLogs = await _appDb!.rawQuery(
        '''SELECT workout_id, MAX(id) AS last_id
           FROM workout_logs
           WHERE user_id = ?
           GROUP BY workout_id
           ORDER BY last_id DESC
           LIMIT 10''',
        [userId],
      );
      if (recentLogs.isNotEmpty) {
        final ids = recentLogs.map((r) => _num(r['workout_id']).toInt()).toList();
        final placeholders = ids.map((_) => '?').join(',');
        final rows = await _foodsDb!.rawQuery(
          '''SELECT id, name, level, category, met, activity_code, description, activity_group,
                    distance_flag, reps_flag, time_per_rep, linear_coeff, constant, square_coeff, cubic_coeff
             FROM workout_workoutdb
             WHERE id IN ($placeholders)''',
          ids,
        );
        final byId = {for (final r in rows) _num(r['id']).toInt(): r};
        for (final id in ids) {
          final r = byId[id];
          if (r == null) continue;
          if (category != null &&
              category.trim().isNotEmpty &&
              r['category'].toString().toLowerCase() != category.trim().toLowerCase()) {
            continue;
          }
          recentItems.add(r);
        }
      }
    }

    final where = <String>['1=1'];
    final args = <dynamic>[];
    if (trimmed.isNotEmpty) {
      where.add('(name LIKE ? OR activity_group LIKE ? OR level LIKE ?)');
      args.addAll(['%$trimmed%', '%$trimmed%', '%$trimmed%']);
    }
    if (category != null && category.trim().isNotEmpty) {
      where.add('lower(category) = lower(?)');
      args.add(category.trim());
    }
    final order = trimmed.isNotEmpty
        ? 'CASE WHEN lower(name) = lower(?) THEN 0 WHEN lower(name) LIKE lower(?) THEN 1 ELSE 2 END ASC, met DESC'
        : 'CASE WHEN id <= 60 THEN 0 ELSE 1 END ASC, met DESC';
    if (trimmed.isNotEmpty) args.addAll([trimmed, '$trimmed%']);
    args.add(limit.clamp(1, 60));

    final catalogItems = await _foodsDb!.rawQuery(
      '''SELECT id, name, level, category, met, activity_code, description, activity_group,
                distance_flag, reps_flag, time_per_rep, linear_coeff, constant, square_coeff, cubic_coeff
         FROM workout_workoutdb
         WHERE ${where.join(' AND ')}
         ORDER BY $order LIMIT ?''',
      args,
    );

    final seen = <int>{};
    final items = <Map<String, dynamic>>[];
    for (final item in [...recentItems, ...catalogItems]) {
      final id = _num(item['id']).toInt();
      if (seen.add(id)) items.add(item);
    }
    return {'query': trimmed, 'recent_count': recentItems.length, 'count': items.length, 'items': items};
  }

  Future<Map<String, dynamic>> _logWorkout(Map<String, dynamic> user, Map<String, dynamic> b) async {
    final wid = _num(b['workout_id'], -1).toInt();
    final wRows = await _foodsDb!.query('workout_workoutdb', where: 'id = ?', whereArgs: [wid], limit: 1);
    if (wRows.isEmpty) throw const LocalApiException(404, 'Workout not found');
    final w = wRows.first;
    final burnMap = await _lookupBurnMapPerMin(_num(user['weight_kg'], 70), (w['level'] ?? '').toString());
    final calc = _calcWorkoutBurn(
      workout: w,
      user: user,
      durationMins: _num(b['duration_mins'], 30),
      distanceKm: _num(b['distance_km']),
      reps: _num(b['reps']).toInt(),
      burnMapPerMin: burnMap,
    );
    final localId = await _nextLocalId();
    await _appDb!.insert('workout_logs', {
      'id': localId,
      'user_id': user['id'],
      'diary_date': (b['diary_date'] ?? _todayIso()).toString().substring(0, 10),
      'workout_id': wid,
      'workout_name': w['name'],
      'level': w['level'] ?? '',
      'category': w['category'] ?? '',
      'duration_mins': calc['durationMins'],
      'distance_km': _num(b['distance_km']),
      'reps': _num(b['reps']).toInt(),
      'met': calc['met'],
      'calories_burned': calc['caloriesBurned'],
    });
    final row = (await _appDb!.query('workout_logs', where: 'id = ?', whereArgs: [localId], limit: 1)).first;
    return {'entry': row};
  }

  Future<Map<String, dynamic>> _createSavedMeal(int userId, Map<String, dynamic> b) async {
    final name = (b['name'] ?? '').toString().trim();
    final rawItems = (b['items'] as List<dynamic>?) ?? [];
    if (name.isEmpty || rawItems.isEmpty) {
      throw const LocalApiException(400, 'name and non-empty items required');
    }
    final resolvedList = <Map<String, dynamic>>[];
    var tCal = 0.0, tP = 0.0, tF = 0.0, tC = 0.0, tFib = 0.0;
    for (final raw in rawItems) {
      final m = raw as Map<String, dynamic>;
      final fid = _num(m['food_id']).toInt();
      final qty = _num(m['quantity'], 1);
      final isCustom = m['is_custom_food'] == true;
      final res = await _lookupFoodAndMeasure(
        userId: userId,
        foodId: fid,
        isCustom: isCustom,
        measureId: m['measure_id'] != null ? _num(m['measure_id']).toInt() : null,
        measureWeightOverride: m['measure_weight'] != null ? _num(m['measure_weight']) : null,
        measureNameOverride: m['measure_name']?.toString(),
      );
      if (res == null) throw LocalApiException(404, 'Food $fid not found');
      final nutr = _calcFoodNutrition(res['foodRow'] as Map<String, dynamic>, qty, _num(res['measureWeight']));
      tCal += _num(nutr['calories']);
      tP += _num(nutr['protein']);
      tF += _num(nutr['fats']);
      tC += _num(nutr['carbs']);
      tFib += _num(nutr['fibre']);
      resolvedList.add({
        'food_id': fid,
        'is_custom_food': isCustom,
        'food_name': res['foodName'],
        'measure_id': res['measureId'],
        'measure_name': res['measureName'],
        'measure_weight': res['measureWeight'],
        'quantity': qty,
        ...nutr,
      });
    }
    final mt = _resolveMeal(b['meal_type'] ?? 'L');
    final localId = await _nextLocalId();
    await _appDb!.insert('my_meals', {
      'id': localId,
      'user_id': userId,
      'name': name,
      'meal_type': mt.mealType,
      'items_json': jsonEncode(resolvedList),
      'total_calories': _round2(tCal),
      'total_protein': _round2(tP),
      'total_fats': _round2(tF),
      'total_carbs': _round2(tC),
      'total_fibre': _round2(tFib),
    });
    final row = Map<String, dynamic>.from((await _appDb!.query('my_meals', where: 'id = ?', whereArgs: [localId], limit: 1)).first);
    row['items'] = resolvedList;
    return {'meal': row};
  }

  Future<Map<String, dynamic>> _logSavedMeal(int userId, int mealId, Map<String, dynamic> b) async {
    final rows = await _appDb!.query('my_meals', where: 'id = ? AND user_id = ?', whereArgs: [mealId, userId], limit: 1);
    if (rows.isEmpty) throw const LocalApiException(404, 'Saved meal not found');
    final meal = rows.first;
    final mt = _resolveMeal(b['meal_type'] ?? meal['meal_type']);
    final d = (b['diary_date'] ?? _todayIso()).toString().substring(0, 10);
    final items = jsonDecode((meal['items_json'] ?? '[]').toString()) as List<dynamic>;
    for (final raw in items) {
      final it = raw as Map<String, dynamic>;
      final micro = (it['micros'] as Map<String, dynamic>?) ?? {};
      final localId = await _nextLocalId();
      await _appDb!.insert('food_logs', {
        'id': localId,
        'user_id': userId,
        'diary_date': d,
        'meal_type': mt.mealType,
        'meal_type_int': mt.mealTypeInt,
        'food_id': it['food_id'],
        'is_custom_food': it['is_custom_food'] == true ? 1 : 0,
        'food_name': it['food_name'],
        'measure_id': it['measure_id'],
        'measure_name': it['measure_name'],
        'measure_weight': it['measure_weight'],
        'quantity': it['quantity'],
        'calories': it['calories'],
        'protein': it['protein'],
        'fats': it['fats'],
        'carbs': it['carbs'],
        'fibre': it['fibre'],
        for (final k in _microTargets.keys) k: _num(micro[k]),
      });
    }
    await _refreshHistoryCacheForDate(userId, d);
    return {'ok': true, 'logged_count': items.length};
  }

  Future<Map<String, dynamic>> _getTrackersDaily(Map<String, dynamic> user, String d) async {
    final userId = _num(user['id']).toInt();
    final water = await _appDb!.query('water_logs', where: 'user_id = ? AND diary_date = ?', whereArgs: [userId, d], limit: 1);
    final sleep = await _appDb!.query('sleep_logs', where: 'user_id = ? AND diary_date = ?', whereArgs: [userId, d], limit: 1);
    final steps = await _appDb!.query('steps_logs', where: 'user_id = ? AND diary_date = ?', whereArgs: [userId, d], limit: 1);
    final weights = await _appDb!.query('weight_logs', where: 'user_id = ?', whereArgs: [userId], orderBy: 'diary_date DESC', limit: 14);
    final activeFast = await _appDb!.query('fasting_sessions', where: 'user_id = ? AND is_active = 1', whereArgs: [userId], orderBy: 'id DESC', limit: 1);
    final fastHist = await _appDb!.query('fasting_sessions', where: 'user_id = ? AND is_active = 0', whereArgs: [userId], orderBy: 'id DESC', limit: 10);

    final wKg = _num(user['weight_kg'], 70);
    final hM = _num(user['height_cm'], 170) / 100.0;
    final defaultBmi = hM > 0 ? _round2(wKg / (hM * hM)) : 0.0;

    return {
      'date': d,
      'water': {
        'amount_ml': water.isNotEmpty ? water.first['amount_ml'] : 0,
        'goal_ml': water.isNotEmpty ? water.first['goal_ml'] : (user['water_goal_ml'] ?? 2500),
      },
      'sleep': {
        'duration_hours': sleep.isNotEmpty ? sleep.first['duration_hours'] : 0,
        'goal_hours': user['sleep_goal_hours'] ?? 8.0,
        'bed_time': sleep.isNotEmpty ? sleep.first['bed_time'] : '23:00',
        'wake_time': sleep.isNotEmpty ? sleep.first['wake_time'] : '07:00',
        'quality': sleep.isNotEmpty ? sleep.first['quality'] : 'Good',
      },
      'steps': {
        'steps': steps.isNotEmpty ? steps.first['steps'] : 0,
        'goal_steps': steps.isNotEmpty ? steps.first['goal_steps'] : (user['steps_goal'] ?? 8000),
        'distance_km': steps.isNotEmpty ? steps.first['distance_km'] : 0,
        'calories_burned': steps.isNotEmpty ? steps.first['calories_burned'] : 0,
      },
      'weight': {
        'current_kg': weights.isNotEmpty ? weights.first['weight_kg'] : wKg,
        'target_kg': user['target_weight_kg'] ?? 65,
        'bmi': weights.isNotEmpty ? weights.first['bmi'] : defaultBmi,
        'history': weights,
      },
      'fasting': {
        'active': activeFast.isNotEmpty ? activeFast.first : null,
        'history': fastHist,
      },
    };
  }

  Future<Map<String, dynamic>> _upsertByUserDate(String table, int userId, String date, Map<String, dynamic> values) async {
    final existing = await _appDb!.query(table, where: 'user_id = ? AND diary_date = ?', whereArgs: [userId, date], limit: 1);
    if (existing.isEmpty) {
      await _appDb!.insert(table, {'user_id': userId, 'diary_date': date, ...values});
    } else {
      await _appDb!.update(table, values, where: 'id = ?', whereArgs: [existing.first['id']]);
    }
    return (await _appDb!.query(table, where: 'user_id = ? AND diary_date = ?', whereArgs: [userId, date], limit: 1)).first;
  }

  Future<Map<String, dynamic>> _updateWater(Map<String, dynamic> user, Map<String, dynamic> b) async {
    final userId = _num(user['id']).toInt();
    final d = (b['diary_date'] ?? _todayIso()).toString().substring(0, 10);
    final existing = await _appDb!.query('water_logs', where: 'user_id = ? AND diary_date = ?', whereArgs: [userId, d], limit: 1);
    final curr = existing.isNotEmpty ? _num(existing.first['amount_ml']).toInt() : 0;
    final nextMl = b['delta_ml'] != null ? math.max(0, curr + _num(b['delta_ml']).round()) : math.max(0, _num(b['amount_ml']).round());
    final goalMl = _num(user['water_goal_ml'], 2500).toInt();
    final row = await _upsertByUserDate('water_logs', userId, d, {
      'amount_ml': nextMl,
      'goal_ml': goalMl,
      'updated_at': DateTime.now().toIso8601String(),
    });
    return {'water': row};
  }

  Future<Map<String, dynamic>> _logWeight(Map<String, dynamic> user, Map<String, dynamic> b) async {
    final userId = _num(user['id']).toInt();
    final d = (b['diary_date'] ?? _todayIso()).toString().substring(0, 10);
    final wKg = _num(b['weight_kg']);
    if (wKg <= 0) throw const LocalApiException(400, 'Valid weight_kg required');
    final hM = _num(user['height_cm'], 170) / 100.0;
    final bmi = hM > 0 ? _round2(wKg / (hM * hM)) : 0.0;
    final targetKg = b['target_weight_kg'] != null ? _num(b['target_weight_kg']) : _num(user['target_weight_kg'], 65);
    await _upsertByUserDate('weight_logs', userId, d, {'weight_kg': wKg, 'bmi': bmi, 'note': ''});
    await _appDb!.update('users', {'weight_kg': wKg, 'target_weight_kg': targetKg}, where: 'id = ?', whereArgs: [userId]);
    final hist = await _appDb!.query('weight_logs', where: 'user_id = ?', whereArgs: [userId], orderBy: 'diary_date DESC', limit: 14);
    return {'current_kg': wKg, 'target_kg': targetKg, 'bmi': bmi, 'history': hist};
  }

  Future<Map<String, dynamic>> _logSleep(int userId, Map<String, dynamic> b) async {
    final d = (b['diary_date'] ?? _todayIso()).toString().substring(0, 10);
    final hrs = _num(b['duration_hours'], -1);
    if (hrs < 0 || hrs > 24) throw const LocalApiException(400, 'duration_hours must be 0..24');
    final row = await _upsertByUserDate('sleep_logs', userId, d, {
      'duration_hours': hrs,
      'bed_time': (b['bed_time'] ?? '23:00').toString(),
      'wake_time': (b['wake_time'] ?? '07:00').toString(),
      'quality': (b['quality'] ?? 'Good').toString(),
      'updated_at': DateTime.now().toIso8601String(),
    });
    return {'sleep': row};
  }

  Future<Map<String, dynamic>> _updateSteps(Map<String, dynamic> user, Map<String, dynamic> b) async {
    final userId = _num(user['id']).toInt();
    final d = (b['diary_date'] ?? _todayIso()).toString().substring(0, 10);
    final existing = await _appDb!.query('steps_logs', where: 'user_id = ? AND diary_date = ?', whereArgs: [userId, d], limit: 1);
    final curr = existing.isNotEmpty ? _num(existing.first['steps']).toInt() : 0;
    final nextSteps = b['delta_steps'] != null ? math.max(0, curr + _num(b['delta_steps']).round()) : math.max(0, _num(b['steps']).round());
    final hCm = _num(user['height_cm'], 170);
    final wKg = _num(user['weight_kg'], 70);
    final strideM = (hCm * 0.415) / 100.0;
    final distKm = _round2((nextSteps * strideM) / 1000.0);
    final burned = _round2(nextSteps * 0.04 * (wKg / 70.0));
    final row = await _upsertByUserDate('steps_logs', userId, d, {
      'steps': nextSteps,
      'goal_steps': _num(user['steps_goal'], 8000).toInt(),
      'distance_km': distKm,
      'calories_burned': burned,
      'updated_at': DateTime.now().toIso8601String(),
    });
    return {'steps': row};
  }

  Future<Map<String, dynamic>> _startFasting(int userId, Map<String, dynamic> b) async {
    final fh = _num(b['fasting_hours'], 16).toInt();
    final eh = 24 - fh;
    final plan = (b['plan_name'] ?? '$fh:$eh').toString();
    final start = DateTime.now();
    final end = start.add(Duration(hours: fh));
    await _appDb!.update('fasting_sessions', {'is_active': 0, 'ended_at': start.toIso8601String()}, where: 'user_id = ? AND is_active = 1', whereArgs: [userId]);
    final localId = await _nextLocalId();
    await _appDb!.insert('fasting_sessions', {
      'id': localId,
      'user_id': userId,
      'plan_name': plan,
      'fasting_hours': fh,
      'eating_hours': eh,
      'started_at': start.toIso8601String(),
      'target_end_at': end.toIso8601String(),
      'is_active': 1,
    });
    final row = (await _appDb!.query('fasting_sessions', where: 'id = ?', whereArgs: [localId], limit: 1)).first;
    return {'session': row};
  }

  Future<Map<String, dynamic>> _endFasting(int userId) async {
    final rows = await _appDb!.query('fasting_sessions', where: 'user_id = ? AND is_active = 1', whereArgs: [userId], orderBy: 'id DESC', limit: 1);
    if (rows.isEmpty) throw const LocalApiException(404, 'No active fasting session');
    final active = rows.first;
    final now = DateTime.now();
    final target = DateTime.tryParse(active['target_end_at'].toString()) ?? now;
    await _appDb!.update(
      'fasting_sessions',
      {'is_active': 0, 'ended_at': now.toIso8601String(), 'is_goal_met': !now.isBefore(target) ? 1 : 0},
      where: 'id = ?',
      whereArgs: [active['id']],
    );
    final updated = (await _appDb!.query('fasting_sessions', where: 'id = ?', whereArgs: [active['id']], limit: 1)).first;
    return {'session': updated};
  }

  Future<Map<String, dynamic>> _getDietPlan(Map<String, dynamic> user) async {
    final dailyBudget = _num(user['daily_calorie_budget'], 2000).toInt();
    const specs = [
      ('B', 'Breakfast', 0.25, ['Oats', 'Boiled Egg']),
      ('SM', 'Morning Snack', 0.10, ['Banana', 'Almonds']),
      ('L', 'Lunch', 0.30, ['Dal', 'Chapati']),
      ('S', 'Evening Snack', 0.10, ['Sprouts', 'Curd']),
      ('D', 'Dinner', 0.25, ['Roti', 'Paneer']),
    ];
    final meals = <Map<String, dynamic>>[];
    for (final s in specs) {
      final suggestions = <Map<String, dynamic>>[];
      for (final term in s.$4) {
        final hits = await _searchCatalogRows(term, s.$1, null, 1, 0);
        if (hits.isNotEmpty) suggestions.add(hits.first);
      }
      meals.add({
        'meal_type': s.$1,
        'display_name': s.$2,
        'target_calories': (dailyBudget * s.$3).round(),
        'suggestions': suggestions,
      });
    }
    return {'daily_calorie_budget': dailyBudget, 'meals': meals};
  }

  Future<Map<String, dynamic>> _lookupBarcode(int userId, String rawCode) async {
    final code = rawCode.replaceAll(RegExp(r'[^0-9A-Za-z]'), '').trim();
    if (code.length < 4) throw const LocalApiException(400, 'Enter valid barcode digits');
    try {
      final resp = await http.get(
        Uri.parse('https://world.openfoodfacts.org/api/v2/product/${Uri.encodeComponent(code)}.json'),
        headers: {'User-Agent': 'HealthFuel/1.0'},
      );
      if (resp.statusCode != 200) throw LocalApiException(404, 'Barcode $code not found');
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      if (decoded['status'] != 1 || decoded['product'] == null) {
        throw LocalApiException(404, 'Barcode $code not found in Open Food Facts');
      }
      final prod = decoded['product'] as Map<String, dynamic>;
      final n = (prod['nutriments'] as Map<String, dynamic>?) ?? {};
      final name = (prod['product_name'] ?? prod['generic_name'] ?? 'Packaged Item ($code)').toString().trim();
      final kcal = _num(n['energy-kcal_100g'], _num(n['energy_100g']) / 4.184);
      final protein = _num(n['proteins_100g']);
      final carbs = _num(n['carbohydrates_100g']);
      final fats = _num(n['fat_100g']);
      final fibre = _num(n['fiber_100g']);
      final serveStr = (prod['serving_size'] ?? '').toString();
      final serveMatch = RegExp(r'(\d+(?:\.\d+)?)\s*g', caseSensitive: false).firstMatch(serveStr);
      final serveWeight = serveMatch != null ? _num(serveMatch.group(1), 100) : 100.0;

      final existing = await _appDb!.query('custom_foods', where: 'user_id = ? AND food_name = ?', whereArgs: [userId, name], limit: 1);
      Map<String, dynamic> cfRow;
      if (existing.isEmpty) {
        final id = await _appDb!.insert('custom_foods', {
          'user_id': userId,
          'food_name': name,
          'food_category': 'PF',
          'calories': _round2(kcal),
          'protein': _round2(protein),
          'fats': _round2(fats),
          'carbs': _round2(carbs),
          'fibre': _round2(fibre),
          'measure_name': serveStr.isNotEmpty ? serveStr.substring(0, math.min(serveStr.length, 28)) : 'serve',
          'measure_weight': serveWeight > 0 ? serveWeight : 100.0,
        });
        cfRow = (await _appDb!.query('custom_foods', where: 'id = ?', whereArgs: [id], limit: 1)).first;
      } else {
        cfRow = existing.first;
      }
      final formatted = _formatCustomFood(cfRow);
      formatted['image_url'] = prod['image_front_small_url'] ?? prod['image_url'];
      return {'food': formatted};
    } on LocalApiException {
      rethrow;
    } catch (e) {
      throw LocalApiException(502, 'Barcode lookup needs internet connection: $e');
    }
  }

  Future<Map<String, dynamic>> _getProgressPhotos(int userId) async {
    final rows = await _appDb!.query(
      'progress_photos',
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'diary_date DESC, id DESC',
      limit: 60,
    );
    return {'photos': rows};
  }

  Future<Map<String, dynamic>> _addProgressPhoto(int userId, Map<String, dynamic> b) async {
    final img = (b['image_base64'] ?? '').toString();
    if (img.length < 16) throw const LocalApiException(400, 'Photo required');
    final localId = await _nextLocalId();
    await _appDb!.insert('progress_photos', {
      'id': localId,
      'user_id': userId,
      'diary_date': (b['diary_date'] ?? _todayIso()).toString().substring(0, 10),
      'image_base64': img,
      'weight_kg': b['weight_kg'] != null ? _num(b['weight_kg']) : null,
      'note': (b['note'] ?? '').toString().trim(),
    });
    final row = (await _appDb!.query('progress_photos', where: 'id = ?', whereArgs: [localId], limit: 1)).first;
    return {'photo': row};
  }

  Future<Map<String, dynamic>> _getStreaks(int userId) async {
    final foodDays = await _appDb!.rawQuery('SELECT DISTINCT diary_date FROM food_logs WHERE user_id = ?', [userId]);
    final histDays = await _appDb!.rawQuery('SELECT diary_date FROM food_history_cache WHERE user_id = ? AND entry_count > 0', [userId]);
    final dateSet = <String>{
      ...foodDays.map((r) => (r['diary_date'] ?? '').toString()),
      ...histDays.map((r) => (r['diary_date'] ?? '').toString()),
    }..removeWhere((d) => d.isEmpty);

    var streak = 0;
    var cursor = DateTime.now();
    for (var i = 0; i < 60; i++) {
      final iso = cursor.toIso8601String().substring(0, 10);
      if (dateSet.contains(iso)) {
        streak++;
      } else if (i > 0) {
        break;
      }
      cursor = cursor.subtract(const Duration(days: 1));
    }
    final waterRows = await _appDb!.rawQuery('SELECT COUNT(*) AS cnt FROM water_logs WHERE user_id = ? AND amount_ml >= goal_ml', [userId]);
    final workoutRows = await _appDb!.rawQuery('SELECT COUNT(*) AS cnt FROM workout_logs WHERE user_id = ?', [userId]);
    final photoRows = await _appDb!.rawQuery('SELECT COUNT(*) AS cnt FROM progress_photos WHERE user_id = ?', [userId]);
    final cached = await _getEndpointCache(userId, 'streaks');
    final cStreak = _num(cached?['current_streak_days']).toInt();
    final cLogged = _num(cached?['total_logged_days']).toInt();
    final cWater = _num(cached?['water_goal_days']).toInt();
    final cWorkouts = _num(cached?['workouts_completed']).toInt();
    final cPhotos = _num(cached?['progress_photos_count']).toInt();

    final finalStreak = math.max(streak, cStreak);
    final totalLogged = math.max(dateSet.length, cLogged);
    final waterCnt = math.max(_num(waterRows.first['cnt']).toInt(), cWater);
    final workoutCnt = math.max(_num(workoutRows.first['cnt']).toInt(), cWorkouts);
    final photoCnt = math.max(_num(photoRows.first['cnt']).toInt(), cPhotos);

    return {
      'current_streak_days': finalStreak,
      'total_logged_days': totalLogged,
      'water_goal_days': waterCnt,
      'workouts_completed': workoutCnt,
      'progress_photos_count': photoCnt,
      'badges': [
        {'key': 'first_bite', 'title': 'First Bite', 'unlocked': totalLogged >= 1},
        {'key': 'streak_7', 'title': '7-Day Streak', 'unlocked': finalStreak >= 7},
        {'key': 'hydration_hero', 'title': 'Hydration Hero', 'unlocked': waterCnt >= 1},
        {'key': 'workout_warrior', 'title': 'Iron Consistency', 'unlocked': workoutCnt >= 3},
        {'key': 'transformation', 'title': 'Progress Snap', 'unlocked': photoCnt >= 1},
      ],
    };
  }

  // --- Offline Database Synchronization & Cache Helpers ---

  Future<Map<String, dynamic>?> _getEndpointCache(int userId, String key) async {
    final rows = await _appDb!.query(
      'endpoint_cache',
      where: 'user_id = ? AND cache_key = ?',
      whereArgs: [userId, key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    try {
      final decoded = jsonDecode((rows.first['payload_json'] ?? '{}').toString());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveEndpointCache(int userId, String key, Map<String, dynamic> payload) async {
    await init();
    await _appDb!.insert(
      'endpoint_cache',
      {
        'user_id': userId,
        'cache_key': key,
        'payload_json': jsonEncode(payload),
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> saveUserFromServer(Map<String, dynamic> userJson) async {
    await init();
    final userId = _num(userJson['id']).toInt();
    if (userId <= 0) return;
    final values = <String, dynamic>{
      'id': userId,
      'name': (userJson['name'] ?? 'User').toString(),
      'email': userJson['email']?.toString(),
      'phone': userJson['phone']?.toString(),
      'gender': (userJson['gender'] ?? 'male').toString(),
      'age': _num(userJson['age'], 28).toInt(),
      'height_cm': _num(userJson['height_cm'], 170),
      'weight_kg': _num(userJson['weight_kg'], 70),
      'target_weight_kg': _num(userJson['target_weight_kg'], 65),
      'activity_level': (userJson['activity_level'] ?? 'moderate').toString(),
      'goal_type': (userJson['goal_type'] ?? 'maintain').toString(),
      'bmr': _num(userJson['bmr'], 1650),
      'tdee': _num(userJson['tdee'], 2550),
      'daily_calorie_budget': _num(userJson['daily_calorie_budget'], 2000).toInt(),
      'protein_budget_g': _num(userJson['protein_budget_g'], 100),
      'carbs_budget_g': _num(userJson['carbs_budget_g'], 250),
      'fats_budget_g': _num(userJson['fats_budget_g'], 67),
      'fibre_budget_g': _num(userJson['fibre_budget_g'], 28),
      'water_goal_ml': _num(userJson['water_goal_ml'], 2500).toInt(),
      'steps_goal': _num(userJson['steps_goal'], 8000).toInt(),
      'sleep_goal_hours': _num(userJson['sleep_goal_hours'], 8.0),
      'onboarding_completed': userJson['onboarding_completed'] == false ? 0 : 1,
      'updated_at': DateTime.now().toIso8601String(),
    };
    await _appDb!.transaction((txn) async {
      final existing = await txn.query('users', where: 'id = ?', whereArgs: [userId], limit: 1);
      if (existing.isEmpty) {
        if (values['email'] != null) {
          await txn.delete('users', where: 'lower(email) = lower(?) AND id != ?', whereArgs: [values['email'], userId]);
        }
        await txn.insert('users', values);
      } else {
        await txn.update('users', values, where: 'id = ?', whereArgs: [userId]);
      }

      final mealBudgets = (userJson['meal_budgets'] as List<dynamic>?) ?? const [];
      for (final raw in mealBudgets) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        final mtInt = _num(m['meal_type_int']).toInt();
        final prefVals = {
          'user_id': userId,
          'meal_type': (m['meal_type'] ?? 'B').toString(),
          'meal_type_int': mtInt,
          'display_name': (m['display_name'] ?? 'Meal').toString(),
          'calories': _num(m['calories']).round(),
          'calories_percent': _num(m['calories_percent'], 25),
          'protein_budget': _num(m['protein_budget']),
          'carbs_budget': _num(m['carbs_budget']),
          'fats_budget': _num(m['fats_budget']),
          'fibre_budget': _num(m['fibre_budget']),
        };
        final exPref = await txn.query(
          'user_meal_preferences',
          where: 'user_id = ? AND meal_type_int = ?',
          whereArgs: [userId, mtInt],
          limit: 1,
        );
        if (exPref.isEmpty) {
          await txn.insert('user_meal_preferences', prefVals);
        } else {
          await txn.update('user_meal_preferences', prefVals, where: 'id = ?', whereArgs: [exPref.first['id']]);
        }
      }
    });
    await _setLocalState('active_user_id', '$userId');
  }

  Future<Map<String, dynamic>?> getCachedUser() async {
    await init();
    final activeRaw = await _getLocalState('active_user_id');
    final activeId = int.tryParse(activeRaw ?? '') ?? 0;
    if (activeId <= 0) return null;
    final rows = await _appDb!.query('users', where: 'id = ?', whereArgs: [activeId], limit: 1);
    if (rows.isEmpty) return null;
    return _sanitizeUser(rows.first);
  }

  Future<void> clearCachedSession() async {
    await init();
    await _appDb!.delete('local_state', where: 'key = ?', whereArgs: ['active_user_id']);
  }

  Future<void> deleteCachedUserData(int userId) async {
    await init();
    await _appDb!.transaction((txn) async {
      for (final table in const [
        'user_meal_preferences',
        'custom_foods',
        'food_logs',
        'my_meals',
        'workout_logs',
        'water_logs',
        'weight_logs',
        'sleep_logs',
        'steps_logs',
        'fasting_sessions',
        'progress_photos',
        'food_history_cache',
        'endpoint_cache',
        'pending_sync_ops',
      ]) {
        await txn.delete(table, where: 'user_id = ?', whereArgs: [userId]);
      }
      await txn.delete('users', where: 'id = ?', whereArgs: [userId]);
      await txn.delete('local_state', where: 'key = ?', whereArgs: ['active_user_id']);
    });
  }

  Future<void> saveDailyLogFromServer(int userId, String date, Map<String, dynamic> data) async {
    await init();
    final d = date.substring(0, 10);
    await _appDb!.transaction((txn) async {
      await txn.delete('food_logs', where: 'user_id = ? AND diary_date = ? AND id > 0', whereArgs: [userId, d]);
      final meals = (data['meals'] as List<dynamic>?) ?? const [];
      var entryCount = 0;
      for (final rawMeal in meals) {
        if (rawMeal is! Map) continue;
        final mealType = (rawMeal['meal_type'] ?? 'B').toString();
        final mealTypeInt = _num(rawMeal['meal_type_int']).toInt();
        final entries = (rawMeal['entries'] as List<dynamic>?) ?? const [];
        for (final rawEntry in entries) {
          if (rawEntry is! Map) continue;
          final e = Map<String, dynamic>.from(rawEntry);
          final eid = _num(e['id']).toInt();
          if (eid <= 0) continue;
          entryCount++;
          await txn.insert(
            'food_logs',
            {
              'id': eid,
              'user_id': userId,
              'diary_date': (e['diary_date'] ?? d).toString().substring(0, 10),
              'meal_type': (e['meal_type'] ?? mealType).toString(),
              'meal_type_int': e['meal_type_int'] != null ? _num(e['meal_type_int']).toInt() : mealTypeInt,
              'food_id': _num(e['food_id']).toInt(),
              'is_custom_food': (e['is_custom_food'] == true || _num(e['is_custom_food']).toInt() == 1) ? 1 : 0,
              'food_name': (e['food_name'] ?? 'Food').toString(),
              'measure_id': e['measure_id'] != null ? _num(e['measure_id']).toInt() : null,
              'measure_name': (e['measure_name'] ?? 'serve').toString(),
              'measure_weight': _num(e['measure_weight'], 100),
              'quantity': _num(e['quantity'], 1),
              'calories': _num(e['calories']),
              'protein': _num(e['protein']),
              'fats': _num(e['fats']),
              'carbs': _num(e['carbs']),
              'fibre': _num(e['fibre']),
              for (final k in _microTargets.keys) k: _num(e[k]),
              if (e['consumed_at'] != null) 'consumed_at': e['consumed_at'].toString(),
              if (e['created_at'] != null) 'created_at': e['created_at'].toString(),
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
      final consumed = (data['consumed'] as Map<String, dynamic>?) ?? const {};
      if (entryCount > 0) {
        await txn.insert(
          'food_history_cache',
          {
            'user_id': userId,
            'diary_date': d,
            'calories': _num(consumed['calories']),
            'protein': _num(consumed['protein']),
            'fats': _num(consumed['fats']),
            'carbs': _num(consumed['carbs']),
            'fibre': _num(consumed['fibre']),
            'entry_count': entryCount,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } else {
        final localRows = await txn.query('food_logs', where: 'user_id = ? AND diary_date = ?', whereArgs: [userId, d]);
        if (localRows.isEmpty) {
          await txn.delete('food_history_cache', where: 'user_id = ? AND diary_date = ?', whereArgs: [userId, d]);
        }
      }
    });
  }

  Future<void> saveHistoryFromServer(int userId, List<dynamic> historyRows) async {
    await init();
    await _appDb!.transaction((txn) async {
      for (final raw in historyRows) {
        if (raw is! Map) continue;
        final r = Map<String, dynamic>.from(raw);
        final d = (r['diary_date'] ?? '').toString();
        if (d.isEmpty) continue;
        await txn.insert(
          'food_history_cache',
          {
            'user_id': userId,
            'diary_date': d.substring(0, 10),
            'calories': _num(r['calories']),
            'protein': _num(r['protein']),
            'fats': _num(r['fats']),
            'carbs': _num(r['carbs']),
            'fibre': _num(r['fibre']),
            'entry_count': _num(r['entry_count']).toInt(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> saveWorkoutLogsFromServer(int userId, String date, List<dynamic> logs) async {
    await init();
    final d = date.substring(0, 10);
    await _appDb!.transaction((txn) async {
      await txn.delete('workout_logs', where: 'user_id = ? AND diary_date = ? AND id > 0', whereArgs: [userId, d]);
      for (final raw in logs) {
        if (raw is! Map) continue;
        final w = Map<String, dynamic>.from(raw);
        final wid = _num(w['id']).toInt();
        if (wid <= 0) continue;
        await txn.insert(
          'workout_logs',
          {
            'id': wid,
            'user_id': userId,
            'diary_date': (w['diary_date'] ?? d).toString().substring(0, 10),
            'workout_id': _num(w['workout_id']).toInt(),
            'workout_name': (w['workout_name'] ?? 'Workout').toString(),
            'level': (w['level'] ?? '').toString(),
            'category': (w['category'] ?? '').toString(),
            'duration_mins': _num(w['duration_mins']),
            'distance_km': _num(w['distance_km']),
            'reps': _num(w['reps']).toInt(),
            'met': _num(w['met']),
            'calories_burned': _num(w['calories_burned']),
            if (w['created_at'] != null) 'created_at': w['created_at'].toString(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> saveTrackersDailyFromServer(int userId, String date, Map<String, dynamic> data) async {
    await init();
    final d = (data['date'] ?? date).toString().substring(0, 10);
    final water = (data['water'] as Map<String, dynamic>?) ?? const {};
    final sleep = (data['sleep'] as Map<String, dynamic>?) ?? const {};
    final steps = (data['steps'] as Map<String, dynamic>?) ?? const {};
    final weight = (data['weight'] as Map<String, dynamic>?) ?? const {};
    final fasting = (data['fasting'] as Map<String, dynamic>?) ?? const {};

    await _appDb!.transaction((txn) async {
      Future<void> upsertTxn(String table, String dt, Map<String, dynamic> vals) async {
        final ex = await txn.query(table, where: 'user_id = ? AND diary_date = ?', whereArgs: [userId, dt], limit: 1);
        if (ex.isEmpty) {
          await txn.insert(table, {'user_id': userId, 'diary_date': dt, ...vals});
        } else {
          await txn.update(table, vals, where: 'id = ?', whereArgs: [ex.first['id']]);
        }
      }

      if (water.isNotEmpty) {
        await upsertTxn('water_logs', d, {
          'amount_ml': _num(water['amount_ml']).toInt(),
          'goal_ml': _num(water['goal_ml'], 2500).toInt(),
          'updated_at': DateTime.now().toIso8601String(),
        });
      }
      if (sleep.isNotEmpty) {
        await upsertTxn('sleep_logs', d, {
          'duration_hours': _num(sleep['duration_hours']),
          'bed_time': (sleep['bed_time'] ?? '23:00').toString(),
          'wake_time': (sleep['wake_time'] ?? '07:00').toString(),
          'quality': (sleep['quality'] ?? 'Good').toString(),
          'updated_at': DateTime.now().toIso8601String(),
        });
      }
      if (steps.isNotEmpty) {
        await upsertTxn('steps_logs', d, {
          'steps': _num(steps['steps']).toInt(),
          'goal_steps': _num(steps['goal_steps'], 8000).toInt(),
          'distance_km': _num(steps['distance_km']),
          'calories_burned': _num(steps['calories_burned']),
          'updated_at': DateTime.now().toIso8601String(),
        });
      }
      final wHist = (weight['history'] as List<dynamic>?) ?? const [];
      for (final rawW in wHist) {
        if (rawW is! Map) continue;
        final wd = (rawW['diary_date'] ?? '').toString();
        if (wd.isEmpty) continue;
        await upsertTxn('weight_logs', wd.substring(0, 10), {
          'weight_kg': _num(rawW['weight_kg']),
          'bmi': _num(rawW['bmi']),
          'note': (rawW['note'] ?? '').toString(),
        });
      }
      if (weight['current_kg'] != null || weight['target_kg'] != null) {
        await txn.update(
          'users',
          {
            if (weight['current_kg'] != null) 'weight_kg': _num(weight['current_kg']),
            if (weight['target_kg'] != null) 'target_weight_kg': _num(weight['target_kg']),
          },
          where: 'id = ?',
          whereArgs: [userId],
        );
      }

      if (fasting.isNotEmpty) {
        await txn.delete('fasting_sessions', where: 'user_id = ? AND id > 0', whereArgs: [userId]);
        final allFast = <dynamic>[
          if (fasting['active'] != null) fasting['active'],
          ...((fasting['history'] as List<dynamic>?) ?? const []),
        ];
        for (final rawF in allFast) {
          if (rawF is! Map) continue;
          final f = Map<String, dynamic>.from(rawF);
          final fid = _num(f['id']).toInt();
          if (fid <= 0) continue;
          await txn.insert(
            'fasting_sessions',
            {
              'id': fid,
              'user_id': userId,
              'plan_name': (f['plan_name'] ?? '16:8').toString(),
              'fasting_hours': _num(f['fasting_hours'], 16).toInt(),
              'eating_hours': _num(f['eating_hours'], 8).toInt(),
              'started_at': (f['started_at'] ?? DateTime.now().toIso8601String()).toString(),
              'target_end_at': (f['target_end_at'] ?? DateTime.now().toIso8601String()).toString(),
              'ended_at': f['ended_at']?.toString(),
              'is_active': (f['is_active'] == true || _num(f['is_active']).toInt() == 1) ? 1 : 0,
              'is_goal_met': (f['is_goal_met'] == true || _num(f['is_goal_met']).toInt() == 1) ? 1 : 0,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
    });
  }

  Future<void> saveSavedMealsFromServer(int userId, List<dynamic> meals) async {
    await init();
    await _appDb!.transaction((txn) async {
      await txn.delete('my_meals', where: 'user_id = ? AND id > 0', whereArgs: [userId]);
      for (final raw in meals) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        final mid = _num(m['id']).toInt();
        if (mid <= 0) continue;
        await txn.insert(
          'my_meals',
          {
            'id': mid,
            'user_id': userId,
            'name': (m['name'] ?? 'Saved Meal').toString(),
            'meal_type': (m['meal_type'] ?? 'L').toString(),
            'items_json': m['items_json']?.toString() ?? jsonEncode(m['items'] ?? const []),
            'total_calories': _num(m['total_calories']),
            'total_protein': _num(m['total_protein']),
            'total_fats': _num(m['total_fats']),
            'total_carbs': _num(m['total_carbs']),
            'total_fibre': _num(m['total_fibre']),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> saveProgressPhotosFromServer(int userId, List<dynamic> photos) async {
    await init();
    await _appDb!.transaction((txn) async {
      await txn.delete('progress_photos', where: 'user_id = ? AND id > 0', whereArgs: [userId]);
      for (final raw in photos) {
        if (raw is! Map) continue;
        final ph = Map<String, dynamic>.from(raw);
        final pid = _num(ph['id']).toInt();
        if (pid <= 0) continue;
        await txn.insert(
          'progress_photos',
          {
            'id': pid,
            'user_id': userId,
            'diary_date': (ph['diary_date'] ?? _todayIso()).toString().substring(0, 10),
            'image_base64': (ph['image_base64'] ?? '').toString(),
            'weight_kg': ph['weight_kg'] != null ? _num(ph['weight_kg']) : null,
            'note': (ph['note'] ?? '').toString(),
            if (ph['created_at'] != null) 'created_at': ph['created_at'].toString(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> saveCustomFoodFromServer(int userId, Map<String, dynamic> foodJson) async {
    await init();
    if (foodJson['is_custom_food'] != true) return;
    final fid = _num(foodJson['food_id']).toInt();
    if (fid <= 0) return;
    final defM = (foodJson['default_measure'] as Map<String, dynamic>?) ?? const {};
    await _appDb!.insert(
      'custom_foods',
      {
        'id': fid,
        'user_id': userId,
        'food_name': (foodJson['food_name'] ?? 'Custom Food').toString(),
        'food_category': (foodJson['food_category'] ?? 'C').toString(),
        'calories': _num(foodJson['calories_per_100g']),
        'protein': _num(foodJson['protein_per_100g']),
        'fats': _num(foodJson['fats_per_100g']),
        'carbs': _num(foodJson['carbs_per_100g']),
        'fibre': _num(foodJson['fibre_per_100g']),
        'measure_name': (defM['measure_name'] ?? 'serve').toString(),
        'measure_weight': _num(defM['measure_weight'], 100),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, dynamic>> handleOfflineMutation(
    String method,
    String pathWithQuery, {
    Map<String, dynamic>? body,
    String? token,
  }) async {
    final result = await handle(method, pathWithQuery, body: body, token: token);
    final user = await _requireUser(token);
    final userId = _num(user['id']).toInt();
    final path = Uri.parse('http://local$pathWithQuery').path;
    final reqBody = body ?? <String, dynamic>{};

    // Track local_id for offline-created entities so subsequent updates/deletes reconcile cleanly
    int? localId;
    String? entityType;
    if (method == 'POST' && path == '/api/v1/foodlog') {
      localId = _num((result['entry'] as Map?)?['id']).toInt();
      entityType = 'food_log';
    } else if (method == 'POST' && path == '/api/v1/foods/custom') {
      localId = _num((result['food'] as Map?)?['food_id']).toInt();
      entityType = 'custom_food';
    } else if (method == 'POST' && path == '/api/v1/workouts/logs') {
      localId = _num((result['entry'] as Map?)?['id']).toInt();
      entityType = 'workout_log';
    } else if (method == 'POST' && path == '/api/v1/meals') {
      localId = _num((result['meal'] as Map?)?['id']).toInt();
      entityType = 'saved_meal';
    } else if (method == 'POST' && path == '/api/v1/trackers/progress-photos') {
      localId = _num((result['photo'] as Map?)?['id']).toInt();
      entityType = 'progress_photo';
    }

    // Reconcile offline updates/deletes targeting an offline-created (negative ID) row
    if (method == 'DELETE') {
      final segId = int.tryParse(path.split('/').last);
      if (segId != null && segId < 0) {
        await _appDb!.delete(
          'pending_sync_ops',
          where: 'user_id = ? AND local_id = ?',
          whereArgs: [userId, segId],
        );
        return result;
      }
    }
    if (method == 'PATCH' && path.startsWith('/api/v1/foodlog/')) {
      final segId = int.tryParse(path.split('/').last);
      if (segId != null && segId < 0) {
        final queued = await _appDb!.query(
          'pending_sync_ops',
          where: 'user_id = ? AND local_id = ? AND method = ?',
          whereArgs: [userId, segId, 'POST'],
          limit: 1,
        );
        if (queued.isNotEmpty) {
          final merged = Map<String, dynamic>.from(jsonDecode((queued.first['body_json'] ?? '{}').toString()) as Map);
          if (reqBody['quantity'] != null) merged['quantity'] = reqBody['quantity'];
          if (reqBody['meal_type'] != null) merged['meal_type'] = reqBody['meal_type'];
          await _appDb!.update(
            'pending_sync_ops',
            {'body_json': jsonEncode(merged)},
            where: 'id = ?',
            whereArgs: [queued.first['id']],
          );
          return result;
        }
      }
    }

    await _appDb!.insert('pending_sync_ops', {
      'user_id': userId,
      'method': method,
      'path': pathWithQuery,
      'body_json': jsonEncode(reqBody),
      'local_id': localId,
      'entity_type': entityType,
    });
    return result;
  }

  Future<List<Map<String, dynamic>>> getPendingOps(int userId) async {
    await init();
    return _appDb!.query('pending_sync_ops', where: 'user_id = ?', whereArgs: [userId], orderBy: 'id ASC');
  }

  Future<void> removePendingOp(int opId) async {
    await init();
    await _appDb!.delete('pending_sync_ops', where: 'id = ?', whereArgs: [opId]);
  }

  Future<void> remapPendingCustomFoodId(int userId, int oldNegId, int newServerId) async {
    await init();
    final ops = await getPendingOps(userId);
    for (final op in ops) {
      final raw = (op['body_json'] ?? '{}').toString();
      if (!raw.contains('$oldNegId')) continue;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        var changed = false;
        if (decoded['is_custom_food'] == true && _num(decoded['food_id']).toInt() == oldNegId) {
          decoded['food_id'] = newServerId;
          changed = true;
        }
        if (decoded['items'] is List) {
          for (final it in decoded['items'] as List) {
            if (it is Map && it['is_custom_food'] == true && _num(it['food_id']).toInt() == oldNegId) {
              it['food_id'] = newServerId;
              changed = true;
            }
          }
        }
        if (changed) {
          await _appDb!.update('pending_sync_ops', {'body_json': jsonEncode(decoded)}, where: 'id = ?', whereArgs: [op['id']]);
        }
      }
    }
  }
}
