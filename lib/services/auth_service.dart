import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'api_config.dart';

class AuthService {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  static String? _token;
  static Map<String, dynamic>? _currentUser;

  static String? get token => _token;
  static Map<String, dynamic>? get currentUser => _currentUser;
  static bool get isLoggedIn => _token != null && _token!.isNotEmpty;
  static bool get isAdmin => _currentUser != null && _currentUser!['role'] == 'admin';

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('admin_access_token');
    final userJson = prefs.getString('admin_user_data');
    if (userJson != null) {
      try {
        _currentUser = jsonDecode(userJson) as Map<String, dynamic>;
      } catch (_) {}
    }
  }

  static Future<void> _saveSession(String token, Map<String, dynamic> user) async {
    _token = token;
    _currentUser = user;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('admin_access_token', token);
    await prefs.setString('admin_user_data', jsonEncode(user));
  }

  static Future<void> _clearSession() async {
    _token = null;
    _currentUser = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('admin_access_token');
    await prefs.remove('admin_user_data');
  }

  Future<String?> registerAdminUser({
    required String email,
    required String password,
    required String name,
    required String cccd,
    String? bootstrapSecret,
  }) async {
    try {
      final url = Uri.parse('${ApiConfig.adminBaseUrl}/auth/register');
      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': email,
          'password': password,
          'name': name,
          'cccd': cccd,
          'bootstrap_secret': bootstrapSecret ?? '',
        }),
      ).timeout(const Duration(seconds: 10));

      final body = jsonDecode(response.body) as Map<String, dynamic>;

      if ((response.statusCode == 200 || response.statusCode == 201) && body['code'] == 'SUCCESS') {
        final data = body['data'] as Map<String, dynamic>;
        final token = data['access_token'] as String;
        final user = data['user'] as Map<String, dynamic>;
        await _saveSession(token, user);
        return "success";
      } else {
        return body['message'] ?? "Đăng ký thất bại.";
      }
    } catch (e) {
      return "Không thể kết nối đến máy chủ backend ($e)";
    }
  }

  Future<String?> loginAdminUser({
    required String email,
    required String password,
  }) async {
    try {
      final url = Uri.parse('${ApiConfig.adminBaseUrl}/auth/login');
      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': email,
          'password': password,
        }),
      ).timeout(const Duration(seconds: 10));

      final body = jsonDecode(response.body) as Map<String, dynamic>;

      if (response.statusCode == 200 && body['code'] == 'SUCCESS') {
        final data = body['data'] as Map<String, dynamic>;
        final token = data['access_token'] as String;
        final user = data['user'] as Map<String, dynamic>;

        await _saveSession(token, user);
        return "success";
      } else {
        return body['message'] ?? "Tài khoản hoặc mật khẩu không chính xác.";
      }
    } catch (e) {
      return "Không thể kết nối đến máy chủ backend ($e)";
    }
  }

  Future<Map<String, dynamic>?> fetchProfile() async {
    if (_token == null) return null;
    try {
      final url = Uri.parse('${ApiConfig.adminBaseUrl}/auth/me');
      final response = await http.get(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $_token',
        },
      );

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        if (body['code'] == 'SUCCESS' && body['data'] != null) {
          _currentUser = body['data'] as Map<String, dynamic>;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('admin_user_data', jsonEncode(_currentUser));
          return _currentUser;
        }
      }
    } catch (_) {}
    return _currentUser;
  }

  Future<void> signOut() async {
    await _clearSession();
  }
}
