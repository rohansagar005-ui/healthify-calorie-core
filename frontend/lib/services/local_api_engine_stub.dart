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
}
