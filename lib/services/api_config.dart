class ApiConfig {
  /// Root URL kết nối máy chủ backend Render
  static const String serverUrl = 'https://user-be-h5a6.onrender.com';

  /// Endpoint cho User App (/api/v1)
  static const String userBaseUrl = '$serverUrl/api/v1';

  /// Endpoint cho Admin / Bác sĩ App (/api/admin/v1)
  static const String adminBaseUrl = '$serverUrl/api/admin/v1';

  /// Base URL mặc định
  static const String baseUrl = userBaseUrl;
}
