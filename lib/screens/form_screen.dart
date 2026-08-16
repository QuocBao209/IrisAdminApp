import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:http/http.dart' as http;
import '../services/api_config.dart';
import '../services/auth_service.dart';
import 'login_screen.dart';
import 'history_screen.dart';
import 'camera_screen.dart';
import 'statistics_screen.dart';

class FormScreen extends StatefulWidget {
  const FormScreen({super.key});

  @override
  State<FormScreen> createState() => _FormScreenState();
}

class _FormScreenState extends State<FormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();
  final _nameController = TextEditingController();
  final _heightController = TextEditingController();
  final _weightController = TextEditingController();
  
  String _gender = 'Nam';
  bool _isCheckingPhone = false;

  @override
  void dispose() {
    _phoneController.dispose();
    _nameController.dispose();
    _heightController.dispose();
    _weightController.dispose();
    super.dispose();
  }

  Future<void> _checkPhoneDuplicate(String phone) async {
    final cleanPhone = phone.trim();
    if (cleanPhone.length < 9) return;

    setState(() => _isCheckingPhone = true);
    debugPrint('[FormScreen] Checking phone duplicate for: $cleanPhone');

    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/iris-scans/check-phone/$cleanPhone');
      final response = await http.get(url);

      debugPrint('[FormScreen] Check phone response status: ${response.statusCode}, body: ${response.body}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['code'] == 'EXISTS' && data['data'] != null) {
          final patient = data['data'];
          setState(() {
            _nameController.text = patient['name'] ?? '';
            _gender = (patient['gender'] == 'Nu') ? 'Nu' : 'Nam';
            _heightController.text = patient['height'] ?? '';
            _weightController.text = patient['weight'] ?? '';
          });

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Đã tìm thấy thông tin bệnh nhân cũ: ${patient['name']}'),
                backgroundColor: const Color(0xFF00E5FF),
                duration: const Duration(seconds: 3),
              ),
            );
          }
        }
      }
    } catch (e) {
      debugPrint('[FormScreen] Error checking phone duplicate: $e');
    } finally {
      if (mounted) setState(() => _isCheckingPhone = false);
    }
  }

  void _logout() async {
    try {
      await AuthService().signOut();
    } catch (e) {
      debugPrint('Sign out error: $e');
    }
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (context) => const LoginScreen()),
      (route) => false,
    );
  }

  void _startScan() {
    if (_formKey.currentState!.validate()) {
      debugPrint('[FormScreen] Validated! Navigating to CameraScreen with phone: ${_phoneController.text.trim()}, name: ${_nameController.text.trim()}');
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => CameraScreen(
            phone: _phoneController.text.trim(),
            name: _nameController.text.trim(),
            gender: _gender,
            height: _heightController.text.trim(),
            weight: _weightController.text.trim(),
          ),
        ),
      );
    }
  }

  Widget _buildGlassCard({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(20.0),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final adminName = (AuthService.currentUser?['name'] ?? '').toString().trim();

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(
          adminName.isNotEmpty ? adminName : 'Data Collection',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.bar_chart_rounded, color: Color(0xFF00E5FF)),
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const StatisticsScreen()),
            );
          },
          tooltip: 'Statistics',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.history, color: Color(0xFF00E5FF)),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const HistoryScreen()),
              );
            },
            tooltip: 'Scan History',
          ),
          IconButton(
            icon: const Icon(Icons.logout, color: Colors.white70),
            onPressed: _logout,
            tooltip: 'Logout',
          ),
        ],
      ),
      body: Stack(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF0F2027), Color(0xFF203A43), Color(0xFF2C5364)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20.0),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Personal Information',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF00E5FF), letterSpacing: 1.2),
                    ).animate().fadeIn(duration: 400.ms).slideX(begin: -0.2, end: 0),
                    const SizedBox(height: 12),
                    
                    _buildGlassCard(
                      child: Column(
                        children: [
                          TextFormField(
                            controller: _nameController,
                            style: const TextStyle(color: Colors.white),
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Full Name',
                              labelStyle: TextStyle(color: Colors.white70),
                              prefixIcon: Icon(Icons.person, color: Colors.white70),
                            ),
                            validator: (value) => value!.isEmpty ? 'Please enter full name' : null,
                          ),
                          const SizedBox(height: 16),

                          TextFormField(
                            controller: _phoneController,
                            style: const TextStyle(color: Colors.white),
                            keyboardType: TextInputType.phone,
                            textInputAction: TextInputAction.next,
                            onChanged: (val) {
                              if (val.trim().length >= 9) {
                                _checkPhoneDuplicate(val);
                              }
                            },
                            decoration: InputDecoration(
                              labelText: 'Phone Number',
                              labelStyle: const TextStyle(color: Colors.white70),
                              prefixIcon: const Icon(Icons.phone, color: Color(0xFF00E5FF)),
                              suffixIcon: _isCheckingPhone
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: Padding(
                                        padding: EdgeInsets.all(12.0),
                                        child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF00E5FF)),
                                      ),
                                    )
                                  : null,
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Vui lòng nhập số điện thoại';
                              }
                              if (value.trim().length < 9) {
                                return 'Số điện thoại phải chứa từ 9-11 chữ số';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),

                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _heightController,
                                  style: const TextStyle(color: Colors.white),
                                  textInputAction: TextInputAction.next,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: const InputDecoration(
                                    labelText: 'Height (cm)',
                                    labelStyle: TextStyle(color: Colors.white70),
                                    prefixIcon: Icon(Icons.height, color: Colors.white70),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: TextFormField(
                                  controller: _weightController,
                                  style: const TextStyle(color: Colors.white),
                                  textInputAction: TextInputAction.done,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: const InputDecoration(
                                    labelText: 'Weight (kg)',
                                    labelStyle: TextStyle(color: Colors.white70),
                                    prefixIcon: Icon(Icons.monitor_weight_outlined, color: Colors.white70),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),
                          Row(
                            children: [
                              const Text('Gender:', style: TextStyle(fontWeight: FontWeight.w600, color: Colors.white70)),
                              const SizedBox(width: 16),
                              Expanded(
                                child: SegmentedButton<String>(
                                  style: SegmentedButton.styleFrom(
                                    backgroundColor: Colors.white.withValues(alpha: 0.05),
                                    selectedForegroundColor: Colors.black,
                                    selectedBackgroundColor: const Color(0xFF00E5FF),
                                    foregroundColor: Colors.white,
                                  ),
                                  segments: const [
                                    ButtonSegment(value: 'Nam', label: Text('Male'), icon: Icon(Icons.male)),
                                    ButtonSegment(value: 'Nu', label: Text('Female'), icon: Icon(Icons.female)),
                                  ],
                                  selected: {_gender},
                                  onSelectionChanged: (Set<String> newSelection) {
                                    setState(() {
                                      _gender = newSelection.first;
                                    });
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ).animate().fadeIn(delay: 200.ms).slideY(begin: 0.1, end: 0),
                    
                    const SizedBox(height: 48),
                    ElevatedButton.icon(
                      onPressed: _startScan,
                      icon: const Icon(Icons.radar, size: 28),
                      label: const Text('START SCAN', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: 2)),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        shadowColor: const Color(0xFF00E5FF),
                        elevation: 12,
                      ),
                    ).animate().fadeIn(delay: 400.ms).scaleXY(begin: 0.95, end: 1.0, duration: 300.ms),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
