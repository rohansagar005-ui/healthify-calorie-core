import 'dart:async';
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
  bool _isOffline = false;
  int? _cachedUserId;
  bool _syncingInProgress = false;
  DateTime? _lastBackgroundSync;

  ApiClient({http.Client? client})
      : _http = client ?? http.Client(),
        _explicitHttpClient = client != null {
    if (_explicitHttpClient || kIsWeb) {
      useLocalEngine = false;
    }
  }

  bool get isAuthenticated => _accessToken != null && _accessToken!.isNotEmpty;
  bool get isOffline => _isOffline;
  bool get hasLocalDatabase => !kIsWeb && !_explicitHttpClient;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _accessToken = prefs.getString('access_token');
    _refreshToken = prefs.getString('refresh_token');
    _cachedUserId = prefs.getInt('cached_user_id');
    useLocalEngine = false;
    if (hasLocalDatabase) {
      try {
        await _localEngine.init();
      } catch (_) {}
    }
  }

  Future<UserProfile?> getCachedUser() async {
    if (hasLocalDatabase) {
      try {
        final localUser = await _localEngine.getCachedUser();
        if (localUser != null) {
          _cachedUserId = (localUser['id'] as num?)?.toInt();
          return UserProfile.fromJson(localUser);
        }
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('cached_user_json');
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _cachedUserId = (decoded['id'] as num?)?.toInt();
        return UserProfile.fromJson(decoded);
      } catch (_) {}
    }
    return null;
  }

  Future<void> _cacheUser(Map<String, dynamic> userJson) async {
    final uid = (userJson['id'] as num?)?.toInt();
    if (uid != null && uid > 0) {
      _cachedUserId = uid;
    }
    final prefs = await SharedPreferences.getInstance();
    if (_cachedUserId != null) {
      await prefs.setInt('cached_user_id', _cachedUserId!);
    }
    await prefs.setString('cached_user_json', jsonEncode(userJson));
    if (hasLocalDatabase) {
      try {
        await _localEngine.saveUserFromServer(userJson);
      } catch (_) {}
    }
  }

  Future<void> clearLocalSession() async {
    _cachedUserId = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('cached_user_id');
    await prefs.remove('cached_user_json');
    if (hasLocalDatabase) {
      try {
        await _localEngine.clearCachedSession();
      } catch (_) {}
    }
  }

  Future<void> warmUpServer() async {
    if (_explicitHttpClient) return;
    try {
      final res = await _http.get(Uri.parse('$baseUrl/health')).timeout(const Duration(seconds: 20));
      if (res.statusCode >= 200 && res.statusCode < 500) {
        _isOffline = false;
      }
    } catch (_) {}
  }

  Future<bool> checkServerAndSync() async {
    if (_explicitHttpClient) return true;
    try {
      final res = await _http.get(Uri.parse('$baseUrl/health')).timeout(const Duration(seconds: 8));
      if (res.statusCode >= 200 && res.statusCode < 500) {
        _isOffline = false;
        await flushPendingSyncOps();
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<void> setConnectionMode({required bool offline, String? serverUrl}) async {
    final prefs = await SharedPreferences.getInstance();
    _isOffline = hasLocalDatabase && offline;
    if (serverUrl != null && serverUrl.trim().isNotEmpty) {
      baseUrl = serverUrl.trim().replaceAll(RegExp(r'/$'), '');
      await prefs.setString('api_base_url', baseUrl);
    }
    if (hasLocalDatabase) {
      try {
        await _localEngine.init();
      } catch (_) {}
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

  bool _shouldQueueOfflineMutation(String method, String path) {
    if (method == 'GET') return false;
    final cleanPath = Uri.parse('http://local$path').path;
    if (cleanPath == '/api/v1/foods/snap-analyze' ||
        cleanPath == '/api/v1/foods/request' ||
        cleanPath == '/api/v1/foods/barcode/ocr-label' ||
        cleanPath == '/api/v1/foods/test-gemini-key') {
      return false;
    }
    return true;
  }

  Future<Map<String, dynamic>> _runLocalFallback(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool auth = true,
  }) async {
    try {
      if (_shouldQueueOfflineMutation(method, path)) {
        return await _localEngine.handleOfflineMutation(
          method,
          path,
          body: body,
          token: auth ? _accessToken : null,
        );
      }
      return await _localEngine.handle(
        method,
        path,
        body: body,
        token: auth ? _accessToken : null,
      );
    } on LocalApiException catch (e) {
      throw ApiException(e.statusCode, e.message);
    }
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool auth = true,
    bool retryRefresh = true,
    bool allowOfflineFallback = true,
    bool forceRemote = false,
  }) async {
    if (hasLocalDatabase && allowOfflineFallback && !forceRemote && _isOffline) {
      return _runLocalFallback(method, path, body: body, auth: auth);
    }

    final uri = Uri.parse('$baseUrl$path');
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (auth && _accessToken != null) {
      headers['Authorization'] = 'Bearer $_accessToken';
    }

    late http.Response res;
    final encoded = body != null ? jsonEncode(body) : null;
    const reqTimeout = Duration(seconds: 65);
    try {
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
    } catch (e) {
      if (hasLocalDatabase && allowOfflineFallback && !forceRemote) {
        _isOffline = true;
        return _runLocalFallback(method, path, body: body, auth: auth);
      }
      rethrow;
    }

    if (res.statusCode == 401 && auth && retryRefresh && _refreshToken != null) {
      final refreshed = await _tryRefresh();
      if (refreshed) {
        return _request(
          method,
          path,
          body: body,
          auth: true,
          retryRefresh: false,
          allowOfflineFallback: allowOfflineFallback,
          forceRemote: forceRemote,
        );
      }
    }

    if (res.statusCode >= 500 && hasLocalDatabase && allowOfflineFallback && !forceRemote) {
      _isOffline = true;
      return _runLocalFallback(method, path, body: body, auth: auth);
    }

    final decoded = res.body.isNotEmpty
        ? jsonDecode(res.body) as Map<String, dynamic>
        : <String, dynamic>{};

    if (res.statusCode >= 400) {
      throw ApiException(res.statusCode, (decoded['error'] as String?) ?? 'Request failed (${res.statusCode})');
    }
    _isOffline = false;
    return decoded;
  }

  Future<bool> _tryRefresh() async {
    if (_refreshToken == null) return false;
    try {
      final res = await _http
          .post(
            Uri.parse('$baseUrl/api/v1/auth/refresh'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refresh_token': _refreshToken}),
          )
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        await _saveTokens(data['access_token'] as String, data['refresh_token'] as String);
        return true;
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        await clearTokens();
        await clearLocalSession();
      }
    } catch (_) {}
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
      allowOfflineFallback: false,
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
    final userMap = data['user'] as Map<String, dynamic>;
    await _cacheUser(userMap);
    return UserProfile.fromJson(userMap);
  }

  Future<UserProfile> login({required String identifier, required String password}) async {
    final data = await _request(
      'POST',
      '/api/v1/auth/login',
      auth: false,
      allowOfflineFallback: false,
      body: {'identifier': identifier, 'password': password},
    );
    await _saveTokens(data['access_token'] as String, data['refresh_token'] as String);
    final userMap = data['user'] as Map<String, dynamic>;
    await _cacheUser(userMap);
    return UserProfile.fromJson(userMap);
  }

  Future<String?> sendOtp(String identifier) async {
    final data = await _request(
      'POST',
      '/api/v1/auth/otp/send',
      auth: false,
      allowOfflineFallback: false,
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
      allowOfflineFallback: false,
      body: {'identifier': identifier, 'code': code, 'name': ?name},
    );
    await _saveTokens(data['access_token'] as String, data['refresh_token'] as String);
    final userMap = data['user'] as Map<String, dynamic>;
    await _cacheUser(userMap);
    return UserProfile.fromJson(userMap);
  }

  Future<void> logout() async {
    try {
      await _request(
        'POST',
        '/api/v1/auth/logout',
        auth: false,
        allowOfflineFallback: false,
        body: {'refresh_token': _refreshToken},
      ).timeout(const Duration(seconds: 5));
    } catch (_) {}
    _isOffline = false;
    await clearTokens();
    await clearLocalSession();
  }

  Future<void> deleteAccount() async {
    final uid = _cachedUserId;
    await _request('DELETE', '/api/v1/auth/account', allowOfflineFallback: false);
    if (hasLocalDatabase && uid != null) {
      try {
        await _localEngine.deleteCachedUserData(uid);
      } catch (_) {}
    }
    _isOffline = false;
    await clearTokens();
    await clearLocalSession();
  }

  Future<UserProfile> getMe({bool forceRemote = false}) async {
    final data = await _request('GET', '/api/v1/auth/me', forceRemote: forceRemote);
    final userMap = data['user'] as Map<String, dynamic>;
    if (!_isOffline) {
      await _cacheUser(userMap);
    }
    return UserProfile.fromJson(userMap);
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
    final userMap = data['user'] as Map<String, dynamic>;
    await _cacheUser(userMap);
    return UserProfile.fromJson(userMap);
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
    final rawItems = (data['items'] as List<dynamic>?) ?? [];
    if (hasLocalDatabase && !_isOffline && _cachedUserId != null) {
      for (final raw in rawItems) {
        if (raw is Map<String, dynamic> && raw['is_custom_food'] == true) {
          unawaited(_localEngine.saveCustomFoodFromServer(_cachedUserId!, raw));
        }
      }
    }
    return rawItems.map((e) => FoodItem.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<DietPlanMeal>> getDietPlan() async {
    final data = await _request('GET', '/api/v1/foods/diet-plan');
    if (hasLocalDatabase && !_isOffline && _cachedUserId != null) {
      unawaited(_localEngine.saveEndpointCache(_cachedUserId!, 'diet_plan', data));
    }
    return ((data['meals'] as List<dynamic>?) ?? [])
        .map((e) => DietPlanMeal.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<BarcodeLookupOutcome> lookupBarcodeDetailed(String code) async {
    final clean = code.replaceAll(RegExp(r'[^0-9A-Za-z]'), '').trim();
    final data = await _request('GET', '/api/v1/foods/barcode/$clean');
    if (hasLocalDatabase && !_isOffline && _cachedUserId != null && data['food'] is Map<String, dynamic>) {
      final fMap = data['food'] as Map<String, dynamic>;
      unawaited(_localEngine.saveCustomFoodFromServer(_cachedUserId!, fMap));
      unawaited(_localEngine.saveEndpointCache(_cachedUserId!, 'barcode:$clean', {'food': fMap}));
    }
    final food = data['food'] != null ? FoodItem.fromJson(data['food'] as Map<String, dynamic>) : null;
    final needsEnrichment = data['needs_nutrition_enrichment'] == true;
    final ctx = data['barcode_context'] is Map<String, dynamic>
        ? data['barcode_context'] as Map<String, dynamic>
        : null;
    return BarcodeLookupOutcome(
      food: food,
      needsNutritionEnrichment: needsEnrichment,
      barcodeContext: ctx,
    );
  }

  Future<FoodItem> lookupBarcode(String code) async {
    final outcome = await lookupBarcodeDetailed(code);
    if (!outcome.needsNutritionEnrichment && outcome.food != null) {
      return outcome.food!;
    }
    final enriched = await autoEnrichBarcodeWithGemini(
      barcode: code,
      context: outcome.barcodeContext,
    );
    if (enriched != null) return enriched;
    if (outcome.food != null) return outcome.food!;
    throw ApiException(404, 'Product $code found without nutrition info');
  }

  Future<FoodItem> registerBarcodeFood({
    required String barcode,
    required String foodName,
    required double caloriesPer100g,
    double proteinPer100g = 0,
    double carbsPer100g = 0,
    double fatsPer100g = 0,
    double fibrePer100g = 0,
    double? sugar,
    double? saturatedFats,
    double? sodium,
    String measureName = 'serve',
    double measureWeight = 100,
    String? imageUrl,
    String source = 'ai_auto_registered',
  }) async {
    final clean = barcode.replaceAll(RegExp(r'[^0-9A-Za-z]'), '').trim();
    final data = await _request(
      'POST',
      '/api/v1/foods/barcode/register',
      body: {
        'barcode': clean,
        'food_name': foodName.trim(),
        'calories_per_100g': caloriesPer100g,
        'protein_per_100g': proteinPer100g,
        'carbs_per_100g': carbsPer100g,
        'fats_per_100g': fatsPer100g,
        'fibre_per_100g': fibrePer100g,
        'sugar': ?sugar,
        'saturated_fats': ?saturatedFats,
        'sodium': ?sodium,
        'measure_name': measureName.trim().isEmpty ? 'serve' : measureName.trim(),
        'measure_weight': measureWeight > 0 ? measureWeight : 100,
        'image_url': ?imageUrl,
        'source': source,
      },
    );
    if (hasLocalDatabase && !_isOffline && _cachedUserId != null && data['food'] is Map<String, dynamic>) {
      final fMap = data['food'] as Map<String, dynamic>;
      unawaited(_localEngine.saveCustomFoodFromServer(_cachedUserId!, fMap));
      unawaited(_localEngine.saveEndpointCache(_cachedUserId!, 'barcode:$clean', {'food': fMap}));
    }
    return FoodItem.fromJson(data['food'] as Map<String, dynamic>);
  }

  /// Runs lightweight server-side Tesseract OCR (no AI/LLM) on a nutrition label photo
  /// and returns parsed macros & serving info to auto-fill the add-product form.
  Future<Map<String, dynamic>> ocrNutritionLabel(Uint8List imageBytes) async {
    final data = await _request(
      'POST',
      '/api/v1/foods/barcode/ocr-label',
      body: {'image_base64': base64Encode(imageBytes)},
    );
    return (data['nutrition'] as Map<String, dynamic>?) ?? <String, dynamic>{};
  }

  String? resolveUrl(String? rawUrl) {
    final trimmed = rawUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    return trimmed.startsWith('/') ? '$baseUrl$trimmed' : '$baseUrl/$trimmed';
  }

  Future<Map<String, dynamic>> submitFoodRequest({
    required String foodName,
    String brand = '',
    String barcode = '',
    String packSize = '',
    String notes = '',
  }) async {
    return _request(
      'POST',
      '/api/v1/foods/request',
      body: {
        'food_name': foodName.trim(),
        'brand': brand.trim(),
        'barcode': barcode.trim(),
        'pack_size': packSize.trim(),
        'notes': notes.trim(),
      },
    );
  }

  /// Automatically reads nutrition facts (from a label photo, Open Food Facts nutrition image URL,
  /// or product title/ingredients) via Gemini 4 Hydrogen and saves it permanently to our shared DB.
  Future<FoodItem?> autoEnrichBarcodeWithGemini({
    required String barcode,
    Map<String, dynamic>? context,
    Uint8List? labelImageBytes,
  }) async {
    if (_explicitHttpClient) return null;
    final apiKey = await getGeminiKey();
    if (apiKey == null || apiKey.trim().isEmpty) return null;

    String? imageBase64;
    if (labelImageBytes != null && labelImageBytes.isNotEmpty) {
      imageBase64 = base64Encode(labelImageBytes);
    } else {
      final nutUrl = context?['image_nutrition_url']?.toString();
      if (nutUrl != null && nutUrl.startsWith('http')) {
        try {
          final imgResp = await _http.get(Uri.parse(nutUrl)).timeout(const Duration(seconds: 7));
          if (imgResp.statusCode == 200 && imgResp.bodyBytes.isNotEmpty) {
            imageBase64 = base64Encode(imgResp.bodyBytes);
          }
        } catch (_) {}
      }
    }

    final productName = (context?['product_name'] ?? '').toString().trim();
    final brands = (context?['brands'] ?? '').toString().trim();
    final serving = (context?['serving_size'] ?? '').toString().trim();
    final ingredients = (context?['ingredients_text'] ?? '').toString().trim();
    final categories = (context?['categories'] ?? '').toString().trim();
    final imageUrl = context?['image_url']?.toString();

    if (imageBase64 == null && productName.isEmpty) return null;

    final preferred = await getGeminiModel();
    final discovered = await _discoverGeminiModelsDirect(apiKey.trim());
    final candidates = <String>[
      if (preferred != null && preferred.trim().isNotEmpty) preferred.trim(),
      'gemini-4-hydrogen',
      ...discovered,
      'gemini-3.8-flash',
      'gemini-3.5-flash',
      'gemini-3-flash-preview',
      'gemini-flash-latest',
      'gemini-2.5-flash',
    ];

    final prompt = '''Extract or accurately estimate the PER-100G nutrition facts and product name for packaged barcode "$barcode".
${productName.isNotEmpty ? 'Known product name: $productName' : ''}
${brands.isNotEmpty ? 'Brand: $brands' : ''}
${serving.isNotEmpty ? 'Serving info: $serving' : ''}
${ingredients.isNotEmpty ? 'Ingredients: $ingredients' : ''}
${categories.isNotEmpty ? 'Categories: $categories' : ''}
${imageBase64 != null ? 'Read exact numbers from the attached package / nutrition facts label image and normalize values strictly to per 100g (or 100ml).' : 'Use official Indian/global nutrition facts for this packaged product normalized per 100g.'}
Reply strictly in valid JSON with this exact shape:
{"food_name":"Brand + Product Name","calories_per_100g":400,"protein_per_100g":12.5,"carbs_per_100g":60.0,"fats_per_100g":10.0,"fibre_per_100g":6.0,"sugar":8.0,"saturated_fats":2.0,"sodium_mg":150,"measure_name":"serve (40g)","measure_weight":40}''';

    final tried = <String>{};
    for (final model in candidates) {
      if (model.isEmpty || !tried.add(model)) continue;
      try {
        final parts = <Map<String, dynamic>>[
          {'text': prompt},
          if (imageBase64 != null)
            {
              'inlineData': {'mimeType': 'image/jpeg', 'data': imageBase64},
            },
        ];
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/${Uri.encodeComponent(model)}:generateContent?key=${Uri.encodeQueryComponent(apiKey.trim())}',
        );
        final resp = await _http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'contents': [
                  {'parts': parts},
                ],
                'generationConfig': {'responseMimeType': 'application/json'},
              }),
            )
            .timeout(const Duration(seconds: 15));
        if (resp.statusCode != 200) continue;
        final body = jsonDecode(resp.body) as Map<String, dynamic>;
        final rawText = ((body['candidates'] as List?)?.firstOrNull?['content']?['parts'] as List?)
            ?.firstOrNull?['text']
            ?.toString();
        if (rawText == null || rawText.trim().isEmpty) continue;
        final cleaned = rawText
            .trim()
            .replaceFirst(RegExp(r'^```json\s*', caseSensitive: false), '')
            .replaceFirst(RegExp(r'^```\s*'), '')
            .replaceFirst(RegExp(r'```$'), '')
            .trim();
        final start = cleaned.indexOf('{');
        final end = cleaned.lastIndexOf('}');
        final slice = (start >= 0 && end > start) ? cleaned.substring(start, end + 1) : cleaned;
        final parsed = jsonDecode(slice) as Map<String, dynamic>;
        final cal = (parsed['calories_per_100g'] as num?)?.toDouble() ?? 0;
        final pro = (parsed['protein_per_100g'] as num?)?.toDouble() ?? 0;
        final carb = (parsed['carbs_per_100g'] as num?)?.toDouble() ?? 0;
        final fat = (parsed['fats_per_100g'] as num?)?.toDouble() ?? 0;
        if (cal <= 0 && pro <= 0 && carb <= 0 && fat <= 0) continue;

        final resolvedName = (parsed['food_name']?.toString().trim().isNotEmpty ?? false)
            ? parsed['food_name'].toString().trim()
            : (productName.isNotEmpty ? productName : 'Packaged Item ($barcode)');

        return await registerBarcodeFood(
          barcode: barcode,
          foodName: resolvedName,
          caloriesPer100g: cal,
          proteinPer100g: pro,
          carbsPer100g: carb,
          fatsPer100g: fat,
          fibrePer100g: (parsed['fibre_per_100g'] as num?)?.toDouble() ?? 0,
          sugar: (parsed['sugar'] as num?)?.toDouble(),
          saturatedFats: (parsed['saturated_fats'] as num?)?.toDouble(),
          sodium: (parsed['sodium_mg'] as num?)?.toDouble(),
          measureName: parsed['measure_name']?.toString() ?? 'serve',
          measureWeight: (parsed['measure_weight'] as num?)?.toDouble() ?? 100,
          imageUrl: imageUrl,
          source: 'gemini_auto_saved',
        );
      } catch (_) {}
    }
    return null;
  }

  /// Uses the user's saved Gemini Vision key (if configured) as fallback
  /// to read EAN/UPC digits from a curved or blurry packaged barcode photo.
  Future<String?> readBarcodeDigitsWithGemini(String imageBase64, {String mimeType = 'image/jpeg'}) async {
    if (_explicitHttpClient) return null;
    final apiKey = await getGeminiKey();
    if (apiKey == null || apiKey.trim().isEmpty) return null;
    final preferred = await getGeminiModel();
    final discovered = await _discoverGeminiModelsDirect(apiKey.trim());
    final candidates = <String>[
      if (preferred != null && preferred.trim().isNotEmpty) preferred.trim(),
      'gemini-4-hydrogen',
      ...discovered,
      'gemini-3.8-flash',
      'gemini-3.5-flash',
      'gemini-3-flash-preview',
      'gemini-flash-latest',
      'gemini-2.5-flash',
    ];
    final cleanB64 = imageBase64.replaceFirst(RegExp(r'^data:[^;]+;base64,', caseSensitive: false), '').trim();
    const prompt = 'Read ONLY the numeric EAN-13 / UPC-A / EAN-8 barcode digits shown in this photo. '
        'Reply strictly in JSON: {"barcode":"8901058851755"} or {"barcode":""} if unreadable.';
    final tried = <String>{};
    for (final model in candidates) {
      if (model.isEmpty || !tried.add(model)) continue;
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/${Uri.encodeComponent(model)}:generateContent?key=${Uri.encodeQueryComponent(apiKey.trim())}',
        );
        final resp = await _http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'contents': [
                  {
                    'parts': [
                      {'text': prompt},
                      {
                        'inlineData': {'mimeType': mimeType, 'data': cleanB64},
                      },
                    ],
                  }
                ],
                'generationConfig': {'responseMimeType': 'application/json'},
              }),
            )
            .timeout(const Duration(seconds: 12));
        if (resp.statusCode != 200) continue;
        final body = jsonDecode(resp.body) as Map<String, dynamic>;
        final rawText = ((body['candidates'] as List?)?.firstOrNull?['content']?['parts'] as List?)
            ?.firstOrNull?['text']
            ?.toString();
        if (rawText == null) continue;
        final match = RegExp(r'\d{8,14}').firstMatch(rawText);
        if (match != null) return match.group(0);
      } catch (_) {}
    }
    return null;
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

  Future<List<String>> _discoverGeminiModelsDirect(String apiKey) async {
    try {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models?key=${Uri.encodeQueryComponent(apiKey)}&pageSize=100',
      );
      final resp = await _http.get(uri).timeout(const Duration(seconds: 7));
      if (resp.statusCode != 200) return const [];
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      final models = (decoded['models'] as List<dynamic>?) ?? const [];
      final skipRe = RegExp(
        r'embedding|imagen|veo|tts|aqa|robotics|computer-use|deep-research|native-audio|dialog|live|2\.5-pro|2\.0|1\.5|1\.0|gemma',
      );
      final usable = <String>[];
      for (final m in models) {
        if (m is! Map) continue;
        final rawName = (m['name'] ?? '').toString();
        final lower = rawName.toLowerCase();
        final methods = ((m['supportedGenerationMethods'] as List<dynamic>?) ?? const [])
            .map((e) => e.toString())
            .toList();
        if (!methods.contains('generateContent')) continue;
        if (!lower.contains('gemini') || skipRe.hasMatch(lower)) continue;
        usable.add(rawName.replaceFirst(RegExp(r'^models/'), ''));
      }
      int score(String n) {
        var s = 0;
        if (n.contains('4-hydrogen')) s += 200;
        if (n.contains('gemini-4')) s += 150;
        if (n.contains('3.8-flash')) s += 120;
        if (n.contains('3.5-flash')) s += 110;
        if (n.contains('gemini-3')) s += 95;
        if (n.contains('flash-latest')) s += 80;
        if (n.contains('2.5-flash-lite')) s += 55;
        if (n.contains('2.5-flash')) s += 45;
        if (n.contains('flash')) s += 25;
        if (n.contains('lite')) s -= 5;
        if (n.contains('preview')) s -= 3;
        return s;
      }

      usable.sort((a, b) => score(b).compareTo(score(a)));
      return usable.take(10).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<(String?, String?)> _verifyGeminiDirect(String apiKey) async {
    final discovered = await _discoverGeminiModelsDirect(apiKey);
    final candidates = <String>[
      'gemini-4-hydrogen',
      'gemini-4-hydrogen-preview',
      ...discovered,
      'gemini-3.8-flash',
      'gemini-3.5-flash',
      'gemini-3-flash-preview',
      'gemini-flash-latest',
      'gemini-2.5-flash',
    ];
    final tried = <String>{};
    final errors = <String>[];
    for (final model in candidates) {
      if (model.isEmpty || !tried.add(model)) continue;
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/${Uri.encodeComponent(model)}:generateContent?key=${Uri.encodeQueryComponent(apiKey)}',
        );
        final resp = await _http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'contents': [
                  {
                    'parts': [
                      {'text': 'Reply with OK'}
                    ],
                  }
                ],
              }),
            )
            .timeout(const Duration(seconds: 9));
        if (resp.statusCode == 200) {
          return (model, null);
        }
        errors.add('$model (${resp.statusCode}): ${resp.body.substring(0, resp.body.length.clamp(0, 120))}');
      } catch (e) {
        errors.add('$model: $e');
      }
    }
    return (null, errors.take(2).join(' | '));
  }

  Future<Map<String, dynamic>?> _callGeminiDirectForFood({
    required String apiKey,
    required String imageBase64,
    required String mimeType,
    String? hint,
    String? preferredModel,
  }) async {
    final discovered = await _discoverGeminiModelsDirect(apiKey);
    final candidates = <String>[
      if (preferredModel != null && preferredModel.trim().isNotEmpty) preferredModel.trim(),
      'gemini-4-hydrogen',
      'gemini-4-hydrogen-preview',
      ...discovered,
      'gemini-3.8-flash',
      'gemini-3.5-flash',
      'gemini-3-flash-preview',
      'gemini-flash-latest',
      'gemini-2.5-flash',
    ];
    final cleanB64 = imageBase64.replaceFirst(RegExp(r'^data:[^;]+;base64,', caseSensitive: false), '').trim();
    final prompt = 'Identify every food item or packaged product visible in this photo'
        '${hint != null && hint.trim().isNotEmpty ? ' (context: ${hint.trim()})' : ''}.\n'
        'If it is an Indian meal (e.g. Masala Dosa, Paneer Tikka, Dal Tadka, Roti, Poha, Idli, Biryani) '
        'or a packaged brand (e.g. True Elements, Yoga Bar, Pintola), name the exact dish or product.\n'
        'Reply strictly in valid JSON with this shape:\n'
        '{"detected_label":"short dish or product name","search_terms":["primary food","secondary food","alt search term"],"estimated_grams":150,"confidence":0.88,"notes":"short serving note"}';

    final tried = <String>{};
    for (final model in candidates) {
      if (model.isEmpty || !tried.add(model)) continue;
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/${Uri.encodeComponent(model)}:generateContent?key=${Uri.encodeQueryComponent(apiKey)}',
        );
        final resp = await _http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'contents': [
                  {
                    'parts': [
                      {'text': prompt},
                      {
                        'inlineData': {'mimeType': mimeType, 'data': cleanB64},
                      },
                    ],
                  }
                ],
                'generationConfig': {'responseMimeType': 'application/json'},
              }),
            )
            .timeout(const Duration(seconds: 15));
        if (resp.statusCode != 200) continue;
        final body = jsonDecode(resp.body) as Map<String, dynamic>;
        final rawText = ((body['candidates'] as List?)?.firstOrNull?['content']?['parts'] as List?)
            ?.firstOrNull?['text']
            ?.toString();
        if (rawText == null || rawText.trim().isEmpty) continue;
        final cleaned = rawText
            .trim()
            .replaceFirst(RegExp(r'^```json\s*', caseSensitive: false), '')
            .replaceFirst(RegExp(r'^```\s*'), '')
            .replaceFirst(RegExp(r'```$'), '')
            .trim();
        final start = cleaned.indexOf('{');
        final end = cleaned.lastIndexOf('}');
        final slice = (start >= 0 && end > start) ? cleaned.substring(start, end + 1) : cleaned;
        final parsed = jsonDecode(slice) as Map<String, dynamic>;
        if (parsed['search_terms'] is List && (parsed['search_terms'] as List).isNotEmpty) {
          return {
            ...parsed,
            'model_used': model,
          };
        }
      } catch (_) {}
    }
    return null;
  }

  Future<String?> testAndSaveGeminiKey(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await setGeminiKey('');
      return null;
    }
    // Call Gemini directly from user's device first (avoids Render Singapore geo-blocking)
    if (!_explicitHttpClient) {
      final (directModel, directErr) = await _verifyGeminiDirect(trimmed);
      if (directModel != null) {
        await setGeminiKey(trimmed, activeModel: directModel);
        return directModel;
      }
      // Also try backend in case device network blocked direct call
      try {
        final res = await _request(
          'POST',
          '/api/v1/foods/test-gemini-key',
          body: {'gemini_api_key': trimmed, 'gemini_model': 'gemini-4-hydrogen'},
        );
        final activeModel = (res['active_model'] as String?) ?? 'gemini-4-hydrogen';
        await setGeminiKey(trimmed, activeModel: activeModel);
        return activeModel;
      } catch (backendErr) {
        final msg = (directErr != null && directErr.isNotEmpty) ? directErr : backendErr.toString();
        throw ApiException(400, msg);
      }
    }
    final res = await _request(
      'POST',
      '/api/v1/foods/test-gemini-key',
      body: {'gemini_api_key': trimmed, 'gemini_model': 'gemini-4-hydrogen'},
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

    Map<String, dynamic>? clientAi;
    if (!_explicitHttpClient &&
        savedKey != null &&
        savedKey.isNotEmpty &&
        imageBase64 != null &&
        imageBase64.isNotEmpty) {
      clientAi = await _callGeminiDirectForFood(
        apiKey: savedKey,
        imageBase64: imageBase64,
        mimeType: mimeType ?? 'image/jpeg',
        hint: [hint, ...(detectedLabels ?? const <String>[])].where((e) => e != null && e.trim().isNotEmpty).join(', '),
        preferredModel: savedModel,
      );
    }

    final data = await _request(
      'POST',
      '/api/v1/foods/snap-analyze',
      body: {
        if (clientAi == null) 'image_base64': ?imageBase64,
        'mime_type': ?mimeType,
        'filename': ?filename,
        'hint': ?hint,
        if (detectedLabels != null && detectedLabels.isNotEmpty) 'detected_labels': detectedLabels,
        'ai_detection': ?clientAi,
        if (clientAi == null && savedKey != null && savedKey.isNotEmpty) 'gemini_api_key': savedKey,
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
    if (hasLocalDatabase && !_isOffline && _cachedUserId != null && data['food'] is Map<String, dynamic>) {
      await _localEngine.saveCustomFoodFromServer(_cachedUserId!, data['food'] as Map<String, dynamic>);
    }
    return FoodItem.fromJson(data['food'] as Map<String, dynamic>);
  }

  Future<DailySummary> getDailyLog(String date, {bool preferLocal = false}) async {
    if (preferLocal && hasLocalDatabase) {
      final data = await _localEngine.handle('GET', '/api/v1/foodlog/daily?date=$date', token: _accessToken);
      return DailySummary.fromJson(data);
    }
    final data = await _request('GET', '/api/v1/foodlog/daily?date=$date');
    if (hasLocalDatabase && !_isOffline && _cachedUserId != null) {
      await _localEngine.saveDailyLogFromServer(_cachedUserId!, date, data);
    }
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
    if (hasLocalDatabase && !_isOffline) {
      try {
        await _localEngine.handle('DELETE', '/api/v1/foodlog/$id', token: _accessToken);
      } catch (_) {}
    }
  }

  Future<List<HistoryDay>> getHistory({int days = 7, bool preferLocal = false}) async {
    if (preferLocal && hasLocalDatabase) {
      final data = await _localEngine.handle('GET', '/api/v1/foodlog/history?days=$days', token: _accessToken);
      return ((data['history'] as List<dynamic>?) ?? [])
          .map((e) => HistoryDay.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    final data = await _request('GET', '/api/v1/foodlog/history?days=$days');
    final raw = (data['history'] as List<dynamic>?) ?? [];
    if (hasLocalDatabase && !_isOffline && _cachedUserId != null) {
      await _localEngine.saveHistoryFromServer(_cachedUserId!, raw);
    }
    return raw.map((e) => HistoryDay.fromJson(e as Map<String, dynamic>)).toList();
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

  Future<List<WorkoutLogEntry>> getWorkoutLogs(String date, {bool preferLocal = false}) async {
    if (preferLocal && hasLocalDatabase) {
      final data = await _localEngine.handle('GET', '/api/v1/workouts/logs?date=$date', token: _accessToken);
      return ((data['logs'] as List<dynamic>?) ?? [])
          .map((e) => WorkoutLogEntry.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    final data = await _request('GET', '/api/v1/workouts/logs?date=$date');
    final raw = (data['logs'] as List<dynamic>?) ?? [];
    if (hasLocalDatabase && !_isOffline && _cachedUserId != null) {
      await _localEngine.saveWorkoutLogsFromServer(_cachedUserId!, date, raw);
    }
    return raw.map((e) => WorkoutLogEntry.fromJson(e as Map<String, dynamic>)).toList();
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
    if (hasLocalDatabase && !_isOffline) {
      try {
        await _localEngine.handle('DELETE', '/api/v1/workouts/logs/$id', token: _accessToken);
      } catch (_) {}
    }
  }

  Future<List<YogaGuideline>> getYogaGuidelines() async {
    final data = await _request('GET', '/api/v1/workouts/yoga-guidelines');
    if (hasLocalDatabase && !_isOffline && _cachedUserId != null) {
      unawaited(_localEngine.saveEndpointCache(_cachedUserId!, 'yoga_guidelines', data));
    }
    return ((data['items'] as List<dynamic>?) ?? [])
        .map((e) => YogaGuideline.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<WorkoutSplit>> getWorkoutSplits() async {
    final data = await _request('GET', '/api/v1/workouts/splits');
    if (hasLocalDatabase && !_isOffline && _cachedUserId != null) {
      unawaited(_localEngine.saveEndpointCache(_cachedUserId!, 'workout_splits', data));
    }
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
    final raw = (data['meals'] as List<dynamic>?) ?? [];
    if (hasLocalDatabase && !_isOffline && _cachedUserId != null) {
      await _localEngine.saveSavedMealsFromServer(_cachedUserId!, raw);
    }
    return raw.map((e) => SavedMeal.fromJson(e as Map<String, dynamic>)).toList();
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
    if (hasLocalDatabase && !_isOffline) {
      try {
        await _localEngine.handle('DELETE', '/api/v1/meals/$mealId', token: _accessToken);
      } catch (_) {}
    }
  }

  // --- Trackers (Water, Weight, Sleep, Steps, Fasting) ---
  Future<TrackerDailyState> getTrackersDaily(String date, {bool preferLocal = false}) async {
    if (preferLocal && hasLocalDatabase) {
      final data = await _localEngine.handle('GET', '/api/v1/trackers/daily?date=$date', token: _accessToken);
      return TrackerDailyState.fromJson(data);
    }
    final data = await _request('GET', '/api/v1/trackers/daily?date=$date');
    if (hasLocalDatabase && !_isOffline && _cachedUserId != null) {
      await _localEngine.saveTrackersDailyFromServer(_cachedUserId!, date, data);
    }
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
    final raw = (data['photos'] as List<dynamic>?) ?? [];
    if (hasLocalDatabase && !_isOffline && _cachedUserId != null) {
      await _localEngine.saveProgressPhotosFromServer(_cachedUserId!, raw);
    }
    return raw.map((e) => ProgressPhoto.fromJson(e as Map<String, dynamic>)).toList();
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
    if (hasLocalDatabase && !_isOffline) {
      try {
        await _localEngine.handle('DELETE', '/api/v1/trackers/progress-photos/$id', token: _accessToken);
      } catch (_) {}
    }
  }

  Future<StreakSummary> getStreaks({bool preferLocal = false}) async {
    if (preferLocal && hasLocalDatabase) {
      final data = await _localEngine.handle('GET', '/api/v1/trackers/streaks', token: _accessToken);
      return StreakSummary.fromJson(data);
    }
    final data = await _request('GET', '/api/v1/trackers/streaks');
    if (hasLocalDatabase && !_isOffline && _cachedUserId != null) {
      await _localEngine.saveEndpointCache(_cachedUserId!, 'streaks', data);
    }
    return StreakSummary.fromJson(data);
  }

  Future<void> flushPendingSyncOps() async {
    if (!hasLocalDatabase || _cachedUserId == null || !isAuthenticated) return;
    final uid = _cachedUserId!;
    final ops = await _localEngine.getPendingOps(uid);
    for (final op in ops) {
      final opId = (op['id'] as num).toInt();
      final method = (op['method'] ?? 'POST').toString();
      final path = (op['path'] ?? '').toString();
      final rawBody = (op['body_json'] ?? '{}').toString();
      final localId = (op['local_id'] as num?)?.toInt();
      final entityType = op['entity_type']?.toString();
      Map<String, dynamic>? body;
      try {
        final decoded = jsonDecode(rawBody);
        if (decoded is Map<String, dynamic> && decoded.isNotEmpty) {
          body = decoded;
        } else if (method != 'GET' && method != 'DELETE') {
          body = <String, dynamic>{};
        }
      } catch (_) {
        body = method == 'DELETE' ? null : <String, dynamic>{};
      }
      try {
        final res = await _request(
          method,
          path,
          body: body,
          allowOfflineFallback: false,
          forceRemote: true,
        );
        if (entityType == 'custom_food' && localId != null && localId < 0) {
          final serverId = ((res['food'] as Map?)?['food_id'] as num?)?.toInt();
          if (serverId != null && serverId > 0) {
            await _localEngine.remapPendingCustomFoodId(uid, localId, serverId);
          }
        }
        await _localEngine.removePendingOp(opId);
      } on ApiException catch (e) {
        if (e.statusCode == 400 || e.statusCode == 404 || e.statusCode == 409) {
          await _localEngine.removePendingOp(opId);
        } else {
          break;
        }
      } catch (_) {
        break;
      }
    }
  }

  Future<void> syncOnlineToOffline({bool force = false}) async {
    if (!hasLocalDatabase || !isAuthenticated || _isOffline || _syncingInProgress) return;
    final now = DateTime.now();
    if (!force && _lastBackgroundSync != null && now.difference(_lastBackgroundSync!) < const Duration(minutes: 2)) {
      return;
    }
    _syncingInProgress = true;
    try {
      await flushPendingSyncOps();
      final history = await getHistory(days: 14);
      await Future.wait([
        getSavedMeals().catchError((_) => <SavedMeal>[]),
        getProgressPhotos().catchError((_) => <ProgressPhoto>[]),
        getWorkoutSplits().catchError((_) => <WorkoutSplit>[]),
        getYogaGuidelines().catchError((_) => <YogaGuideline>[]),
        getDietPlan().catchError((_) => <DietPlanMeal>[]),
        getStreaks().catchError((_) => const StreakSummary()),
      ]);
      final today = DateTime.now().toIso8601String().substring(0, 10);
      final recentDates = history
          .map((h) => h.diaryDate)
          .where((d) => d.isNotEmpty && d != today)
          .take(7)
          .toList();
      for (final d in recentDates) {
        if (_isOffline) break;
        await Future.wait([
          getDailyLog(d).catchError((_) => throw StateError('skip')),
          getTrackersDaily(d).catchError((_) => throw StateError('skip')),
          getWorkoutLogs(d).catchError((_) => <WorkoutLogEntry>[]),
        ]).catchError((_) => <Object>[]);
      }
      _lastBackgroundSync = DateTime.now();
    } catch (_) {
    } finally {
      _syncingInProgress = false;
    }
  }
}
