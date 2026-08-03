import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'api_config.dart';

class HealthInfoService {
  static Future<bool> saveHealthInformation({
    required String name,
    required String phone,
    String? email,
    String? gender,
    String? height,
    String? weight,
  }) async {
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/health-information');
      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'name': name,
          'phone': phone,
          'email': email,
          'gender': gender,
          'height': height,
          'weight': weight,
        }),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        debugPrint('Lưu thông tin sức khỏe lên backend thành công');
        return true;
      } else {
        debugPrint('Lưu thông tin sức khỏe thất bại: ${response.statusCode} - ${response.body}');
        return false;
      }
    } catch (e) {
      debugPrint('Lỗi kết nối API health-information: $e');
      return false;
    }
  }
}
