import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../services/api_config.dart';
import '../services/auth_service.dart';

// Background container with dark gradient
Widget _buildGradientBackground({required Widget child}) {
  return Stack(
    children: [
      Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF0F2027), Color(0xFF203A43), Color(0xFF2C5364)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
      ),
      SafeArea(child: child),
    ],
  );
}

// Glassmorphic card
Widget _buildCard({required Widget child, EdgeInsetsGeometry? margin, VoidCallback? onTap}) {
  return Container(
    margin: margin,
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.2),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: child,
        ),
      ),
    ),
  );
}

// =========================================================================
// LEVEL 1: ROOT CATEGORIES (Negative, Positive, Unknown) with Search
// =========================================================================
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  bool _isLoading = true;
  int _uniquePatientsCount = 0;
  int _negCount = 0;
  int _posCount = 0;
  int _unkCount = 0;

  @override
  void initState() {
    super.initState();
    _fetchSummary();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchSummary([String? query]) async {
    setState(() => _isLoading = true);
    final searchQuery = query ?? _searchController.text.trim();
    final currentDoctorEmail = (AuthService.currentUser?['email'] ?? '').toString().trim();
    debugPrint('[HistoryScreen] Fetching summary for query: "$searchQuery", doctor: "$currentDoctorEmail"');

    try {
      final url = Uri.parse(
        '${ApiConfig.baseUrl}/iris-scans/summary?name=${Uri.encodeComponent(searchQuery)}&doctor_account=${Uri.encodeComponent(currentDoctorEmail)}',
      );
      final response = await http.get(url);

      debugPrint('[HistoryScreen] Summary response status: ${response.statusCode}');
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['code'] == 'SUCCESS' && data['data'] != null) {
          final summaryData = data['data'];
          setState(() {
            _uniquePatientsCount = summaryData['unique_patients_count'] ?? 0;
            final counts = summaryData['counts'] ?? {};
            _negCount = counts['negative_folder_count'] ?? 0;
            _posCount = counts['positive_folder_count'] ?? 0;
            _unkCount = counts['unknown_folder_count'] ?? 0;
          });
          debugPrint('[HistoryScreen] Loaded summary: unique_patients=$_uniquePatientsCount, neg=$_negCount, pos=$_posCount, unk=$_unkCount');
        }
      }
    } catch (e) {
      debugPrint('[HistoryScreen] Error fetching summary: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _onCategoryTap(String status, String title) {
    debugPrint('[HistoryScreen] Category tapped: status=$status -> Navigating to Patient List Screen Level 2');
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PatientListScreen(
          status: status,
          statusTitle: title,
          searchQuery: _searchController.text.trim(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Lịch sử quét', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: _buildGradientBackground(
        child: Column(
          children: [
            // Search Bar
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: TextField(
                controller: _searchController,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'Tìm theo Tên hoặc Số Điện Thoại...',
                  hintStyle: const TextStyle(color: Colors.white54),
                  prefixIcon: const Icon(Icons.search, color: Color(0xFF00E5FF)),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, color: Colors.white54),
                          onPressed: () {
                            _searchController.clear();
                            _fetchSummary();
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.1),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: (value) => _fetchSummary(value),
              ),
            ),

            if (_isLoading)
              const Expanded(child: Center(child: CircularProgressIndicator(color: Color(0xFF00E5FF))))
            else
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    if (_searchController.text.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12.0),
                        child: Text(
                          'Kết quả tìm kiếm cho "${_searchController.text}": $_uniquePatientsCount bệnh nhân',
                          style: const TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.w600),
                        ),
                      ),

                    _buildCategoryCard(
                      title: 'Negative',
                      count: _negCount,
                      onTap: () => _onCategoryTap('negative', 'Negative'),
                    ),

                    _buildCategoryCard(
                      title: 'Positive',
                      count: _posCount,
                      onTap: () => _onCategoryTap('positive', 'Positive'),
                    ),

                    _buildCategoryCard(
                      title: 'Unknown',
                      count: _unkCount,
                      onTap: () => _onCategoryTap('unknown', 'Unknown'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryCard({
    required String title,
    required int count,
    required VoidCallback onTap,
  }) {
    return _buildCard(
      margin: const EdgeInsets.only(bottom: 16),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.folder, color: Color(0xFF00E5FF), size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.folder_outlined, size: 14, color: Colors.white70),
                    const SizedBox(width: 5),
                    Text(
                      'Số lượng thư mục: $count',
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: Colors.white54),
        ],
      ),
    );
  }
}

// =========================================================================
// LEVEL 2: PATIENT FOLDERS SCREEN (Format: Tên bệnh nhân_SĐT)
// =========================================================================
class PatientListScreen extends StatefulWidget {
  final String status;
  final String statusTitle;
  final String searchQuery;

  const PatientListScreen({
    super.key,
    required this.status,
    required this.statusTitle,
    required this.searchQuery,
  });

  @override
  State<PatientListScreen> createState() => _PatientListScreenState();
}

class _PatientListScreenState extends State<PatientListScreen> {
  late TextEditingController _searchController;
  bool _isLoading = true;
  List<Map<String, dynamic>> _patientFolders = [];

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.searchQuery);
    _fetchPatientFolders(widget.searchQuery);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchPatientFolders([String? query]) async {
    setState(() => _isLoading = true);
    final search = query ?? _searchController.text.trim();
    final currentDoctorEmail = (AuthService.currentUser?['email'] ?? '').toString().trim().toLowerCase();
    debugPrint('[PatientListScreen] Fetching patients for status=${widget.status}, search=$search, doctor=$currentDoctorEmail');

    try {
      final url = Uri.parse(
        '${ApiConfig.baseUrl}/iris-scans/history?status=${widget.status}&search=${Uri.encodeComponent(search)}&doctor_account=${Uri.encodeComponent(currentDoctorEmail)}',
      );
      final response = await http.get(url);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['code'] == 'SUCCESS' && data['data'] != null) {
          final List items = data['data']['items'] ?? [];
          final currentDoctorName = (AuthService.currentUser?['name'] ?? '').toString().trim();
          
          // Client-side filter to guarantee only records of current doctor
          final filteredItems = items.where((item) {
            if (currentDoctorEmail.isEmpty) return true;
            final itemDoctor = (item['doctor_account'] ?? '').toString().trim().toLowerCase();
            return itemDoctor == currentDoctorEmail;
          }).toList();

          // Group items by patient_phone
          final Map<String, Map<String, dynamic>> grouped = {};
          for (var item in filteredItems) {
            final phone = item['patient_phone'] ?? '0000000000';
            if (!grouped.containsKey(phone)) {
              String docName = (item['doctor_name'] ?? '').toString().trim();
              if (docName.isEmpty || docName.contains('@')) {
                docName = currentDoctorName.isNotEmpty ? currentDoctorName : 'Bác sĩ';
              }

              grouped[phone] = {
                'phone': phone,
                'name': item['patient_name'] ?? 'Bệnh nhân',
                'gender': item['gender'] ?? 'Chưa rõ',
                'height': item['height'] ?? '',
                'weight': item['weight'] ?? '',
                'doctor_account': item['doctor_account'] ?? '',
                'doctor_name': docName,
                'folder_name': '${item['patient_name'] ?? 'Bệnh nhân'}_$phone',
                'scans': [],
              };
            }
            grouped[phone]!['scans'].add(item);
          }

          setState(() {
            _patientFolders = grouped.values.toList();
          });
          debugPrint('[PatientListScreen] Loaded ${_patientFolders.length} patient folders');
        }
      }
    } catch (e) {
      debugPrint('[PatientListScreen] Error fetching patients: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(widget.statusTitle, style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: _buildGradientBackground(
        child: Column(
          children: [
            // Search Bar (Đồng bộ giao diện & logic với Cấp 1)
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: TextField(
                controller: _searchController,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'Tìm theo Tên hoặc Số Điện Thoại...',
                  hintStyle: const TextStyle(color: Colors.white54),
                  prefixIcon: const Icon(Icons.search, color: Color(0xFF00E5FF)),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, color: Colors.white54),
                          onPressed: () {
                            _searchController.clear();
                            setState(() {});
                            _fetchPatientFolders('');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.1),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
                onChanged: (val) {
                  setState(() {});
                },
                onSubmitted: (value) => _fetchPatientFolders(value.trim()),
              ),
            ),

            if (_searchController.text.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 16.0, right: 16.0, bottom: 12.0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Kết quả tìm kiếm cho "${_searchController.text}": ${_patientFolders.length} thư mục bệnh nhân',
                    style: const TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                ),
              ),

            if (_isLoading)
              const Expanded(child: Center(child: CircularProgressIndicator(color: Color(0xFF00E5FF))))
            else if (_patientFolders.isEmpty)
              const Expanded(
                child: Center(
                  child: Text('Không tìm thấy thư mục bệnh nhân nào', style: TextStyle(color: Colors.white70, fontSize: 16)),
                ),
              )
            else
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _patientFolders.length,
                  itemBuilder: (context, index) {
                    final patient = _patientFolders[index];
                    final scans = patient['scans'] as List;
                    final folderName = patient['folder_name'];
                    final distinctDates = scans.map((s) => s['scan_date']).toSet();
                    final folderCount = distinctDates.length;

                    return _buildCard(
                      margin: const EdgeInsets.only(bottom: 12),
                      onTap: () {
                        debugPrint('[PatientListScreen] Opening Patient Folder: $folderName');
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => PatientDateFoldersScreen(
                              status: widget.status,
                              statusTitle: widget.statusTitle,
                              patientData: patient,
                              scans: scans,
                            ),
                          ),
                        );
                      },
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF00E5FF).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.folder_shared_rounded, color: Color(0xFF00E5FF), size: 28),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  folderName,
                                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    const Icon(Icons.folder_outlined, size: 14, color: Colors.white70),
                                    const SizedBox(width: 5),
                                    Text(
                                      'Số lượng thư mục: $folderCount',
                                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right, color: Colors.white54),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// =========================================================================
// LEVEL 3: PATIENT DETAILS CARD + DATE FOLDERS SCREEN
// =========================================================================
class PatientDateFoldersScreen extends StatefulWidget {
  final String status;
  final String statusTitle;
  final Map<String, dynamic> patientData;
  final List<dynamic> scans;

  const PatientDateFoldersScreen({
    super.key,
    required this.status,
    required this.statusTitle,
    required this.patientData,
    required this.scans,
  });

  @override
  State<PatientDateFoldersScreen> createState() => _PatientDateFoldersScreenState();
}

class _PatientDateFoldersScreenState extends State<PatientDateFoldersScreen> {
  bool _isExpanded = false;

  String _formatDisplayDate(String rawDate) {
    try {
      final DateTime parsed = DateTime.parse(rawDate);
      return DateFormat('dd/MM/yyyy').format(parsed);
    } catch (_) {
      return rawDate;
    }
  }

  @override
  Widget build(BuildContext context) {
    final String folderTitle = widget.patientData['folder_name'] ?? 'Bệnh Nhân';

    // Group scans by scan_date
    final Map<String, List<dynamic>> groupedDates = {};
    for (var item in widget.scans) {
      final dateStr = item['scan_date'] ?? 'unknown_date';
      if (!groupedDates.containsKey(dateStr)) {
        groupedDates[dateStr] = [];
      }
      groupedDates[dateStr]!.add(item);
    }

    final List<Map<String, dynamic>> dateFolders = [];
    groupedDates.forEach((dateKey, scanItems) {
      dateFolders.add({
        'scan_date': dateKey,
        'formatted_date': _formatDisplayDate(dateKey),
        'items': scanItems,
      });
    });

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(folderTitle, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: _buildGradientBackground(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. THÔNG TIN BỆNH NHÂN (EXPANDABLE PATIENT INFO CARD)
              _buildPatientInfoCard(context),

              const SizedBox(height: 20),
              const Text(
                'Thư Mục Ngày Khám',
                style: TextStyle(color: Color(0xFF00E5FF), fontSize: 16, fontWeight: FontWeight.bold, letterSpacing: 0.5),
              ),
              const SizedBox(height: 12),

              // 2. DANH SÁCH THƯ MỤC THỜI GIAN
              if (dateFolders.isEmpty)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(20.0),
                    child: Text('Chưa có thư mục ngày khám nào', style: TextStyle(color: Colors.white54)),
                  ),
                )
              else
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: dateFolders.length,
                  itemBuilder: (context, index) {
                    final folder = dateFolders[index];
                    final scanItems = folder['items'] as List;
                    final int totalFiles = scanItems.length * 2; // Mỗi lần quét gồm 2 ảnh (Ảnh gốc + Ảnh ROI)

                    return _buildCard(
                      margin: const EdgeInsets.only(bottom: 12),
                      onTap: () {
                        debugPrint('[Level 3] Opening Date Folder: ${folder['formatted_date']} (${scanItems.length} scans, $totalFiles files)');
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => ImageGridScreen(
                              dateTitle: folder['formatted_date'],
                              scanItems: scanItems,
                            ),
                          ),
                        );
                      },
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.amber.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.folder_open_rounded, color: Colors.amber, size: 26),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  folder['formatted_date'],
                                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    const Icon(Icons.insert_drive_file_outlined, size: 14, color: Colors.white70),
                                    const SizedBox(width: 5),
                                    Text(
                                      '$totalFiles file',
                                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right, color: Colors.white54),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPatientInfoCard(BuildContext context) {
    final currentDoctorName = (AuthService.currentUser?['name'] ?? '').toString().trim();
    final docName = (widget.patientData['doctor_name'] ?? '').toString().trim();
    final String doctorDisplayName = (docName.isNotEmpty && !docName.contains('@'))
        ? docName
        : (currentDoctorName.isNotEmpty ? currentDoctorName : 'Bác sĩ');

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF00E5FF).withValues(alpha: 0.08),
            blurRadius: 15,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const CircleAvatar(
                radius: 24,
                backgroundColor: Color(0xFF00E5FF),
                child: Icon(Icons.person, color: Colors.black, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.patientData['name'] ?? 'Bệnh nhân',
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Giới tính: ${widget.patientData['gender'] ?? 'Chưa rõ'}',
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ],
                ),
              ),
              InkWell(
                onTap: () {
                  setState(() {
                    _isExpanded = !_isExpanded;
                  });
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF00E5FF).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _isExpanded ? 'Thu gọn' : 'Xem chi tiết',
                        style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                        color: const Color(0xFF00E5FF),
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (_isExpanded) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(color: Colors.white12, height: 1),
            ),
            // Metric rows
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildInfoMetric(Icons.phone_outlined, 'SĐT', widget.patientData['phone'] ?? '--'),
                _buildInfoMetric(Icons.height, 'Chiều cao', '${widget.patientData['height'] ?? '--'} cm'),
                _buildInfoMetric(Icons.monitor_weight_outlined, 'Cân nặng', '${widget.patientData['weight'] ?? '--'} kg'),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.medical_information_outlined, size: 16, color: Colors.white54),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Bác sĩ phụ trách: $doctorDisplayName',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInfoMetric(IconData icon, String label, String value) {
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: const Color(0xFF00E5FF)),
            const SizedBox(width: 4),
            Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
          ],
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(color: Colors.white54, fontSize: 11)),
      ],
    );
  }
}

// =========================================================================
// LEVEL 4: DYNAMIC IMAGE GRID SCREEN (Tự tạo thẻ hiển thị theo động số lượng ảnh)
// =========================================================================
class ImageGridScreen extends StatelessWidget {
  final String dateTitle;
  final List<dynamic> scanItems;

  const ImageGridScreen({
    super.key,
    required this.dateTitle,
    required this.scanItems,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text('Ảnh Khám Ngày $dateTitle', style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: _buildGradientBackground(
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: scanItems.length,
          itemBuilder: (context, index) {
            final scan = scanItems[index];
            final firestoreDocId = scan['firestore_doc_id'] ?? '';
            final eyeSide = scan['eye_side'] ?? 'Trai';
            final createdAt = scan['created_at'] ?? '';

            return _buildDynamicScanGroupCard(
              context: context,
              firestoreDocId: firestoreDocId,
              eyeSide: eyeSide,
              createdAt: createdAt,
            );
          },
        ),
      ),
    );
  }

  Widget _buildDynamicScanGroupCard({
    required BuildContext context,
    required String firestoreDocId,
    required String eyeSide,
    required String createdAt,
  }) {
    debugPrint('[ImageGridScreen] Reading Firestore doc: $firestoreDocId');

    return FutureBuilder<DocumentSnapshot>(
      future: FirebaseFirestore.instance.collection('iris_images').doc(firestoreDocId).get(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(30),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Center(child: CircularProgressIndicator(color: Color(0xFF00E5FF))),
          );
        }

        if (!snapshot.hasData || !snapshot.data!.exists) {
          return _buildCard(
            margin: const EdgeInsets.only(bottom: 16),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: Colors.amber),
                    SizedBox(width: 8),
                    Text('Dữ liệu ảnh chưa sẵn sàng', style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.bold)),
                  ],
                ),
                SizedBox(height: 4),
                Text('Ảnh không khả dụng hoặc chưa được tải xong.', style: TextStyle(color: Colors.white54, fontSize: 11)),
              ],
            ),
          );
        }

        final data = snapshot.data!.data() as Map<String, dynamic>;
        
        // Dynamic Extraction: Tự động trích xuất danh sách tất cả các ảnh khả dụng trong Document Firestore
        final List<GalleryImageItem> dynamicImages = [];

        final String originalBase64 = data['original_image_base64'] ?? '';
        if (originalBase64.isNotEmpty) {
          dynamicImages.add(
            GalleryImageItem(
              title: 'Ảnh Mắt Gốc',
              base64Str: originalBase64,
              eyeSide: eyeSide,
              createdAt: createdAt,
            ),
          );
        }

        final String roiBase64 = data['roi_image_base64'] ?? '';
        if (roiBase64.isNotEmpty) {
          dynamicImages.add(
            GalleryImageItem(
              title: 'Ảnh Cắt ROI',
              base64Str: roiBase64,
              eyeSide: eyeSide,
              createdAt: createdAt,
            ),
          );
        }

        if (dynamicImages.isEmpty) {
          return _buildCard(
            margin: const EdgeInsets.only(bottom: 16),
            child: const Text('Document Firestore rỗng, không chứa dữ liệu ảnh Base64.', style: TextStyle(color: Colors.white54, fontSize: 11)),
          );
        }

        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header lượt quét (Đã bỏ DocID)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Mắt $eyeSide • $createdAt',
                    style: const TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${dynamicImages.length} ảnh',
                      style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // DYNAMIC GRID
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 0.95,
                ),
                itemCount: dynamicImages.length,
                itemBuilder: (context, imgIndex) {
                  final imgItem = dynamicImages[imgIndex];
                  return _buildDynamicImageTile(
                    context: context,
                    imgItem: imgItem,
                    allImages: dynamicImages,
                    initialIndex: imgIndex,
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDynamicImageTile({
    required BuildContext context,
    required GalleryImageItem imgItem,
    required List<GalleryImageItem> allImages,
    required int initialIndex,
  }) {
    Uint8List? imageBytes;
    try {
      if (imgItem.base64Str.isNotEmpty) {
        imageBytes = base64Decode(imgItem.base64Str);
      }
    } catch (e) {
      debugPrint('[ImageGridScreen] Decode error: $e');
    }

    return GestureDetector(
      onTap: () {
        debugPrint('[ImageGridScreen] Opening FullScreen gallery viewer at index $initialIndex');
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => FullScreenGalleryViewer(
              galleryItems: allImages,
              initialIndex: initialIndex,
            ),
          ),
        );
      },
      child: Container(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Frame hiển thị ảnh
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                child: imageBytes != null
                    ? Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.memory(imageBytes, fit: BoxFit.cover),
                          Positioned(
                            right: 6,
                            bottom: 6,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.6),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.zoom_in, color: Color(0xFF00E5FF), size: 16),
                            ),
                          ),
                        ],
                      )
                    : const Center(child: Icon(Icons.image_not_supported, color: Colors.white38)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Center(
                child: Text(
                  imgItem.title,
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =========================================================================
// DATA MODEL FOR GALLERY VIEWER
// =========================================================================
class GalleryImageItem {
  final String title;
  final String base64Str;
  final String eyeSide;
  final String createdAt;

  GalleryImageItem({
    required this.title,
    required this.base64Str,
    required this.eyeSide,
    required this.createdAt,
  });
}

// =========================================================================
// FULLSCREEN IMAGE GALLERY VIEWER (Swipe left/right, zoom & pan)
// =========================================================================
class FullScreenGalleryViewer extends StatefulWidget {
  final List<GalleryImageItem> galleryItems;
  final int initialIndex;

  const FullScreenGalleryViewer({
    super.key,
    required this.galleryItems,
    required this.initialIndex,
  });

  @override
  State<FullScreenGalleryViewer> createState() => _FullScreenGalleryViewerState();
}

class _FullScreenGalleryViewerState extends State<FullScreenGalleryViewer> {
  late PageController _pageController;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentItem = widget.galleryItems[_currentIndex];

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(
          '${currentItem.title} (${_currentIndex + 1}/${widget.galleryItems.length})',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.black.withValues(alpha: 0.8),
        elevation: 0,
      ),
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _pageController,
              itemCount: widget.galleryItems.length,
              onPageChanged: (index) {
                setState(() {
                  _currentIndex = index;
                });
              },
              itemBuilder: (context, index) {
                final item = widget.galleryItems[index];
                Uint8List? imageBytes;
                try {
                  if (item.base64Str.isNotEmpty) {
                    imageBytes = base64Decode(item.base64Str);
                  }
                } catch (e) {
                  debugPrint('[FullScreenGalleryViewer] Decode error: $e');
                }

                if (imageBytes == null) {
                  return const Center(
                    child: Icon(Icons.broken_image, color: Colors.white38, size: 64),
                  );
                }

                return InteractiveViewer(
                  panEnabled: true,
                  minScale: 0.5,
                  maxScale: 5.0,
                  child: Center(
                    child: Image.memory(imageBytes, fit: BoxFit.contain),
                  ),
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            color: const Color(0xFF141E30),
            child: SafeArea(
              top: false,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${currentItem.title} - Mắt ${currentItem.eyeSide}',
                          style: const TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        if (currentItem.createdAt.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Thời gian quét: ${currentItem.createdAt}',
                            style: const TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(
                          Icons.arrow_back_ios_rounded,
                          color: _currentIndex > 0 ? const Color(0xFF00E5FF) : Colors.white24,
                          size: 20,
                        ),
                        onPressed: _currentIndex > 0
                            ? () {
                                _pageController.previousPage(
                                  duration: const Duration(milliseconds: 300),
                                  curve: Curves.easeInOut,
                                );
                              }
                            : null,
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.arrow_forward_ios_rounded,
                          color: _currentIndex < widget.galleryItems.length - 1 ? const Color(0xFF00E5FF) : Colors.white24,
                          size: 20,
                        ),
                        onPressed: _currentIndex < widget.galleryItems.length - 1
                            ? () {
                                _pageController.nextPage(
                                  duration: const Duration(milliseconds: 300),
                                  curve: Curves.easeInOut,
                                );
                              }
                            : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
