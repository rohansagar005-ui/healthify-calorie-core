import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import 'local_api_engine.dart';

class ApiException implements Exception {
  final int statusCode;
  final String message;
  const ApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class ApiClient {
  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: '');
  static const String cloudBackendUrl = 'https://healthify-calorie-backend.onrender.com';

  static String defaultBaseUrl() {
    if (_envBaseUrl.isNotEmpty) return _envBaseUrl;
    if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS)) {
      return cloudBackendUrl;
    }
    return 'http://localhost:4000';
  }

  String baseUrl = defaultBaseUrl();
  String? _accessToken;
  String? _refreshToken;
  final http.Client _http;
  final bool _explicitHttpClient;
  final LocalApiEngine _localEngine = LocalApiEngine();
  bool useLocalEngine = false;

  ApiClient({http.Client? client})
      : _http = client ?? http.Client(),
        _explicitHttpClient = client != null {
    if (_explicitHttpClient || kIsWeb) {
      useLocalEngine = false;
    }
  }

  bool get isAuthenticated => _accessToken != null && _accessToken!.isNotEmpty;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _accessToken = prefs.getString('access_token');
    _refreshToken = prefs.getString('refresh_token');
    useLocalEngine = false;
  }

  Future<void> setConnectionMode({required bool offline, String? serverUrl}) async {
    final prefs = await SharedPreferences.getInstance();
    if (kIsWeb) {
      useLocalEngine = false;
    } else {
      useLocalEngine = offline;
      await prefs.setString('connection_mode', offline ? 'local' : 'remote');
    }
    if (serverUrl != null && serverUrl.trim().isNotEmpty) {
      baseUrl = serverUrl.trim().replaceAll(RegExp(r'/$'), '');
      await prefs.setString('api_base_url', baseUrl);
    }
    if (useLocalEngine) {
      try {
        await _localEngine.init();
      } catch (_) {
        useLocalEngine = false;
      }
    }
  }

  Future<void> setBaseUrl(String url) async {
    await setConnectionMode(offline: false, serverUrl: url);
  }

  Future<void> _saveTokens(String access, String refresh) async {
    _accessToken = access;
    _refreshToken = refresh;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('access_token', access);
    await prefs.setString('refresh_token', refresh);
  }

  Future<void> clearTokens() async {
    _accessToken = null;
    _refreshToken = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('access_token');
    await prefs.remove('refresh_token');
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool auth = true,
    bool retryRefresh = true,
  }) async {
    if (useLocalEngine && !kIsWeb) {
      try {
        return await _localEngine.handle(method, path, body: body, token: auth ? _accessToken : null);
      } on LocalApiException catch (e) {
        throw ApiException(e.statusCode, e.message);
      }
    }

    final uri = Uri.parse('$baseUrl$path');
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (auth && _accessToken != null) {
      headers['Authorization'] = 'Bearer $_accessToken';
    }

    late http.Response res;
    final encoded = body != null ? jsonEncode(body) : null;
    const reqTimeout = Duration(seconds: 65);
    switch (method) {
      case 'GET':
        res = await _http.get(uri, headers: headers).timeout(reqTimeout);
        break;
      case 'POST':
        res = await _http.post(uri, headers: headers, body: encoded).timeout(reqTimeout);
        break;
      case 'PUT':
        res = await _http.put(uri, headers: headers, body: encoded).timeout(reqTimeout);
        break;
      case 'PATCH':
        res = await _http.patch(uri, headers: headers, body: encoded).timeout(reqTimeout);
        break;
      case 'DELETE':
        res = await _http.delete(uri, headers: headers, body: encoded).timeout(reqTimeout);
        break;
      default:
        throw ArgumentError('Unsupported HTTP method: $method');
    }

    if (res.statusCode == 401 && auth && retryRefresh && _refreshToken != null) {
      final refreshed = await _tryRefresh();
      if (refreshed) {
        return _request(method, path, body: body, auth: true, retryRefresh: false);
      }
    }

    final decoded = res.body.isNotEmpty
        ? jsonDecode(res.body) as Map<String, dynamic>
        : <String, dynamic>{};

    if (res.statusCode >= 400) {
      throw ApiException(res.statusCode, (decoded['error'] as String?) ?? 'Request failed (${res.statusCode})');
    }
    return decoded;
  }

  Future<bool> _tryRefresh() async {
    if (_refreshToken == null) return false;
    try {
      final res = await _http.post(
        Uri.parse('$baseUrl/api/v1/auth/refresh'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'refresh_token': _refreshToken}),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        await _saveTokens(data['access_token'] as String, data['refresh_token'] as String);
        return true;
      }
    } catch (_) {}
    await clearTokens();
    return false;
  }

  Future<UserProfile> signup({
    required String name,
    required String email,
    required String password,
    required String gender,
    required int age,
    required double heightCm,
    required double weightKg,
    required String activityLevel,
    required String goalType,
  }) async {
    final data = await _request(
      'POST',
      '/api/v1/auth/signup',
      auth: false,
      body: {
        'name': name,
        'email': email,
        'password': password,
        'gender': gender,
        'age': age,
        'height_cm': heightCm,
        'weight_kg': weightKg,
        'activity_level': activityLevel,
        'goal_type': goalType,
      },
    );
    await _saveTokens(data['access_token'] as String, data['refresh_token'] as String);
    return UserProfile.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<UserProfile> login({required String identifier, required String password}) async {
    final data = await _request(
      'POST',
      '/api/v1/auth/login',
      auth: false,
      body: {'identifier': identifier, 'password': password},
    );
    await _saveTokens(data['access_token'] as String, data['refresh_token'] as String);
    return UserProfile.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<String?> sendOtp(String identifier) async {
    final data = await _request(
      'POST',
      '/api/v1/auth/otp/send',
      auth: false,
      body: {'identifier': identifier},
    );
    return data['dev_otp'] as String?;
  }

  Future<UserProfile> verifyOtp({
    required String identifier,
    required String code,
    String? name,
  }) async {
    final data = await _request(
      'POST',
      '/api/v1/auth/otp/verify',
      auth: false,
      body: {'identifier': identifier, 'code': code, 'name': ?name},
    );
    await _saveTokens(data['access_token'] as String, data['refresh_token'] as String);
    return UserProfile.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<void> logout() async {
    try {
      await _request('POST', '/api/v1/auth/logout', auth: false, body: {'refresh_token': _refreshToken});
    } catch (_) {}
    await clearTokens();
  }

  Future<UserProfile> getMe() async {
    final data = await _request('GET', '/api/v1/auth/me');
    return UserProfile.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<UserProfile> updateProfile({
    required String name,
    required String gender,
    required int age,
    required double heightCm,
    required double weightKg,
    double? targetWeightKg,
    required String activityLevel,
    required String goalType,
    int? waterGoalMl,
    int? stepsGoal,
    double? sleepGoalHours,
    int? customCalorieBudget,
  }) async {
    final data = await _request(
      'PUT',
      '/api/v1/auth/profile',
      body: {
        'name': name,
        'gender': gender,
        'age': age,
        'height_cm': heightCm,
        'weight_kg': weightKg,
        'target_weight_kg': ?targetWeightKg,
        'activity_level': activityLevel,
        'goal_type': goalType,
        'water_goal_ml': ?waterGoalMl,
        'steps_goal': ?stepsGoal,
        'sleep_goal_hours': ?sleepGoalHours,
        'daily_calorie_budget': customCalorieBudget,
      },
    );
    return UserProfile.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<List<FoodItem>> searchFoods({
    required String query,
    String mealType = 'B',
    String? category,
    bool includeGlobal = false,
    int limit = 40,
    int offset = 0,
  }) async {
    final params = <String, String>{
      'q': query,
      'meal_type': mealType,
      'limit': '$limit',
      'offset': '$offset',
      if (includeGlobal) 'include_global': 'true',
      if (category != null && category.isNotEmpty) 'category': category,
    };
    final qs = Uri(queryParameters: params).query;
    final data = await _request('GET', '/api/v1/foods/search?$qs');
    return ((data['items'] as List<dynamic>?) ?? [])
        .map((e) => FoodItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<DietPlanMeal>> getDietPlan() async {
    final data = await _request('GET', '/api/v1/foods/diet-plan');
    return ((data['meals'] as List<dynamic>?) ?? [])
        .map((e) => DietPlanMeal.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<FoodItem> lookupBarcode(String code) async {
    final clean = code.replaceAll(RegExp(r'[^0-9A-Za-z]'), '').trim();
    final data = await _request('GET', '/api/v1/foods/barcode/$clean');
    return FoodItem.fromJson(data['food'] as Map<String, dynamic>);
  }

  Future<String?> getGeminiKey() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('user_gemini_api_key');
  }

  Future<String?> getGeminiModel() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('user_gemini_model');
  }

  Future<void> setGeminiKey(String? key, {String? activeModel}) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = key?.trim() ?? '';
    if (trimmed.isEmpty) {
      await prefs.remove('user_gemini_api_key');
      await prefs.remove('user_gemini_model');
    } else {
      await prefs.setString('user_gemini_api_key', trimmed);
      if (activeModel != null && activeModel.trim().isNotEmpty) {
        await prefs.setString('user_gemini_model', activeModel.trim());
      }
    }
  }

  Future<String?> testAndSaveGeminiKey(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await setGeminiKey('');
      return null;
    }
    final res = await _request(
      'POST',
      '/api/v1/foods/test-gemini-key',
      body: {
        'gemini_api_key': trimmed,
        'gemini_model': 'gemini-4-hydrogen',
      },
    );
    final activeModel = (res['active_model'] as String?) ?? 'gemini-4-hydrogen';
    await setGeminiKey(trimmed, activeModel: activeModel);
    return activeModel;
  }

  Future<SnapAnalysisResult> snapAnalyzeFood({
    String? imageBase64,
    String? mimeType,
    String? filename,
    String? hint,
    List<String>? detectedLabels,
    String? geminiApiKey,
    String mealType = 'L',
  }) async {
    final savedKey = geminiApiKey ?? await getGeminiKey();
    final savedModel = await getGeminiModel();
    final data = await _request(
      'POST',
      '/api/v1/foods/snap-analyze',
      body: {
        'image_base64': ?imageBase64,
        'mime_type': ?mimeType,
        'filename': ?filename,
        'hint': ?hint,
        if (detectedLabels != null && detectedLabels.isNotEmpty) 'detected_labels': detectedLabels,
        if (savedKey != null && savedKey.isNotEmpty) 'gemini_api_key': savedKey,
        'gemini_model': (savedModel != null && savedModel.isNotEmpty) ? savedModel : 'gemini-4-hydrogen',
        'meal_type': mealType,
      },
    );
    return SnapAnalysisResult.fromJson(data);
  }

  Future<FoodItem> createCustomFood({
    required String foodName,
    required double caloriesPer100g,
    required double proteinPer100g,
    required double fatsPer100g,
    required double carbsPer100g,
    required double fibrePer100g,
    required String measureName,
    required double measureWeight,
  }) async {
    final data = await _request(
      'POST',
      '/api/v1/foods/custom',
      body: {
        'food_name': foodName,
        'calories_per_100g': caloriesPer100g,
        'protein_per_100g': proteinPer100g,
        'fats_per_100g': fatsPer100g,
        'carbs_per_100g': carbsPer100g,
        'fibre_per_100g': fibrePer100g,
        'measure_name': measureName,
        'measure_weight': measureWeight,
      },
    );
    return FoodItem.fromJson(data['food'] as Map<String, dynamic>);
  }

  Future<DailySummary> getDailyLog(String date) async {
    final data = await _request('GET', '/api/v1/foodlog/daily?date=$date');
    return DailySummary.fromJson(data);
  }

  Future<FoodLogEntry> logFood({
    required String diaryDate,
    required String mealType,
    required int foodId,
    required bool isCustomFood,
    int? measureId,
    required String measureName,
    required double measureWeight,
    required double quantity,
  }) async {
    final data = await _request(
      'POST',
      '/api/v1/foodlog',
      body: {
        'diary_date': diaryDate,
        'meal_type': mealType,
        'food_id': foodId,
        'is_custom_food': isCustomFood,
        'measure_id': measureId,
        'measure_name': measureName,
        'measure_weight': measureWeight,
        'quantity': quantity,
      },
    );
    return FoodLogEntry.fromJson(data['entry'] as Map<String, dynamic>);
  }

  Future<FoodLogEntry> updateFoodLog({
    required int id,
    required double quantity,
    String? mealType,
  }) async {
    final data = await _request(
      'PATCH',
      '/api/v1/foodlog/$id',
      body: {
        'quantity': quantity,
        'meal_type': ?mealType,
      },
    );
    return FoodLogEntry.fromJson(data['entry'] as Map<String, dynamic>);
  }

  Future<void> deleteFoodLog(int id) async {
    await _request('DELETE', '/api/v1/foodlog/$id');
  }

  Future<List<HistoryDay>> getHistory({int days = 7}) async {
    final data = await _request('GET', '/api/v1/foodlog/history?days=$days');
    return ((data['history'] as List<dynamic>?) ?? [])
        .map((e) => HistoryDay.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  // --- Workouts ---
  Future<List<WorkoutItem>> searchWorkouts({
    required String query,
    String? category,
    int limit = 30,
  }) async {
    final params = <String, String>{
      'q': query,
      'limit': '$limit',
      if (category != null && category.isNotEmpty) 'category': category,
    };
    final qs = Uri(queryParameters: params).query;
    final data = await _request('GET', '/api/v1/workouts/search?$qs');
    return ((data['items'] as List<dynamic>?) ?? [])
        .map((e) => WorkoutItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<WorkoutLogEntry>> getWorkoutLogs(String date) async {
    final data = await _request('GET', '/api/v1/workouts/logs?date=$date');
    return ((data['logs'] as List<dynamic>?) ?? [])
        .map((e) => WorkoutLogEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<WorkoutLogEntry> logWorkout({
    required String diaryDate,
    required int workoutId,
    required double durationMins,
    double distanceKm = 0,
    int reps = 0,
  }) async {
    final data = await _request(
      'POST',
      '/api/v1/workouts/logs',
      body: {
        'diary_date': diaryDate,
        'workout_id': workoutId,
        'duration_mins': durationMins,
        'distance_km': distanceKm,
        'reps': reps,
      },
    );
    return WorkoutLogEntry.fromJson(data['entry'] as Map<String, dynamic>);
  }

  Future<void> deleteWorkoutLog(int id) async {
    await _request('DELETE', '/api/v1/workouts/logs/$id');
  }

  Future<List<YogaGuideline>> getYogaGuidelines() async {
    final data = await _request('GET', '/api/v1/workouts/yoga-guidelines');
    return ((data['items'] as List<dynamic>?) ?? [])
        .map((e) => YogaGuideline.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<WorkoutSplit>> getWorkoutSplits() async {
    final data = await _request('GET', '/api/v1/workouts/splits');
    return ((data['splits'] as List<dynamic>?) ?? [])
        .map((e) => WorkoutSplit.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> logWorkoutSplit({
    required String splitKey,
    required String diaryDate,
  }) async {
    await _request(
      'POST',
      '/api/v1/workouts/splits/$splitKey/log',
      body: {'diary_date': diaryDate},
    );
  }

  // --- Saved Meals ---
  Future<List<SavedMeal>> getSavedMeals() async {
    final data = await _request('GET', '/api/v1/meals');
    return ((data['meals'] as List<dynamic>?) ?? [])
        .map((e) => SavedMeal.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<SavedMeal> createSavedMeal({
    required String name,
    required String mealType,
    required List<Map<String, dynamic>> items,
  }) async {
    final data = await _request(
      'POST',
      '/api/v1/meals',
      body: {'name': name, 'meal_type': mealType, 'items': items},
    );
    return SavedMeal.fromJson(data['meal'] as Map<String, dynamic>);
  }

  Future<void> logSavedMeal({
    required int mealId,
    required String diaryDate,
    String? mealType,
  }) async {
    await _request(
      'POST',
      '/api/v1/meals/$mealId/log',
      body: {'diary_date': diaryDate, 'meal_type': ?mealType},
    );
  }

  Future<void> deleteSavedMeal(int mealId) async {
    await _request('DELETE', '/api/v1/meals/$mealId');
  }

  // --- Trackers (Water, Weight, Sleep, Steps, Fasting) ---
  Future<TrackerDailyState> getTrackersDaily(String date) async {
    final data = await _request('GET', '/api/v1/trackers/daily?date=$date');
    return TrackerDailyState.fromJson(data);
  }

  Future<void> updateWater({required String date, int? deltaMl, int? amountMl}) async {
    await _request(
      'POST',
      '/api/v1/trackers/water',
      body: {
        'diary_date': date,
        'delta_ml': ?deltaMl,
        'amount_ml': ?amountMl,
      },
    );
  }

  Future<void> logWeight({required String date, required double weightKg, double? targetWeightKg}) async {
    await _request(
      'POST',
      '/api/v1/trackers/weight',
      body: {
        'diary_date': date,
        'weight_kg': weightKg,
        'target_weight_kg': ?targetWeightKg,
      },
    );
  }

  Future<void> logSleep({
    required String date,
    required double durationHours,
    String bedTime = '23:00',
    String wakeTime = '07:00',
    String quality = 'Good',
  }) async {
    await _request(
      'POST',
      '/api/v1/trackers/sleep',
      body: {
        'diary_date': date,
        'duration_hours': durationHours,
        'bed_time': bedTime,
        'wake_time': wakeTime,
        'quality': quality,
      },
    );
  }

  Future<void> updateSteps({required String date, int? deltaSteps, int? steps}) async {
    await _request(
      'POST',
      '/api/v1/trackers/steps',
      body: {
        'diary_date': date,
        'delta_steps': ?deltaSteps,
        'steps': ?steps,
      },
    );
  }

  Future<void> startFasting({required String planName, required int fastingHours}) async {
    await _request(
      'POST',
      '/api/v1/trackers/fasting/start',
      body: {'plan_name': planName, 'fasting_hours': fastingHours},
    );
  }

  Future<void> endFasting() async {
    await _request('POST', '/api/v1/trackers/fasting/end', body: {});
  }

  Future<List<ProgressPhoto>> getProgressPhotos() async {
    final data = await _request('GET', '/api/v1/trackers/progress-photos');
    return ((data['photos'] as List<dynamic>?) ?? [])
        .map((e) => ProgressPhoto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<ProgressPhoto> uploadProgressPhoto({
    required String imageBase64,
    required String diaryDate,
    double? weightKg,
    String note = '',
  }) async {
    final data = await _request(
      'POST',
      '/api/v1/trackers/progress-photos',
      body: {
        'image_base64': imageBase64,
        'diary_date': diaryDate,
        'weight_kg': ?weightKg,
        'note': note,
      },
    );
    return ProgressPhoto.fromJson(data['photo'] as Map<String, dynamic>);
  }

  Future<void> deleteProgressPhoto(int id) async {
    await _request('DELETE', '/api/v1/trackers/progress-photos/$id');
  }

  Future<StreakSummary> getStreaks() async {
    final data = await _request('GET', '/api/v1/trackers/streaks');
    return StreakSummary.fromJson(data);
  }
}
