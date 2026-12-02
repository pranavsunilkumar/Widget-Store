class ApiConfig {
  /// Accounts, profile and cloud sync. Build with
  /// --dart-define=USE_API_BACKEND=false for a purely local app that never
  /// shows the login screen.
  static const bool cloudEnabled = bool.fromEnvironment('USE_API_BACKEND', defaultValue: true);

  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    // Reaches the PC's backend over USB via `adb reverse tcp:8000 tcp:8000`
    // (works for a phone and the emulator). For Wi-Fi use, build with
    // --dart-define=API_BASE_URL=http://<pc-lan-ip>:8000
    defaultValue: 'http://localhost:8000',
  );
  
  static const int connectTimeout = 5000;
  static const int receiveTimeout = 10000;
  
  static const String listings = '/listings/';
  static const String users = '/users/';
  static const String favorites = '/favorites/';
  static const String health = '/health';
  
  static const Map<String, String> defaultHeaders = {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };
  
  static String buildUrl(String endpoint) {
    return '$baseUrl$endpoint';
  }
}