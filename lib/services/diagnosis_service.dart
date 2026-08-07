import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'health_info_service.dart';
import 'iris_segmenter_dart.dart';

class SegmentResult {
  final String originalPath;
  final String roiPath;
  SegmentResult({required this.originalPath, required this.roiPath});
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

  /// Segmentation, API submission, and local storage helper:
  /// Saves original captured photo (.jpg), cropped ROI photo (.png),
  /// and local patient metadata file (patient_info.json)
  /// into Documents/iris_data/[diagnosisStatus]/[patientName_lowercase]/
  Future<SegmentResult> segmentAndSave({
    required String fullEyeImagePath,
    required String eyeSideStr, // 'Trai' or 'Phai'
    required String name,
    required String gender,
    String? height,
    String? weight,
    required String diagnosisStatus, // 'negative', 'positive', or 'unknown'
  }) async {
    // 1. Trigger API Save to Backend Server
    try {
      await HealthInfoService.saveHealthInformation(
        name: name,
        gender: gender,
        height: height,
        weight: weight,
      );
    } catch (e) {
      debugPrint('[DiagnosisService] API save error: $e');
    }

    // 2. Prepare Local File System Storage
    Directory? docDir;
    if (Platform.isAndroid) {
      docDir = Directory('/storage/emulated/0/Documents');
      if (!await docDir.exists()) {
        docDir = await getExternalStorageDirectory();
      }
    } else {
      docDir = await getApplicationDocumentsDirectory();
    }

    if (docDir == null) {
      throw Exception('Documents directory not found');
    }

    // Folder name: only patient name in lowercase without diacritics
    String folderName = toCleanFileName(name);
    if (folderName.isEmpty) folderName = 'benh_nhan_khong_ten';

    String statusKey = diagnosisStatus.toLowerCase().trim();
    if (!['negative', 'positive', 'unknown'].contains(statusKey)) {
      statusKey = 'unknown';
    }

    // Storage path: Documents/iris_data/[statusKey]/[folderName]/
    String targetDirPath = '${docDir.path}/iris_data/$statusKey/$folderName';
    Directory targetDir = Directory(targetDirPath);

    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    // 3. Save / Update patient_info.json locally
    try {
      File patientJsonFile = File('$targetDirPath/patient_info.json');
      Map<String, dynamic> patientData = {
        'name': name,
        'gender': gender,
        'height': height ?? '',
        'weight': weight ?? '',
        'updated_at': DateTime.now().toIso8601String(),
      };
      await patientJsonFile.writeAsString(jsonEncode(patientData), flush: true);
    } catch (e) {
      debugPrint('[DiagnosisService] Error saving patient_info.json: $e');
    }

    String eyeSideClean = toCleanFileName(eyeSideStr); // 'trai' or 'phai'
    String genderClean = toCleanFileName(gender);      // 'nam' or 'nu'

    // 4. Save Original Image (.jpg)
    // Format: [TênViếtThường]_[GiớiTính]_[Mắt].jpg
    String originalFileName = '${folderName}_${genderClean}_$eyeSideClean.jpg';
    String targetOriginalPath = '$targetDirPath/$originalFileName';
    File sourceFile = File(fullEyeImagePath);
    if (await sourceFile.exists()) {
      await sourceFile.copy(targetOriginalPath);
    }

    // 5. Perform ROI Segmentation and Save ROI Image (.png)
    // Format: [TênViếtThường]_[Mắt]_roi_lung.png
    String roiFileName = '${folderName}_${eyeSideClean}_roi_lung.png';
    String targetRoiPath = '$targetDirPath/$roiFileName';

    try {
      final bytes = await File(fullEyeImagePath).readAsBytes();
      final result = _dartSegmenter.process(bytes, eyeSide: eyeSideStr);
      await File(targetRoiPath).writeAsBytes(result.roiBytes, flush: true);
      debugPrint('[DiagnosisService] Saved ROI image: $targetRoiPath');
    } catch (e) {
      debugPrint('[DiagnosisService] Segmentation error: $e');
      targetRoiPath = targetOriginalPath;
    }

    return SegmentResult(
      originalPath: targetOriginalPath,
      roiPath: targetRoiPath,
    );
  }
}
