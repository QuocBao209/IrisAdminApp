import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'api_config.dart';

class HealthInfoService {
  static Future<bool> saveHealthInformation({
    required String name,
    String? gender,
    String? height,
    String? weight,
  }) async {
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/health-information');
      
      final bodyData = {
        'name': name,
        'gender': gender ?? '',
        'height': height ?? '',
        'weight': weight ?? '',
      };

      debugPrint('[HealthInfoService] Sending POST $url with body: $bodyData');

      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(bodyData),
      );

      debugPrint('[HealthInfoService] Response status: ${response.statusCode}, body: ${response.body}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        debugPrint('[HealthInfoService] Lưu thông tin sức khỏe lên Supabase thành công!');
        return true;
      } else {
        debugPrint('[HealthInfoService] Thất bại: ${response.statusCode} - ${response.body}');
        return false;
      }
    } catch (e) {
      debugPrint('[HealthInfoService] Lỗi kết nối API health-information: $e');
      return false;
    }
  }
}
