import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

import '../models/eye_side.dart';

class CameraScreen extends StatefulWidget {
  final String name;
  final String phone;
  final String email;
  final String gender;

  const CameraScreen({
    super.key,
    required this.name,
    required this.phone,
    required this.email,
    required this.gender,
  });

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

enum _IrisConnectionPhase { connecting, connected, disconnected }

class _CameraScreenState extends State<CameraScreen>
    with SingleTickerProviderStateMixin {
  _IrisConnectionPhase _connectionPhase = _IrisConnectionPhase.connecting;
  bool _isAutoCapturing = false;
  bool _isNavigatingToProcessing = false;
  bool _hasPreviewFrame = false;
  final ValueNotifier<Uint8List?> _previewFrameNotifier = ValueNotifier<Uint8List?>(null);
  StreamSubscription<dynamic>? _previewSubscription;
  StreamSubscription<dynamic>? _autoCaptureSubscription;
  StreamSubscription<dynamic>? _hintSubscription;
  final ImagePicker _picker = ImagePicker();
  DateTime _lastUiFrameAt = DateTime.fromMillisecondsSinceEpoch(0);
  static const _minUiFrameIntervalMs = 120;

  EyeSide _selectedEyeSide = EyeSide.left;

  String? _connectionError;

  late AnimationController _fixationController;

  static const _iritechChannel = MethodChannel('com.iritech.irisaegis/device');
  static const _previewStream = EventChannel('com.iritech.irisaegis/preview');
  static const _autoCaptureStream = EventChannel('com.iritech.irisaegis/auto_capture');
  static const _hintStream = EventChannel('com.iritech.irisaegis/capture_hint');

  @override
  void initState() {
    super.initState();

    _fixationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);

    _connectToIriTechDevice();
  }

  @override
  void dispose() {
    _fixationController.dispose();
    _previewSubscription?.cancel();
    _autoCaptureSubscription?.cancel();
    _hintSubscription?.cancel();
    _previewFrameNotifier.dispose();
    if (_connectionPhase == _IrisConnectionPhase.connected) {
      _iritechChannel.invokeMethod('stopPreview');
    }
    super.dispose();
  }

  void _listenIrisPreview() {
    _previewSubscription?.cancel();
    _previewSubscription = _previewStream.receiveBroadcastStream().listen(
          (event) {
        if (event is! Uint8List || !mounted) return;

        final now = DateTime.now();
        if (now.difference(_lastUiFrameAt).inMilliseconds < _minUiFrameIntervalMs) {
          return;
        }
        _lastUiFrameAt = now;

        _previewFrameNotifier.value = event;
        if (!_hasPreviewFrame && mounted) {
          setState(() => _hasPreviewFrame = true);
        }
      },
      onError: (error) {
        debugPrint('IriTech preview stream error: $error');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Iris preview error: $error'),
              backgroundColor: Colors.red,
            ),
          );
        }
      },
    );
  }

  void _listenAutoCapture() {
    _autoCaptureSubscription?.cancel();
    _autoCaptureSubscription = _autoCaptureStream.receiveBroadcastStream().listen(
          (event) {
        if (event is! String || event.isEmpty || !mounted || _isNavigatingToProcessing) {
          return;
        }
        _onAutoCaptured(event);
      },
      onError: (error) {
        debugPrint('IriTech auto capture error: $error');
      },
    );
  }

  Future<void> _saveImageToPhone(String imagePath, EyeSide side) async {
    try {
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

      String dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
      String sanitizedName = widget.name.replaceAll(' ', '');
      String folderName = '${sanitizedName}_${widget.phone}';
      
      String targetDirPath = '${docDir.path}/iris_data/$folderName/$dateStr';
      Directory targetDir = Directory(targetDirPath);
      
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }

      List<String> rois = [
        'roi_lung', 'roi_liver', 'roi_stomach', 'roi_heart', 
        'roi_kidney', 'roi_brain', 'roi_intestine'
      ];
      for (String roi in rois) {
        Directory roiDir = Directory('$targetDirPath/$roi');
        if (!await roiDir.exists()) {
          await roiDir.create();
        }
      }

      String emailStr = widget.email.isEmpty ? 'noemail' : widget.email;
      String sideStr = side == EyeSide.left ? 'Trai' : 'Phai';
      String fileName = '${sanitizedName}_${widget.phone}_${widget.gender}_${emailStr}_$sideStr.jpg';
      String targetImagePath = '$targetDirPath/$fileName';

      File sourceFile = File(imagePath);
      await sourceFile.copy(targetImagePath);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Successfully saved at:\nDocuments/iris_data/$folderName/$dateStr'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Save error: $e'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }
  }

  Future<void> _onAutoCaptured(String imagePath) async {
    if (_isNavigatingToProcessing || !mounted) return;

    setState(() {
      _isNavigatingToProcessing = true;
      _isAutoCapturing = true;
    });

    await _saveImageToPhone(imagePath, _selectedEyeSide);

    if (mounted) {
      Navigator.pop(context);
    }
  }

  void _resumeIrisStreams() {
    _listenAutoCapture();
    _listenIrisPreview();
  }

  Future<void> _connectToIriTechDevice() async {
    if (!mounted) return;
    setState(() => _connectionPhase = _IrisConnectionPhase.connecting);

    try {
      final String result = await _iritechChannel.invokeMethod('connectDevice');
      debugPrint("IriTech Log: $result");
      if (!mounted) return;
      setState(() => _connectionPhase = _IrisConnectionPhase.connected);
      _resumeIrisStreams();
    } catch (e) {
      debugPrint('Device not plugged in ($e). Require manual image selection.');
      if (!mounted) return;
      setState(() {
        _connectionPhase = _IrisConnectionPhase.disconnected;
        _connectionError = e.toString();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Device connection failed: $e'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 5),
        ),
      );
    }
  }

  // ───────────────────────────────────────────────
  //  Scan chỉ mắt trái hoặc mắt phải từ thiết bị
  // ───────────────────────────────────────────────

  /// Gọi native để scan CHỈ mắt trái qua IriTech SDK
  Future<void> _scanLeftEyeOnly() async {
    try {
      debugPrint('[IriTech] Start scanning LEFT EYE...');
      final String? result = await _iritechChannel.invokeMethod<String>(
        'captureLeftEye',
      );
      debugPrint('[IriTech] captureLeftEye result: $result');

      if (result != null && result.isNotEmpty && mounted) {
        await _saveImageToPhone(result, EyeSide.left);
        if (mounted) Navigator.pop(context);
      }
    } on PlatformException catch (e) {
      debugPrint('[IriTech] captureLeftEye error: ${e.message}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Left eye scan error: ${e.message}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Gọi native để scan CHỈ mắt phải qua IriTech SDK
  Future<void> _scanRightEyeOnly() async {
    try {
      debugPrint('[IriTech] Start scanning RIGHT EYE...');
      final String? result = await _iritechChannel.invokeMethod<String>(
        'captureRightEye',
      );
      debugPrint('[IriTech] captureRightEye result: $result');

      if (result != null && result.isNotEmpty && mounted) {
        await _saveImageToPhone(result, EyeSide.right);
        if (mounted) Navigator.pop(context);
      }
    } on PlatformException catch (e) {
      debugPrint('[IriTech] captureRightEye error: ${e.message}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Right eye scan error: ${e.message}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Scan theo eye side đã chọn
  Future<void> _scanSelectedEye() async {
    if (_selectedEyeSide == EyeSide.left) {
      await _scanLeftEyeOnly();
    } else {
      await _scanRightEyeOnly();
    }
  }

  // ───────────────────────────────────────────────
  //  Chọn ảnh từ thư viện
  // ───────────────────────────────────────────────

  Future<void> _pickImageFromGallery() async {
    try {
      final XFile? pickedFile = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1800,
        maxHeight: 1800,
      );

      if (pickedFile != null && mounted) {
        await _saveImageToPhone(pickedFile.path, _selectedEyeSide);
        if (mounted) Navigator.pop(context);
      }
    } catch (e) {
      debugPrint('Error picking image: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open image gallery: $e')),
        );
      }
    }
  }

  // ───────────────────────────────────────────────
  //  Widget chọn Mắt trái / Mắt phải
  // ───────────────────────────────────────────────

  Widget _buildEyeSideSelector({bool darkMode = false}) {
    final Color activeBg = const Color(0xFF4285F4);
    final Color inactiveBg = darkMode
        ? Colors.white.withValues(alpha: 0.12)
        : const Color(0xFFE8EAED);
    final Color activeText = Colors.white;
    final Color inactiveText = darkMode ? Colors.white70 : Colors.black54;

    return Container(
      decoration: BoxDecoration(
        color: darkMode ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF1F3F4),
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildEyeTab(
            label: 'Left Eye',
            icon: Icons.visibility,
            isActive: _selectedEyeSide == EyeSide.left,
            activeBg: activeBg,
            inactiveBg: inactiveBg,
            activeText: activeText,
            inactiveText: inactiveText,
            onTap: () => setState(() => _selectedEyeSide = EyeSide.left),
          ),
          const SizedBox(width: 4),
          _buildEyeTab(
            label: 'Right Eye',
            icon: Icons.visibility,
            isActive: _selectedEyeSide == EyeSide.right,
            activeBg: activeBg,
            inactiveBg: inactiveBg,
            activeText: activeText,
            inactiveText: inactiveText,
            onTap: () => setState(() => _selectedEyeSide = EyeSide.right),
          ),
        ],
      ),
    );
  }

  Widget _buildEyeTab({
    required String label,
    required IconData icon,
    required bool isActive,
    required Color activeBg,
    required Color inactiveBg,
    required Color activeText,
    required Color inactiveText,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeInOut,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        decoration: BoxDecoration(
          color: isActive ? activeBg : inactiveBg,
          borderRadius: BorderRadius.circular(11),
          boxShadow: isActive
              ? [BoxShadow(color: activeBg.withValues(alpha: 0.35), blurRadius: 8, offset: const Offset(0, 2))]
              : [],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: isActive ? activeText : inactiveText),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: isActive ? activeText : inactiveText,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────
  //  Build UI
  // ───────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (_connectionPhase == _IrisConnectionPhase.disconnected) {
      return _buildGalleryFallbackView();
    }

    return _buildIrisCaptureView(
      isConnecting: _connectionPhase == _IrisConnectionPhase.connecting,
    );
  }

  Widget _buildIrisCaptureView({required bool isConnecting}) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          ValueListenableBuilder<Uint8List?>(
            valueListenable: _previewFrameNotifier,
            builder: (context, frame, _) {
              if (frame == null) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(color: Colors.white),
                      const SizedBox(height: 16),
                      Text(
                        Platform.isAndroid
                            ? 'Waiting for image from IrisAegis...'
                            : 'Iris preview is only supported on Android',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, height: 1.5),
                      ),
                      if (Platform.isAndroid) ...[
                        const SizedBox(height: 18),
                        _buildEyeSideSelector(darkMode: true),
                      ],
                    ],
                  ),
                );
              }
              return Image.memory(
                frame,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                filterQuality: FilterQuality.low,
                width: double.infinity,
                height: double.infinity,
              );
            },
          ),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.center,
                colors: [
                  Colors.black.withValues(alpha: 0.55),
                  Colors.transparent,
                ],
              ),
            ),
          ),
          // ── Status chip (top-right) ──
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _buildStatusChip(
                  connected: true,
                  live: _hasPreviewFrame,
                  scanning: !_isAutoCapturing && _hasPreviewFrame,
                ),
              ),
            ),
          ),
          // ── Close button (top-left) — dùng chevron để tránh nhầm với dấu X giữa màn ──
          SafeArea(
            child: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 28),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          // ── Eye side selector (bottom) ──
          if (_hasPreviewFrame && !_isAutoCapturing)
            Positioned(
              left: 0,
              right: 0,
              bottom: 150,
              child: Center(
                child: _buildEyeSideSelector(
                  darkMode: true,
                ),
              ),
            ),
          // ── Khối vàng focus góc phải dưới ──
          if (_hasPreviewFrame && !_isAutoCapturing)
            Positioned(
              right: 20,
              bottom: 48,
              child: _buildFocusTarget(),
            ),
          // ── Auto scan indicator ──
          Positioned(
            bottom: 50,
            left: 0,
            right: 0,
            child: _buildAutoScanIndicator(isConnecting: isConnecting),
          ),
          if (isConnecting)
            Container(
              color: Colors.black54,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    CircularProgressIndicator(color: Colors.white),
                    SizedBox(height: 16),
                    Text(
                      'Connecting IrisAegis via USB...',
                      style: TextStyle(color: Colors.white, fontSize: 15),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAutoScanIndicator({required bool isConnecting}) {
    final active = _hasPreviewFrame && !isConnecting && !_isAutoCapturing;

    return Center(
      child: Container(
        width: 80,
        height: 80,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: active ? Colors.greenAccent : Colors.white38,
            width: 4,
          ),
        ),
        child: _isAutoCapturing
            ? const Padding(
          padding: EdgeInsets.all(18),
          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3),
        )
            : Icon(
          active ? Icons.visibility_rounded : Icons.remove_red_eye_outlined,
          color: Colors.white,
          size: 30,
        ),
      ),
    );
  }

  /// Khối sáng góc phải — điểm nhìn để căng mắt khi quét
  Widget _buildFocusTarget() {
    return AnimatedBuilder(
      animation: _fixationController,
      builder: (context, _) {
        final pulse = 0.75 + (_fixationController.value * 0.25);
        return Transform.scale(
          scale: pulse,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: const Color(0xFFFFD54F),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white, width: 2.5),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFFFD54F).withValues(alpha: 0.65),
                  blurRadius: 18,
                  spreadRadius: 2,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildGalleryFallbackView() {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FB),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(child: _buildStatusChip(connected: false)),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          children: [
            const Spacer(),
            Container(
              width: 110,
              height: 110,
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.usb_off_rounded, size: 52, color: Colors.orange),
            ),
            const SizedBox(height: 28),
            const Text(
              'No Iris Device Detected',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            const Text(
              'Phone camera is not used. Please connect IrisAegis-26T via USB or select an iris image from your gallery for analysis.',
              style: TextStyle(fontSize: 15, color: Colors.black54, height: 1.5),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 28),
            // ── Hiển thị lỗi kết nối (debug trên APK) ──
            if (_connectionError != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8E1),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.orange.withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.tips_and_updates_rounded, color: Colors.orange, size: 20),
                        SizedBox(width: 8),
                        Text(
                          'Troubleshooting Tips',
                          style: TextStyle(
                            color: Colors.orange,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildTip(Icons.cable_rounded, 'Check that the USB cable is firmly connected to the IrisAegis device.'),
                    _buildTip(Icons.usb_rounded, 'Enable USB OTG on your phone (Settings → OTG or Connections).'),
                    _buildTip(Icons.swap_horiz_rounded, 'Try a different USB port or cable.'),
                    _buildTip(Icons.refresh_rounded, 'Unplug and re-plug the device, then tap "Retry" below.'),
                  ],
                ),
              ),
            // ── Eye side selector ──
            _buildEyeSideSelector(darkMode: false),
            const SizedBox(height: 8),
            Text(
              'Selected: ${_selectedEyeSide.label}',
              style: const TextStyle(fontSize: 13, color: Colors.black45),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                onPressed: _pickImageFromGallery,
                icon: const Icon(Icons.photo_library_outlined),
                label: Text('Select ${_selectedEyeSide.label} image from gallery'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4285F4),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => _connectToIriTechDevice(),
              child: const Text('Retry connecting Iris device'),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusChip({
    required bool connected,
    bool live = false,
    bool scanning = false,
  }) {
    String label;
    if (!connected) {
      label = 'IrisAegis: OFF';
    } else if (scanning) {
      label = 'IrisAegis: SCAN';
    } else if (live) {
      label = 'IrisAegis: LIVE';
    } else {
      label = 'IrisAegis: ON';
    }

    return Chip(
      avatar: Icon(
        connected ? Icons.usb_rounded : Icons.usb_off_rounded,
        color: Colors.white,
        size: 18,
      ),
      label: Text(
        label,
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
      ),
      backgroundColor: connected
          ? (scanning ? Colors.lightGreen : (live ? Colors.green : Colors.green.withValues(alpha: 0.8)))
          : Colors.red.withValues(alpha: 0.7),
    );
  }

  Widget _buildTip(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Colors.orange.shade700),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, color: Colors.brown.shade700, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
