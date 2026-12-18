class LocalApiEngine {
  Future<void> init() async {}

  Future<Map<String, dynamic>> handle(
    String method,
    String pathWithQuery, {
    Map<String, dynamic>? body,
    String? token,
  }) async {
    throw UnsupportedError('On-device SQLite engine is only supported on native mobile/desktop builds.');
  }

  Future<Map<String, dynamic>> handleOfflineMutation(
    String method,
    String pathWithQuery, {
    Map<String, dynamic>? body,
    String? token,
  }) async {
    throw UnsupportedError('On-device SQLite engine is only supported on native mobile/desktop builds.');
  }

  Future<void> saveUserFromServer(Map<String, dynamic> userJson) async {}

  Future<Map<String, dynamic>?> getCachedUser() async => null;

  Future<void> clearCachedSession() async {}

  Future<void> deleteCachedUserData(int userId) async {}

  Future<void> saveDailyLogFromServer(int userId, String date, Map<String, dynamic> data) async {}

  Future<void> saveHistoryFromServer(int userId, List<dynamic> historyRows) async {}

  Future<void> saveWorkoutLogsFromServer(int userId, String date, List<dynamic> logs) async {}

  Future<void> saveTrackersDailyFromServer(int userId, String date, Map<String, dynamic> data) async {}

  Future<void> saveSavedMealsFromServer(int userId, List<dynamic> meals) async {}

  Future<void> saveProgressPhotosFromServer(int userId, List<dynamic> photos) async {}

  Future<void> saveCustomFoodFromServer(int userId, Map<String, dynamic> foodJson) async {}

  Future<void> saveEndpointCache(int userId, String key, Map<String, dynamic> payload) async {}

  Future<List<Map<String, dynamic>>> getPendingOps(int userId) async => const [];

  Future<void> removePendingOp(int opId) async {}

  Future<void> remapPendingCustomFoodId(int userId, int oldNegId, int newServerId) async {}
}
