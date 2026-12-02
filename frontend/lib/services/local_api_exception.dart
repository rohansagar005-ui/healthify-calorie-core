class LocalApiException implements Exception {
  final int statusCode;
  final String message;

  const LocalApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}
