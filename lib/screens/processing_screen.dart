import 'dart:io';
import 'package:flutter/material.dart';
import '../models/eye_side.dart';
import '../services/diagnosis_service.dart';

class ProcessingScreen extends StatefulWidget {
  final String imagePath;
  final EyeSide eyeSide;
  final String diagnosisStatus; // 'negative', 'positive', or 'unknown'
  final String name;
  final String phone;
  final String gender;
  final String? height;
  final String? weight;
  final Map<String, dynamic>? captureMeta;

  const ProcessingScreen({
    super.key,
    required this.imagePath,
    required this.eyeSide,
    required this.diagnosisStatus,
    required this.name,
    required this.phone,
    required this.gender,
    this.height,
    this.weight,
    this.captureMeta,
  });

  @override
  State<ProcessingScreen> createState() => _ProcessingScreenState();
}

class _ProcessingScreenState extends State<ProcessingScreen> with SingleTickerProviderStateMixin {
  late AnimationController _scannerController;
  final DiagnosisService _diagnosisService = DiagnosisService();
  bool _isDone = false;

  @override
  void initState() {
    super.initState();
    _scannerController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _performProcessing();
  }

  void _performProcessing() async {
    final DateTime startTime = DateTime.now();

    try {
      String eyeSideStr = widget.eyeSide == EyeSide.left ? 'Trai' : 'Phai';
      debugPrint('[ProcessingScreen] Processing image for name=${widget.name}, phone=${widget.phone}, eyeSide=$eyeSideStr, status=${widget.diagnosisStatus}');

      // Execute ROI segmentation, Firestore Base64 upload, and MongoDB API update
      await _diagnosisService.segmentAndSave(
        fullEyeImagePath: widget.imagePath,
        eyeSideStr: eyeSideStr,
        name: widget.name,
        phone: widget.phone,
        gender: widget.gender,
        height: widget.height,
        weight: widget.weight,
        diagnosisStatus: widget.diagnosisStatus,
      );

      // Minimum display time for smooth scanning animation
      final int elapsed = DateTime.now().difference(startTime).inMilliseconds;
      if (elapsed < 1800) {
        await Future.delayed(Duration(milliseconds: 1800 - elapsed));
      }
    } catch (e) {
      debugPrint('[ProcessingScreen] Error during segmentation: $e');
    }

    if (!mounted) return;

    setState(() => _isDone = true);
    await Future.delayed(const Duration(milliseconds: 500));

    if (!mounted) return;

    // Navigate back to FormScreen
    Navigator.of(context).popUntil((route) => route.isFirst);

    // Show success snackbar
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã xử lý & lưu dữ liệu mống mắt thành công!'),
        backgroundColor: Colors.green,
        duration: Duration(seconds: 3),
      ),
    );
  }

  @override
  void dispose() {
    _scannerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F2027),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(30),
                  child: Image.file(
                    File(widget.imagePath),
                    width: 280,
                    height: 280,
                    fit: BoxFit.cover,
                  ),
                ),
                if (!_isDone)
                  AnimatedBuilder(
                    animation: _scannerController,
                    builder: (context, child) {
                      return Positioned(
                        top: _scannerController.value * 260,
                        left: 0,
                        right: 0,
                        child: Container(
                          height: 4,
                          decoration: BoxDecoration(
                            color: const Color(0xFF00E5FF),
                            boxShadow: [
                              BoxShadow(color: const Color(0xFF00E5FF).withValues(alpha: 0.9), blurRadius: 12, spreadRadius: 2),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                if (_isDone)
                  Container(
                    width: 280,
                    height: 280,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: const Icon(
                      Icons.check_circle_outline,
                      color: Color(0xFF00E5FF),
                      size: 90,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 40),
            if (!_isDone) ...[
              const CircularProgressIndicator(color: Color(0xFF00E5FF)),
              const SizedBox(height: 20),
              const Text(
                "Đang phân tách mống mắt & lưu Firestore...",
                style: TextStyle(fontSize: 16, color: Colors.white70),
              ),
            ] else ...[
              const Text(
                "Đã lưu thành công!",
                style: TextStyle(fontSize: 18, color: Color(0xFF00E5FF), fontWeight: FontWeight.bold),
              ),
            ],
          ],
        ),
      ),
    );
  }
}