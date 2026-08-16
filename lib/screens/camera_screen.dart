import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

import '../models/eye_side.dart';
import '../services/health_info_service.dart';
import 'processing_screen.dart';

class CameraScreen extends StatefulWidget {
  final bool isAdminFlow;
  final String? patientName;
  final String? patientPhone;
  final String? patientEmail;
  final String? patientGender;
  final String? patientAge;
  final String? patientHeight;
  final String? patientWeight;

  // Additional parameters for backward compatibility
  final String? name;
  final String? phone;
  final String? email;
  final String? gender;
  final String? height;
  final String? weight;

  const CameraScreen({
    super.key,
    this.isAdminFlow = false,
    this.patientName,
    this.patientPhone,
    this.patientEmail,
    this.patientGender,
    this.patientAge,
    this.patientHeight,
    this.patientWeight,
    this.name,
    this.phone,
    this.email,
    this.gender,
    this.height,
    this.weight,
  });

  String get effectiveName => patientName ?? name ?? '';
  String get effectivePhone => patientPhone ?? phone ?? '';
  String get effectiveEmail => patientEmail ?? email ?? '';
  String get effectiveGender => patientGender ?? gender ?? '';
  String get effectiveHeight => patientHeight ?? height ?? '';
  String get effectiveWeight => patientWeight ?? weight ?? '';

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

enum _IrisConnectionPhase { connecting, connected, disconnected }

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  _IrisConnectionPhase _connectionPhase = _IrisConnectionPhase.connecting;
  bool _isAutoCapturing = false;
  bool _isNavigatingToProcessing = false;
  bool _isScanning = false;
  bool _hasPreviewFrame = false;
  final ValueNotifier<Uint8List?> _previewFrameNotifier =
      ValueNotifier<Uint8List?>(null);
  StreamSubscription<dynamic>? _previewSubscription;
  StreamSubscription<dynamic>? _autoCaptureSubscription;
  StreamSubscription<dynamic>? _hintSubscription;
  final ImagePicker _picker = ImagePicker();
  DateTime _lastUiFrameAt = DateTime.fromMillisecondsSinceEpoch(0);
  static const _minUiFrameIntervalMs = 100;
  EyeSide _selectedEyeSide = EyeSide.left;

  String? _connectionError;
  String _hintMessage = 'Press Start to begin scanning';
  String _captureModeLabel = 'TIMEBASED 3000ms · K7+CLAHE · both eyes';

  int? _rightTotalScore;
  int? _rightUsableArea;
  String? _rightLiveness;
  int? _leftTotalScore;
  int? _leftUsableArea;
  String? _leftLiveness;

  static const _iritechChannel = MethodChannel('com.iritech.irisaegis/device');
  static const _previewStream = EventChannel('com.iritech.irisaegis/preview');
  static const _autoCaptureStream =
      EventChannel('com.iritech.irisaegis/auto_capture');
  static const _hintStream = EventChannel('com.iritech.irisaegis/capture_hint');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _connectToIriTechDevice();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _previewSubscription?.cancel();
    _autoCaptureSubscription?.cancel();
    _hintSubscription?.cancel();
    _previewFrameNotifier.dispose();
    if (_connectionPhase == _IrisConnectionPhase.connected) {
      _iritechChannel.invokeMethod('stopPreview');
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_connectionPhase != _IrisConnectionPhase.connected) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _stopCapture();
    }
  }

  void _listenIrisPreview() {
    _previewSubscription?.cancel();
    _previewSubscription = _previewStream.receiveBroadcastStream().listen(
      (event) {
        if (event is! Uint8List || !mounted) return;

        final now = DateTime.now();
        if (now.difference(_lastUiFrameAt).inMilliseconds <
            _minUiFrameIntervalMs) {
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
          setState(() {
            _isScanning = false;
            _hintMessage = 'Preview error: $error';
          });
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

  void _applyScoreEvent(Map event) {
    setState(() {
      _rightTotalScore =
          (event['rightTotalScore'] as num?)?.toInt() ??
          (event['totalScore'] as num?)?.toInt();
      _rightUsableArea =
          (event['rightUsableArea'] as num?)?.toInt() ??
          (event['usableArea'] as num?)?.toInt();
      _rightLiveness =
          event['rightLiveness']?.toString() ?? event['liveness']?.toString();
      _leftTotalScore = (event['leftTotalScore'] as num?)?.toInt();
      _leftUsableArea = (event['leftUsableArea'] as num?)?.toInt();
      _leftLiveness = event['leftLiveness']?.toString();
      _isScanning = false;
    });
  }

  void _listenAutoCapture() {
    _autoCaptureSubscription?.cancel();
    _autoCaptureSubscription = _autoCaptureStream.receiveBroadcastStream()
        .listen(
          (event) {
            if (!mounted || _isNavigatingToProcessing) return;

            if (event is Map) {
              _applyScoreEvent(event);

              final rightPath = event['rightPath']?.toString();
              final leftPath = event['leftPath']?.toString();
              final path = event['path']?.toString() ?? rightPath;

              if (leftPath != null && leftPath.isNotEmpty) {
                _saveImageToPhone(leftPath, EyeSide.left);
              }
              if (rightPath != null && rightPath.isNotEmpty) {
                _saveImageToPhone(rightPath, EyeSide.right);
              }

              if (path != null && path.isNotEmpty) {
                _onAutoCaptured(path, side: _selectedEyeSide);
              } else if ((leftPath != null && leftPath.isNotEmpty) ||
                  (rightPath != null && rightPath.isNotEmpty)) {
                if (mounted) Navigator.pop(context);
              } else {
                setState(() {
                  _isScanning = false;
                  _hintMessage = 'Scan finished but no image saved';
                });
              }
              return;
            }

            if (event is String && event.isNotEmpty) {
              _onAutoCaptured(event);
            }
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
      String sanitizedName = widget.effectiveName.replaceAll(' ', '');
      String phoneStr = widget.effectivePhone;
      String folderName = '${sanitizedName}_$phoneStr';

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

      String emailStr = widget.effectiveEmail.isEmpty ? 'noemail' : widget.effectiveEmail;
      String genderStr = widget.effectiveGender;
      String sideStr = side == EyeSide.left ? 'Trai' : 'Phai';
      String fileName = '${sanitizedName}_${phoneStr}_${genderStr}_${emailStr}_$sideStr.jpg';
      String targetImagePath = '$targetDirPath/$fileName';

      File sourceFile = File(imagePath);
      await sourceFile.copy(targetImagePath);

      // Lưu thông tin form lên backend CSDL health_information
      await HealthInfoService.saveHealthInformation(
        name: widget.effectiveName,
        gender: widget.effectiveGender,
        height: widget.effectiveHeight,
        weight: widget.effectiveWeight,
      );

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

  Future<void> _onAutoCaptured(String imagePath, {EyeSide? side}) async {
    if (_isNavigatingToProcessing || !mounted) return;

    setState(() {
      _isNavigatingToProcessing = true;
      _isAutoCapturing = true;
      _isScanning = false;
    });

    await _showDiagnosisStatusDialog(imagePath, side: side ?? _selectedEyeSide, isFromGallery: false);

    if (!mounted) return;

    setState(() {
      _isNavigatingToProcessing = false;
      _isAutoCapturing = false;
      _hasPreviewFrame = false;
      _hintMessage = 'Bấm Start để quét lại';
    });
  }

  Future<void> _showDiagnosisStatusDialog(
    String imagePath, {
    EyeSide? side,
    bool isFromGallery = false,
  }) async {
    EyeSide selectedEyeSideInDialog = side ?? _selectedEyeSide;
    final eyeSideText = selectedEyeSideInDialog == EyeSide.left ? 'Mắt Trái' : 'Mắt Phải';

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF203A43),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: const Text(
                'Xác Nhận & Chẩn Đoán',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                textAlign: TextAlign.center,
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      File(imagePath),
                      width: 130,
                      height: 130,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 14),

                  // If picking from gallery: Allow selecting Left / Right Eye position
                  if (isFromGallery) ...[
                    const Text(
                      'Xác định vị trí mắt:',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ChoiceChip(
                          avatar: Icon(
                            Icons.remove_red_eye,
                            size: 16,
                            color: selectedEyeSideInDialog == EyeSide.left ? Colors.black : Colors.white70,
                          ),
                          label: const Text('Mắt Trái'),
                          selected: selectedEyeSideInDialog == EyeSide.left,
                          selectedColor: const Color(0xFF00E5FF),
                          backgroundColor: Colors.white.withValues(alpha: 0.1),
                          labelStyle: TextStyle(
                            color: selectedEyeSideInDialog == EyeSide.left ? Colors.black : Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                          onSelected: (selected) {
                            if (selected) {
                              setDialogState(() => selectedEyeSideInDialog = EyeSide.left);
                            }
                          },
                        ),
                        const SizedBox(width: 10),
                        ChoiceChip(
                          avatar: Icon(
                            Icons.remove_red_eye,
                            size: 16,
                            color: selectedEyeSideInDialog == EyeSide.right ? Colors.black : Colors.white70,
                          ),
                          label: const Text('Mắt Phải'),
                          selected: selectedEyeSideInDialog == EyeSide.right,
                          selectedColor: const Color(0xFF00E5FF),
                          backgroundColor: Colors.white.withValues(alpha: 0.1),
                          labelStyle: TextStyle(
                            color: selectedEyeSideInDialog == EyeSide.right ? Colors.black : Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                          onSelected: (selected) {
                            if (selected) {
                              setDialogState(() => selectedEyeSideInDialog = EyeSide.right);
                            }
                          },
                        ),
                      ],
                    ),
                  ] else ...[
                    // Hardware Scan: Show read-only Eye Badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF00E5FF).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Mắt đã quét: $eyeSideText',
                        style: const TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),
                  const Text(
                    'Vui lòng chọn kết quả chẩn đoán:',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  const SizedBox(height: 12),

                  // 1. Button Negative (Âm tính)
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade600,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 42),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.check_circle, size: 20),
                    label: const Text('Negative (Âm tính)', style: TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      _navigateToProcessing(imagePath, selectedEyeSideInDialog, 'negative');
                    },
                  ),
                  const SizedBox(height: 8),

                  // 2. Button Positive (Dương tính)
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red.shade600,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 42),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.warning_amber_rounded, size: 20),
                    label: const Text('Positive (Dương tính)', style: TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      _navigateToProcessing(imagePath, selectedEyeSideInDialog, 'positive');
                    },
                  ),
                  const SizedBox(height: 8),

                  // 3. Button Unknown (Chưa xác định)
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.amber.shade700,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 42),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.help_outline, size: 20),
                    label: const Text('Unknown (Chưa xác định)', style: TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      _navigateToProcessing(imagePath, selectedEyeSideInDialog, 'unknown');
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _navigateToProcessing(String imagePath, EyeSide side, String status) {
    if (!mounted) return;

    Map<String, dynamic> captureMeta = {
      'rightTotalScore': _rightTotalScore,
      'rightUsableArea': _rightUsableArea,
      'rightLiveness': _rightLiveness,
      'leftTotalScore': _leftTotalScore,
      'leftUsableArea': _leftUsableArea,
      'leftLiveness': _leftLiveness,
    };

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ProcessingScreen(
          imagePath: imagePath,
          eyeSide: side,
          diagnosisStatus: status,
          name: widget.effectiveName,
          phone: widget.effectivePhone,
          gender: widget.effectiveGender,
          height: widget.effectiveHeight,
          weight: widget.effectiveWeight,
          captureMeta: captureMeta,
        ),

      ),
    );
  }

  void _resumeIrisStreams() {
    _listenAutoCapture();
    _listenIrisPreview();
    _listenCaptureHints();
  }

  void _listenCaptureHints() {
    _hintSubscription?.cancel();
    _hintSubscription = _hintStream.receiveBroadcastStream().listen(
      (event) {
        if (!mounted) return;
        if (event is Map) {
          final type = event['type']?.toString() ?? '';
          final message = event['message']?.toString() ?? '';
          if (type == 'score') {
            _applyScoreEvent(event);
            if (message.isNotEmpty) {
              setState(() => _hintMessage = message.split('\n').first);
            }
          } else if (message.isNotEmpty) {
            setState(() => _hintMessage = message);
          }
        } else if (event is String && event.isNotEmpty) {
          setState(() => _hintMessage = event);
        }
      },
      onError: (error) {
        debugPrint('IriTech hint stream error: $error');
      },
    );
  }

  Future<void> _loadQualityThresholds() async {
    try {
      final raw =
          await _iritechChannel.invokeMethod<dynamic>('getQualityThresholds');
      if (raw is Map && mounted) {
        final mode = raw['captureMode']?.toString() ?? 'TIMEBASED';
        final ms = (raw['captureTimeMs'] as num?)?.toInt() ?? 3000;
        final kind = raw['imageKind']?.toString() ?? 'K7+CLAHE';
        setState(
          () => _captureModeLabel = '$mode ${ms}ms · $kind · both eyes',
        );
      }
    } catch (e) {
      debugPrint('getQualityThresholds: $e');
    }
  }

  Future<void> _startCapture() async {
    if (_connectionPhase != _IrisConnectionPhase.connected || _isScanning) {
      return;
    }
    setState(() {
      _isScanning = true;
      _hasPreviewFrame = false;
      _hintMessage = 'Scanning both eyes...';
      _rightTotalScore = null;
      _rightUsableArea = null;
      _rightLiveness = null;
      _leftTotalScore = null;
      _leftUsableArea = null;
      _leftLiveness = null;
    });
    _previewFrameNotifier.value = null;
    try {
      await _iritechChannel.invokeMethod('startPreview');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isScanning = false;
        _hintMessage = 'Start failed: $e';
      });
    }
  }

  Future<void> _stopCapture() async {
    try {
      await _iritechChannel.invokeMethod('stopPreview');
    } catch (_) {}
    _previewFrameNotifier.value = null;
    if (!mounted) return;
    setState(() {
      _isScanning = false;
      _hasPreviewFrame = false;
      _hintMessage = 'Stopped — press Start to scan again';
    });
  }

  Future<void> _connectToIriTechDevice() async {
    if (!mounted) return;
    setState(() => _connectionPhase = _IrisConnectionPhase.connecting);

    try {
      final String result = await _iritechChannel.invokeMethod('connectDevice');
      debugPrint("IriTech Log: $result");
      if (!mounted) return;
      setState(() => _connectionPhase = _IrisConnectionPhase.connected);
      await _loadQualityThresholds();
      _resumeIrisStreams();
      setState(
        () => _hintMessage = 'Ready — press Start to scan both eyes',
      );
    } catch (e) {
      debugPrint(
        "IriTech Log: Scanner not connected ($e). Ask user to pick an image.",
      );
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
        await _showDiagnosisStatusDialog(pickedFile.path, side: _selectedEyeSide, isFromGallery: true);
      }
    } catch (e) {
      debugPrint("Error picking image: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Không thể mở thư viện ảnh: $e")),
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
                      Icon(
                        _isScanning
                            ? Icons.visibility_rounded
                            : Icons.play_circle_outline,
                        color: Colors.white54,
                        size: 56,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        !Platform.isAndroid
                            ? 'Iris preview is only supported on Android'
                            : (isConnecting
                                ? 'Connecting to IrisAegis...'
                                : (_isScanning
                                    ? 'Waiting for IrisAegis image...'
                                    : 'Press START to scan both eyes')),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                );
              }
              return ColoredBox(
                color: Colors.black,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 48,
                    ),
                    child: Image.memory(
                      frame,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.medium,
                      width: double.infinity,
                    ),
                  ),
                ),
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
          SafeArea(
            child: IconButton(
              icon: const Icon(
                Icons.arrow_back_ios_new_rounded,
                color: Colors.white,
                size: 28,
              ),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 52, 16, 0),
                child: _buildQualityScorePanel(),
              ),
            ),
          ),
          if (_hintMessage.isNotEmpty)
            SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(72, 12, 120, 0),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _hintMessage,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            bottom: 40,
            left: 0,
            right: 0,
            child: _buildStartStopBar(isConnecting: isConnecting),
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

  Widget _buildEyeScoreLine({
    required String label,
    required int? score,
    required int? usable,
    required String? liveness,
  }) {
    final hasScore = score != null && usable != null;
    final scoreColor = !hasScore
        ? Colors.white70
        : (liveness == 'REAL' ? Colors.greenAccent : Colors.orangeAccent);

    return Text(
      hasScore
          ? '$label: Total Score = $score, Usable Area = $usable'
              '${liveness != null ? ', $liveness eye' : ''}'
          : '$label: —',
      style: TextStyle(
        color: scoreColor,
        fontWeight: FontWeight.w700,
        fontSize: 12,
        height: 1.35,
      ),
    );
  }

  Widget _buildQualityScorePanel() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white24),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          height: 1.35,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Iris Capture',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            const SizedBox(height: 4),
            Text(_captureModeLabel),
            const SizedBox(height: 6),
            _buildEyeScoreLine(
              label: 'Right Eye',
              score: _rightTotalScore,
              usable: _rightUsableArea,
              liveness: _rightLiveness,
            ),
            _buildEyeScoreLine(
              label: 'Left Eye',
              score: _leftTotalScore,
              usable: _leftUsableArea,
              liveness: _leftLiveness,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStartStopBar({required bool isConnecting}) {
    final canStart =
        !isConnecting &&
        _connectionPhase == _IrisConnectionPhase.connected &&
        !_isScanning &&
        !_isAutoCapturing;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        children: [
          Expanded(
            child: ElevatedButton(
              onPressed: canStart ? _startCapture : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFC107),
                foregroundColor: Colors.black,
                disabledBackgroundColor: Colors.white24,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                _isScanning ? 'SCANNING...' : 'START',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ElevatedButton(
              onPressed: (_isScanning || _hasPreviewFrame) ? _stopCapture : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white12,
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.white10,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text(
                'STOP',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
        ],
      ),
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
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 28),
          child: Column(
            children: [
              const SizedBox(height: 12),
              Container(
                width: 110,
                height: 110,
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.usb_off_rounded,
                  size: 52,
                  color: Colors.orange,
                ),
              ),
              const SizedBox(height: 24),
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
              const SizedBox(height: 20),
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
                      Row(
                        children: const [
                          Icon(Icons.error_outline, color: Colors.red, size: 20),
                          SizedBox(width: 8),
                          Text(
                            'Connection error:',
                            style: TextStyle(
                              color: Colors.red,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _connectionError!,
                        style: const TextStyle(
                          color: Colors.red,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                      const Divider(height: 20, color: Colors.orange),
                      Row(
                        children: const [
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
              _buildEyeSideSelector(darkMode: false),
              const SizedBox(height: 8),
              Text(
                'Selected: ${_selectedEyeSide.label}',
                style: const TextStyle(fontSize: 13, color: Colors.black45),
              ),
              const SizedBox(height: 24),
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
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => _connectToIriTechDevice(),
                child: const Text('Retry connecting Iris device'),
              ),
            ],
          ),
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
          ? (scanning
              ? Colors.lightGreen
              : (live ? Colors.green : Colors.green.withValues(alpha: 0.8)))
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
