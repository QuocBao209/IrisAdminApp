import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'api_config.dart';
import 'auth_service.dart';
import 'iris_segmenter_dart.dart';

class SegmentResult {
  final String originalPath;
  final String roiPath;
  final String firestoreDocId;
  SegmentResult({
    required this.originalPath,
    required this.roiPath,
    required this.firestoreDocId,
  });
}

String removeDiacritics(String str) {
  var withDiacritics = 'àáãảạăằắẳẵặâầấẩẫậèéẽẻẹêềếểễệìíĩỉịòóõỏọôồốổỗộơờớởỡợùúũủụưừứửữựỳýỹỷỵđĐ';
  var withoutDiacritics = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyydd';
  
  String result = str.toLowerCase();
  for (int i = 0; i < withDiacritics.length; i++) {
    result = result.replaceAll(withDiacritics[i], withoutDiacritics[i]);
  }
  return result;
}

String toCleanFileName(String input) {
  String noDiacritics = removeDiacritics(input);
  return noDiacritics.trim().replaceAll(RegExp(r'\s+'), '_').replaceAll(RegExp(r'[^a-z0-9_]'), '');
}

class DiagnosisService {
  final IrisSegmenterDart _dartSegmenter = IrisSegmenterDart();

  /// Segments iris ROI, encodes original & ROI images into Base64 strings,
  /// saves Base64 document to Cloud Firestore ('iris_images' collection),
  /// and sends scan metadata + firestoreDocId to MongoDB Backend API (/api/v1/iris-scans).
  Future<SegmentResult> segmentAndSave({
    required String fullEyeImagePath,
    required String eyeSideStr, // 'Trai' or 'Phai'
    required String name,
    required String phone,
    required String gender,
    String? height,
    String? weight,
    required String diagnosisStatus, // 'negative', 'positive', or 'unknown'
    String? doctorAccount,
  }) async {
    // Lấy Email & Tên Bác sĩ từ đối tượng hoặc từ phiên đăng nhập AuthService
    final String? loggedEmail = doctorAccount ?? AuthService.currentUser?['email'];
    final String doctorName = (AuthService.currentUser?['name'] ?? '').toString().trim();
    
    if (loggedEmail == null || loggedEmail.trim().isEmpty) {
      debugPrint('[DiagnosisService] ERROR: Doctor account email is missing! User is not authenticated properly.');
      throw Exception('Tài khoản bác sĩ chưa đăng nhập hoặc không tìm thấy Email hợp lệ.');
    }

    final String effectiveDoctorEmail = loggedEmail.trim();

    debugPrint('[DiagnosisService] Starting segmentAndSave...');
    debugPrint('[DiagnosisService] Input params: name=$name, phone=$phone, gender=$gender, eyeSide=$eyeSideStr, status=$diagnosisStatus, doctorEmail=$effectiveDoctorEmail, doctorName=$doctorName');

    // 1. Phân tách mống mắt & Tạo dữ liệu Base64
    Uint8List originalBytes;
    Uint8List roiBytes;

    try {
      originalBytes = await File(fullEyeImagePath).readAsBytes();
      debugPrint('[DiagnosisService] Read original image bytes: ${originalBytes.length} bytes');

      final result = _dartSegmenter.process(originalBytes, eyeSide: eyeSideStr);
      roiBytes = result.roiBytes;
      debugPrint('[DiagnosisService] Successfully generated ROI image bytes: ${roiBytes.length} bytes');
    } catch (e) {
      debugPrint('[DiagnosisService] Segmentation error: $e');
      originalBytes = await File(fullEyeImagePath).readAsBytes();
      roiBytes = originalBytes;
    }

    String originalBase64 = base64Encode(originalBytes);
    String roiBase64 = base64Encode(roiBytes);
    debugPrint('[DiagnosisService] Encoded images to Base64 (original len: ${originalBase64.length}, roi len: ${roiBase64.length})');

    final String nowFormatted = DateFormat('dd/MM/yyyy HH:mm:ss').format(DateTime.now());
    final String scanDateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

    // 2. Lưu chuỗi Base64 vào Cloud Firestore collection 'iris_images'
    String firestoreDocId = '';
    try {
      debugPrint('[DiagnosisService] Saving Base64 doc to Cloud Firestore collection iris_images...');
      final docRef = await FirebaseFirestore.instance.collection('iris_images').add({
        'patient_phone': phone.trim(),
        'patient_name': name.trim(),
        'scan_date': scanDateStr,
        'eye_side': eyeSideStr,
        'original_image_base64': originalBase64,
        'roi_image_base64': roiBase64,
        'doctor_account': effectiveDoctorEmail,
        'doctor_name': doctorName,
        'created_at': nowFormatted,
      }).timeout(const Duration(seconds: 15));

      firestoreDocId = docRef.id;
      debugPrint('[DiagnosisService] Successfully saved Base64 document to Cloud Firestore! docId: $firestoreDocId');
    } catch (e, stack) {
      debugPrint('[DiagnosisService] ERROR SAVING TO FIRESTORE: $e');
      debugPrint('[DiagnosisService] Firestore Stacktrace: $stack');
      firestoreDocId = 'local_${DateTime.now().millisecondsSinceEpoch}';
    }

    // 3. Gửi Metadata bệnh nhân + firestoreDocId về MongoDB Backend API (/api/v1/iris-scans)
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/iris-scans');

      final bodyData = {
        'phone': phone.trim(),
        'name': name.trim(),
        'gender': gender,
        'height': height ?? '',
        'weight': weight ?? '',
        'doctor_account': effectiveDoctorEmail,
        'doctor_name': doctorName,
        'eye_side': eyeSideStr,
        'diagnosis_status': diagnosisStatus.toLowerCase().trim(),
        'firestore_doc_id': firestoreDocId,
        'scan_date': scanDateStr,
        'original_image_base64': originalBase64,
        'roi_image_base64': roiBase64,
      };

      debugPrint('[DiagnosisService] Sending POST $url (with Base64 payload length: ${originalBase64.length + roiBase64.length})');

      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(bodyData),
      );

      debugPrint('[DiagnosisService] Backend MongoDB response status: ${response.statusCode}, body: ${response.body}');
    } catch (e) {
      debugPrint('[DiagnosisService] Error sending scan metadata to MongoDB Backend: $e');
    }

    return SegmentResult(
      originalPath: fullEyeImagePath,
      roiPath: fullEyeImagePath,
      firestoreDocId: firestoreDocId,
    );
  }
}
