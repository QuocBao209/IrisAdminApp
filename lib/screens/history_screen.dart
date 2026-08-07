import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:intl/intl.dart';

enum ImageSortOption {
  dateDesc,
  dateAsc,
  nameAsc,
  nameDesc,
  sizeDesc,
  sizeAsc,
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

Future<bool> saveImageToGallery(File file) async {
  try {
    final fileName = file.path.split(Platform.pathSeparator).last;
    
    // 1. Try MethodChannel invoke if native plugin exists
    try {
      const deviceChannel = MethodChannel('com.iritech.irisaegis/device');
      final result = await deviceChannel.invokeMethod<String>('saveToDownloads', {
        'path': file.path,
        'fileName': fileName,
      });
      if (result != null) return true;
    } catch (_) {}

    // 2. Direct copy to public Downloads / Pictures directory
    if (Platform.isAndroid) {
      final downloadDir = Directory('/storage/emulated/0/Download');
      if (await downloadDir.exists()) {
        final targetPath = '${downloadDir.path}/$fileName';
        await file.copy(targetPath);
        return true;
      }
      final picturesDir = Directory('/storage/emulated/0/Pictures');
      if (await picturesDir.exists()) {
        final targetPath = '${picturesDir.path}/$fileName';
        await file.copy(targetPath);
        return true;
      }
    }
  } catch (e) {
    debugPrint('Error saving to gallery: $e');
  }
  return false;
}

class PatientInfo {
  final Directory dir;
  final String folderName;
  final String name;
  final String phone;
  final String email;
  final String gender;
  final String height;
  final String weight;
  final String category; // 'negative', 'positive', or 'unknown'
  final List<File> files;

  PatientInfo({
    required this.dir,
    required this.folderName,
    required this.name,
    required this.phone,
    this.email = '',
    this.gender = '',
    this.height = '',
    this.weight = '',
    required this.category,
    required this.files,
  });
}

// Common glassmorphic card widget
Widget _buildCard({required Widget child, EdgeInsetsGeometry? margin}) {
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
    child: child,
  );
}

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

// ==========================================
// LEVEL 1: ROOT CATEGORIES (Negative, Positive, Unknown)
// ==========================================
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<PatientInfo> _negativePatients = [];
  List<PatientInfo> _positivePatients = [];
  List<PatientInfo> _unknownPatients = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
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

      if (docDir != null) {
        String targetDirPath = '${docDir.path}/iris_data';
        Directory targetDir = Directory(targetDirPath);

        if (await targetDir.exists()) {
          List<FileSystemEntity> entities = targetDir.listSync();

          List<PatientInfo> loadedNegative = [];
          List<PatientInfo> loadedPositive = [];
          List<PatientInfo> loadedUnknown = [];

          for (var entity in entities) {
            if (entity is Directory) {
              String catName = entity.path.split(Platform.pathSeparator).last.toLowerCase();

              if (catName == 'negative' || catName == 'positive' || catName == 'unknown') {
                List<FileSystemEntity> patientDirs = entity.listSync();
                for (var pDir in patientDirs.whereType<Directory>()) {
                  PatientInfo patient = _parsePatientDirectory(pDir, category: catName);
                  if (catName == 'negative') loadedNegative.add(patient);
                  if (catName == 'positive') loadedPositive.add(patient);
                  if (catName == 'unknown') loadedUnknown.add(patient);
                }
              } else {
                // Fallback for legacy patient folders directly under iris_data
                PatientInfo patient = _parsePatientDirectory(entity, category: 'unknown');
                loadedUnknown.add(patient);
              }
            }
          }

          _negativePatients = loadedNegative;
          _positivePatients = loadedPositive;
          _unknownPatients = loadedUnknown;
        }
      }
    } catch (e) {
      debugPrint('Error loading history: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  PatientInfo _parsePatientDirectory(Directory dir, {required String category}) {
    String folderName = dir.path.split(Platform.pathSeparator).last;
    String name = folderName;
    String phone = '';
    String email = '';
    String gender = '';
    String height = '';
    String weight = '';

    // Try reading offline metadata patient_info.json
    try {
      File jsonFile = File('${dir.path}/patient_info.json');
      if (jsonFile.existsSync()) {
        String jsonStr = jsonFile.readAsStringSync();
        Map<String, dynamic> data = jsonDecode(jsonStr);
        if (data['name'] != null && data['name'].toString().isNotEmpty) {
          name = data['name'].toString();
        }
        phone = data['phone']?.toString() ?? '';
        email = data['email']?.toString() ?? '';
        gender = data['gender']?.toString() ?? '';
        height = data['height']?.toString() ?? '';
        weight = data['weight']?.toString() ?? '';
      }
    } catch (e) {
      debugPrint('Error reading patient_info.json: $e');
    }

    List<File> files = dir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.jpg') || f.path.endsWith('.png'))
        .toList();

    return PatientInfo(
      dir: dir,
      folderName: folderName,
      name: name,
      phone: phone,
      email: email,
      gender: gender,
      height: height,
      weight: weight,
      category: category,
      files: files,
    );
  }

  @override
  Widget build(BuildContext context) {
    int negativeImageCount = _negativePatients.fold(0, (sum, p) => sum + p.files.length);
    int positiveImageCount = _positivePatients.fold(0, (sum, p) => sum + p.files.length);
    int unknownImageCount = _unknownPatients.fold(0, (sum, p) => sum + p.files.length);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Phân Loại Lịch Sử', style: TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
      ),
      body: _buildGradientBackground(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator(color: Color(0xFF00E5FF)))
            : ListView(
                padding: const EdgeInsets.all(16.0),
                children: [
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16.0, top: 8.0),
                    child: Text(
                      'Thư mục kết quả chính',
                      style: TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w500),
                    ),
                  ),

                  // 1. Negative Folder
                  _buildCategoryCard(
                    context: context,
                    title: 'Negative (Âm tính)',
                    subtitle: 'Thư mục bệnh nhân kết quả bình thường',
                    icon: Icons.folder_rounded,
                    iconColor: Colors.greenAccent,
                    patients: _negativePatients,
                    imageCount: negativeImageCount,
                    categoryKey: 'negative',
                  ),

                  const SizedBox(height: 16),

                  // 2. Positive Folder
                  _buildCategoryCard(
                    context: context,
                    title: 'Positive (Dương tính)',
                    subtitle: 'Thư mục bệnh nhân kết quả bất thường',
                    icon: Icons.folder_rounded,
                    iconColor: Colors.redAccent,
                    patients: _positivePatients,
                    imageCount: positiveImageCount,
                    categoryKey: 'positive',
                  ),

                  const SizedBox(height: 16),

                  // 3. Unknown Folder
                  _buildCategoryCard(
                    context: context,
                    title: 'Unknown (Chưa phân loại)',
                    subtitle: 'Thư mục bệnh nhân chưa xác định',
                    icon: Icons.folder_rounded,
                    iconColor: Colors.amberAccent,
                    patients: _unknownPatients,
                    imageCount: unknownImageCount,
                    categoryKey: 'unknown',
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildCategoryCard({
    required BuildContext context,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required List<PatientInfo> patients,
    required int imageCount,
    required String categoryKey,
  }) {
    return _buildCard(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        leading: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: iconColor, size: 30),
        ),
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: Colors.white),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Text(subtitle, style: const TextStyle(color: Colors.white54, fontSize: 12)),
            const SizedBox(height: 8),
            Row(
              children: [
                _buildChip(label: '${patients.length} Bệnh nhân', color: Colors.cyan),
                const SizedBox(width: 8),
                _buildChip(label: '$imageCount Ảnh', color: Colors.purpleAccent),
              ],
            ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right, color: Colors.white70),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => PatientListScreen(
                categoryTitle: title,
                categoryKey: categoryKey,
                patients: patients,
              ),
            ),
          );
          setState(() {});
        },
      ),
    );
  }

  Widget _buildChip({required String label, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4), width: 0.8),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }
}

// ==========================================
// LEVEL 2: PATIENT LIST SCREEN (Tên bệnh nhân)
// ==========================================
class PatientListScreen extends StatefulWidget {
  final String categoryTitle;
  final String categoryKey;
  final List<PatientInfo> patients;

  const PatientListScreen({
    super.key,
    required this.categoryTitle,
    required this.categoryKey,
    required this.patients,
  });

  @override
  State<PatientListScreen> createState() => _PatientListScreenState();
}

class _PatientListScreenState extends State<PatientListScreen> {
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _confirmAndDeletePatientDirectory(PatientInfo patient) async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF203A43),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Xóa Thư Mục Bệnh Nhân', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: Text(
          'Bạn có chắc chắn muốn xóa toàn bộ thư mục của bệnh nhân "${patient.name}" (${patient.files.length} tệp ảnh) khỏi thiết bị?',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa Tất Cả', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        if (await patient.dir.exists()) {
          await patient.dir.delete(recursive: true);
        }
        setState(() {
          widget.patients.remove(patient);
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Đã xóa thư mục bệnh nhân "${patient.name}"!'),
              backgroundColor: Colors.orange,
              duration: const Duration(seconds: 3),
            ),
          );
        }
      } catch (e) {
        debugPrint('Error deleting patient directory: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final filteredPatients = widget.patients.where((p) {
      final q = removeDiacritics(_searchQuery);
      final pName = removeDiacritics(p.name);
      final pPhone = removeDiacritics(p.phone);
      final pFolder = removeDiacritics(p.folderName);
      return pName.contains(q) || pPhone.contains(q) || pFolder.contains(q);
    }).toList();

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(widget.categoryTitle, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: _buildGradientBackground(
        child: Column(
          children: [
            // Search box with diacritics normalization
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
                ),
                child: TextField(
                  controller: _searchController,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: 'Tìm kiếm tên bệnh nhân...',
                    hintStyle: const TextStyle(color: Colors.white38),
                    prefixIcon: const Icon(Icons.search, color: Colors.white54),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, color: Colors.white54),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onChanged: (val) => setState(() => _searchQuery = val),
                ),
              ),
            ),

            // Patient Count Info
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: Row(
                children: [
                  Text(
                    'Danh sách ${filteredPatients.length} bệnh nhân',
                    style: const TextStyle(color: Colors.white60, fontSize: 13),
                  ),
                ],
              ),
            ),

            // Patient List
            Expanded(
              child: filteredPatients.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.person_search, size: 60, color: Colors.white38),
                          const SizedBox(height: 12),
                          Text(
                            _searchQuery.isEmpty ? 'Không có bệnh nhân trong mục này' : 'Không tìm thấy kết quả phù hợp',
                            style: const TextStyle(color: Colors.white54),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: filteredPatients.length,
                      itemBuilder: (context, index) {
                        final patient = filteredPatients[index];
                        String initial = patient.name.isNotEmpty ? patient.name[0].toUpperCase() : '?';
                        int imageCount = patient.files.length;

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12.0),
                          child: _buildCard(
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              leading: CircleAvatar(
                                radius: 24,
                                backgroundColor: const Color(0xFF00E5FF).withValues(alpha: 0.2),
                                child: Text(
                                  initial,
                                  style: const TextStyle(
                                    color: Color(0xFF00E5FF),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                  ),
                                ),
                              ),
                              title: Text(
                                patient.name,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white),
                              ),
                              subtitle: Row(
                                children: [
                                  Text(
                                    patient.folderName,
                                    style: const TextStyle(color: Colors.white38, fontSize: 11),
                                  ),
                                  const Spacer(),
                                  const Icon(Icons.photo_library, size: 14, color: Color(0xFF00E5FF)),
                                  const SizedBox(width: 4),
                                  Text(
                                    '$imageCount ảnh',
                                    style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 12, fontWeight: FontWeight.w500),
                                  ),
                                ],
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                                    tooltip: 'Xóa thư mục bệnh nhân',
                                    onPressed: () => _confirmAndDeletePatientDirectory(patient),
                                  ),
                                  const Icon(Icons.chevron_right, color: Colors.white70),
                                ],
                              ),
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => PatientDetailExplorerScreen(
                                      patient: patient,
                                    ),
                                  ),
                                );
                                setState(() {});
                              },
                            ),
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

// ==========================================
// LEVEL 3: PATIENT DETAIL & FLAT FILE EXPLORER
// (Info Card + Flat Image Grid + Search + Sort + Zalo-style Multi/Single Image Save & Delete + Folder Delete)
// ==========================================
class PatientDetailExplorerScreen extends StatefulWidget {
  final PatientInfo patient;

  const PatientDetailExplorerScreen({super.key, required this.patient});

  @override
  State<PatientDetailExplorerScreen> createState() => _PatientDetailExplorerScreenState();
}

class _PatientDetailExplorerScreenState extends State<PatientDetailExplorerScreen> {
  String _fileSearchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  ImageSortOption _sortOption = ImageSortOption.dateDesc;

  // Multi-select state (Zalo style)
  bool _isMultiSelectMode = false;
  final Set<File> _selectedFiles = {};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<File> _getFilteredAndSortedFiles() {
    List<File> result = widget.patient.files.where((file) {
      if (_fileSearchQuery.isEmpty) return true;
      final fileName = file.path.split(Platform.pathSeparator).last;
      final cleanFileName = removeDiacritics(fileName);
      final cleanPath = removeDiacritics(file.path);
      final q = removeDiacritics(_fileSearchQuery);
      return cleanFileName.contains(q) || cleanPath.contains(q);
    }).toList();

    result.sort((a, b) {
      switch (_sortOption) {
        case ImageSortOption.dateDesc:
          return b.lastModifiedSync().compareTo(a.lastModifiedSync());
        case ImageSortOption.dateAsc:
          return a.lastModifiedSync().compareTo(b.lastModifiedSync());
        case ImageSortOption.nameAsc:
          return a.path.compareTo(b.path);
        case ImageSortOption.nameDesc:
          return b.path.compareTo(a.path);
        case ImageSortOption.sizeDesc:
          return b.lengthSync().compareTo(a.lengthSync());
        case ImageSortOption.sizeAsc:
          return a.lengthSync().compareTo(b.lengthSync());
      }
    });

    return result;
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _getSortLabel(ImageSortOption option) {
    switch (option) {
      case ImageSortOption.dateDesc:
        return 'Ngày: Mới nhất';
      case ImageSortOption.dateAsc:
        return 'Ngày: Cũ nhất';
      case ImageSortOption.nameAsc:
        return 'Tên: A ➔ Z';
      case ImageSortOption.nameDesc:
        return 'Tên: Z ➔ A';
      case ImageSortOption.sizeDesc:
        return 'Dung lượng: Giảm dần';
      case ImageSortOption.sizeAsc:
        return 'Dung lượng: Tăng dần';
    }
  }

  void _toggleSelectFile(File file) {
    setState(() {
      if (_selectedFiles.contains(file)) {
        _selectedFiles.remove(file);
        if (_selectedFiles.isEmpty) {
          _isMultiSelectMode = false;
        }
      } else {
        _selectedFiles.add(file);
        _isMultiSelectMode = true;
      }
    });
  }

  void _selectAllFiles(List<File> currentFiles) {
    setState(() {
      if (_selectedFiles.length == currentFiles.length) {
        _selectedFiles.clear();
        _isMultiSelectMode = false;
      } else {
        _selectedFiles.addAll(currentFiles);
        _isMultiSelectMode = true;
      }
    });
  }

  Future<void> _saveSelectedFilesToGallery() async {
    if (_selectedFiles.isEmpty) return;
    int successCount = 0;
    for (var file in _selectedFiles) {
      bool ok = await saveImageToGallery(file);
      if (ok) successCount++;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã lưu $successCount ảnh vào thư viện thiết bị!'),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 3),
        ),
      );
      setState(() {
        _selectedFiles.clear();
        _isMultiSelectMode = false;
      });
    }
  }

  Future<void> _deleteSelectedFiles() async {
    if (_selectedFiles.isEmpty) return;
    final int count = _selectedFiles.length;
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF203A43),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Xác Nhận Xóa', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: Text('Bạn có chắc chắn muốn xóa $count tệp ảnh đã chọn khỏi máy?', style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      for (var file in _selectedFiles.toList()) {
        try {
          if (await file.exists()) {
            await file.delete();
          }
          widget.patient.files.remove(file);
        } catch (e) {
          debugPrint('Error deleting file: $e');
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Đã xóa $count tệp ảnh!'),
            backgroundColor: Colors.orange,
            duration: const Duration(seconds: 2),
          ),
        );
        setState(() {
          _selectedFiles.clear();
          _isMultiSelectMode = false;
        });
      }
    }
  }

  Future<bool> _confirmAndDeleteFolder() async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF203A43),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Xóa Thư Mục Bệnh Nhân', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: Text(
          'Bạn có chắc chắn muốn xóa toàn bộ thư mục của bệnh nhân "${widget.patient.name}" (${widget.patient.files.length} tệp ảnh) khỏi thiết bị?',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa Tất Cả', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        if (await widget.patient.dir.exists()) {
          await widget.patient.dir.delete(recursive: true);
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Đã xóa toàn bộ thư mục bệnh nhân "${widget.patient.name}"!'),
              backgroundColor: Colors.orange,
              duration: const Duration(seconds: 3),
            ),
          );
        }
        return true;
      } catch (e) {
        debugPrint('Error deleting patient directory: $e');
      }
    }
    return false;
  }

  Future<void> _confirmAndDeleteSingleFile(File file) async {
    final fileName = file.path.split(Platform.pathSeparator).last;
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF203A43),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Xác Nhận Xóa Ảnh', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: Text('Bạn có chắc chắn muốn xóa tệp ảnh "$fileName" khỏi thiết bị?', style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        if (await file.exists()) {
          await file.delete();
        }
        setState(() {
          widget.patient.files.remove(file);
          _selectedFiles.remove(file);
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Đã xóa tệp ảnh!'),
              backgroundColor: Colors.orange,
              duration: Duration(seconds: 2),
            ),
          );
        }
      } catch (e) {
        debugPrint('Error deleting file: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final files = _getFilteredAndSortedFiles();
    final p = widget.patient;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(
          _isMultiSelectMode ? 'Đã chọn ${_selectedFiles.length} ảnh' : p.name,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          if (!_isMultiSelectMode)
            IconButton(
              icon: const Icon(Icons.delete_forever, color: Colors.redAccent),
              tooltip: 'Xóa toàn bộ thư mục bệnh nhân',
              onPressed: () async {
                final nav = Navigator.of(context);
                bool deleted = await _confirmAndDeleteFolder();
                if (deleted && mounted) {
                  nav.pop();
                }
              },
            ),
          if (_isMultiSelectMode) ...[
            TextButton(
              onPressed: () => _selectAllFiles(files),
              child: Text(
                _selectedFiles.length == files.length ? 'Bỏ chọn tất cả' : 'Chọn tất cả',
                style: const TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, color: Colors.white70),
              onPressed: () {
                setState(() {
                  _selectedFiles.clear();
                  _isMultiSelectMode = false;
                });
              },
            ),
          ],
        ],
      ),
      body: _buildGradientBackground(
        child: Column(
          children: [
            // 1. PATIENT INFO HEADER CARD (WITH OFFLINE METADATA)
            if (!_isMultiSelectMode)
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: _buildCard(
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 28,
                              backgroundColor: const Color(0xFF00E5FF).withValues(alpha: 0.2),
                              child: const Icon(Icons.person, size: 32, color: Color(0xFF00E5FF)),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    p.name,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      const Icon(Icons.folder, size: 14, color: Colors.white54),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: Text(
                                          p.folderName,
                                          style: const TextStyle(fontSize: 12, color: Colors.white70),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF00E5FF).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.3)),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    '${p.files.length}',
                                    style: const TextStyle(
                                      color: Color(0xFF00E5FF),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const Text('tệp ảnh', style: TextStyle(color: Colors.white70, fontSize: 10)),
                                ],
                              ),
                            ),
                          ],
                        ),

                        // Health info chips (Gender, Height, Weight) if present
                        if (p.gender.isNotEmpty || p.height.isNotEmpty || p.weight.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          const Divider(color: Colors.white12, height: 1),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              if (p.gender.isNotEmpty)
                                _buildMetricChip(icon: Icons.wc, label: 'Giới tính', value: p.gender),
                              if (p.height.isNotEmpty)
                                _buildMetricChip(icon: Icons.height, label: 'Chiều cao', value: '${p.height} cm'),
                              if (p.weight.isNotEmpty)
                                _buildMetricChip(icon: Icons.scale, label: 'Cân nặng', value: '${p.weight} kg'),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

            // 2. SEARCH & SORT TOOLBAR (DOCUMENT MANAGER STYLE)
            if (!_isMultiSelectMode)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0),
                child: Row(
                  children: [
                    // Search Bar
                    Expanded(
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
                        ),
                        child: TextField(
                          controller: _searchController,
                          style: const TextStyle(color: Colors.white, fontSize: 13),
                          decoration: InputDecoration(
                            hintText: 'Tìm ảnh (VD: trai, phai, lung)...',
                            hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
                            prefixIcon: const Icon(Icons.search, color: Colors.white54, size: 20),
                            suffixIcon: _fileSearchQuery.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, color: Colors.white54, size: 18),
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _fileSearchQuery = '');
                                    },
                                  )
                                : null,
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(vertical: 10),
                          ),
                          onChanged: (val) => setState(() => _fileSearchQuery = val),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Sort Menu Dropdown
                    PopupMenuButton<ImageSortOption>(
                      icon: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF00E5FF).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.3)),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.sort_rounded, color: Color(0xFF00E5FF), size: 20),
                            SizedBox(width: 4),
                            Icon(Icons.arrow_drop_down, color: Color(0xFF00E5FF), size: 18),
                          ],
                        ),
                      ),
                      color: const Color(0xFF203A43),
                      onSelected: (ImageSortOption option) {
                        setState(() => _sortOption = option);
                      },
                      itemBuilder: (context) => ImageSortOption.values.map((option) {
                        final isSelected = option == _sortOption;
                        return PopupMenuItem<ImageSortOption>(
                          value: option,
                          child: Row(
                            children: [
                              Icon(
                                isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                                color: isSelected ? const Color(0xFF00E5FF) : Colors.white54,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _getSortLabel(option),
                                style: TextStyle(
                                  color: isSelected ? const Color(0xFF00E5FF) : Colors.white,
                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 8),

            // Active sort & selection indicator (SAFE EXPANDED NO OVERFLOW)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Sắp xếp: ${_getSortLabel(_sortOption)}',
                    style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 11),
                  ),
                ],
              ),
            ),

            // 3. FLAT IMAGE GRID (With Zalo-style Multi-select & Action Overlays)
            Expanded(
              child: files.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.image_not_supported, size: 60, color: Colors.white38),
                          const SizedBox(height: 12),
                          Text(
                            _fileSearchQuery.isEmpty ? 'Không có tệp ảnh nào' : 'Không tìm thấy ảnh phù hợp',
                            style: const TextStyle(color: Colors.white54),
                          ),
                        ],
                      ),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.all(16),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        childAspectRatio: 0.75,
                      ),
                      itemCount: files.length,
                      itemBuilder: (context, index) {
                        final file = files[index];
                        final path = file.path;
                        final fileName = path.split(Platform.pathSeparator).last;
                        final fileSizeStr = _formatFileSize(file.lengthSync());
                        final isSelected = _selectedFiles.contains(file);

                        // Detect ROI vs Original
                        bool isRoi = path.contains('roi_');
                        String roiTag = 'Gốc';
                        if (isRoi) {
                          for (var tag in ['lung', 'liver', 'stomach', 'heart', 'kidney', 'brain', 'intestine']) {
                            if (path.contains(tag)) {
                              roiTag = 'ROI: $tag';
                              break;
                            }
                          }
                        }

                        // Category status badge
                        Color statusColor = widget.patient.category == 'positive'
                            ? Colors.redAccent
                            : widget.patient.category == 'negative'
                                ? Colors.greenAccent
                                : Colors.amberAccent;
                        String statusText = widget.patient.category == 'positive'
                            ? 'Positive'
                            : widget.patient.category == 'negative'
                                ? 'Negative'
                                : 'Unknown';

                        return GestureDetector(
                          onLongPress: () => _toggleSelectFile(file),
                          onTap: () {
                            if (_isMultiSelectMode) {
                              _toggleSelectFile(file);
                            } else {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => FullScreenImageScreen(
                                    imageFile: file,
                                    onDelete: () => _confirmAndDeleteSingleFile(file),
                                  ),
                                ),
                              );
                            }
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: isSelected
                                  ? Border.all(color: const Color(0xFF00E5FF), width: 3)
                                  : null,
                            ),
                            child: _buildCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // Thumbnail + Badges + Selection Checkbox + Quick Actions
                                  Expanded(
                                    child: Stack(
                                      children: [
                                        Positioned.fill(
                                          child: ClipRRect(
                                            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                                            child: Image.file(file, fit: BoxFit.cover),
                                          ),
                                        ),

                                        // Checkbox in Multi-select Mode
                                        if (_isMultiSelectMode)
                                          Positioned(
                                            top: 6,
                                            right: 6,
                                            child: Container(
                                              decoration: BoxDecoration(
                                                color: isSelected ? const Color(0xFF00E5FF) : Colors.black54,
                                                shape: BoxShape.circle,
                                              ),
                                              child: Icon(
                                                isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                                                color: isSelected ? Colors.black : Colors.white,
                                                size: 22,
                                              ),
                                            ),
                                          ),

                                        // ROI Tag badge (Top Left)
                                        Positioned(
                                          top: 6,
                                          left: 6,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withValues(alpha: 0.7),
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              roiTag,
                                              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                        ),

                                        // Status badge (Top Right if not in multi-select mode)
                                        if (!_isMultiSelectMode)
                                          Positioned(
                                            top: 6,
                                            right: 6,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: statusColor.withValues(alpha: 0.85),
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                statusText,
                                                style: const TextStyle(color: Colors.black, fontSize: 9, fontWeight: FontWeight.bold),
                                              ),
                                            ),
                                          ),

                                        // Quick Save & Delete Action Icons (Bottom of thumbnail when not in multi-select)
                                        if (!_isMultiSelectMode)
                                          Positioned(
                                            bottom: 6,
                                            right: 6,
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                // Save single image icon
                                                GestureDetector(
                                                  onTap: () async {
                                                    bool ok = await saveImageToGallery(file);
                                                    if (context.mounted) {
                                                      ScaffoldMessenger.of(context).showSnackBar(
                                                        SnackBar(
                                                          content: Text(ok
                                                              ? 'Đã lưu ảnh vào thư viện thiết bị!'
                                                              : 'Không thể lưu ảnh vào thư viện!'),
                                                          backgroundColor: ok ? Colors.green : Colors.red,
                                                          duration: const Duration(seconds: 2),
                                                        ),
                                                      );
                                                    }
                                                  },
                                                  child: Container(
                                                    padding: const EdgeInsets.all(4),
                                                    decoration: BoxDecoration(
                                                      color: Colors.black.withValues(alpha: 0.6),
                                                      shape: BoxShape.circle,
                                                    ),
                                                    child: const Icon(Icons.download_rounded, color: Color(0xFF00E5FF), size: 18),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),

                                                // Delete icon
                                                GestureDetector(
                                                  onTap: () => _confirmAndDeleteSingleFile(file),
                                                  child: Container(
                                                    padding: const EdgeInsets.all(4),
                                                    decoration: BoxDecoration(
                                                      color: Colors.black.withValues(alpha: 0.6),
                                                      shape: BoxShape.circle,
                                                    ),
                                                    child: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 18),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),

                                  // Image Details (Filename, Size, Date)
                                  Padding(
                                    padding: const EdgeInsets.all(8.0),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          fileName,
                                          style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.w600),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 2),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              fileSizeStr,
                                              style: const TextStyle(fontSize: 10, color: Colors.white54),
                                            ),
                                            Text(
                                              DateFormat('dd/MM/yy').format(file.lastModifiedSync()),
                                              style: const TextStyle(fontSize: 10, color: Colors.white54),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),

            // 4. BOTTOM ACTION BAR IN MULTI-SELECT MODE (ZALO STYLE)
            if (_isMultiSelectMode)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF203A43),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 10, offset: const Offset(0, -2)),
                  ],
                ),
                child: Row(
                  children: [
                    // Save Selected to Gallery Button
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF00E5FF),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.download_rounded, size: 20),
                        label: Text(
                          'Lưu vào thư viện (${_selectedFiles.length})',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        onPressed: _selectedFiles.isEmpty ? null : _saveSelectedFilesToGallery,
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Delete Selected Button
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.redAccent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.delete_forever, size: 20),
                      label: const Text('Xóa', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      onPressed: _selectedFiles.isEmpty ? null : _deleteSelectedFiles,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricChip({required IconData icon, required String label, required String value}) {
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: const Color(0xFF00E5FF)),
            const SizedBox(width: 4),
            Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
          ],
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(color: Colors.white54, fontSize: 10)),
      ],
    );
  }
}

// ==========================================
// FULLSCREEN IMAGE VIEWER WITH SAVE & DELETE ACTIONS
// ==========================================
class FullScreenImageScreen extends StatelessWidget {
  final File imageFile;
  final VoidCallback? onDelete;

  const FullScreenImageScreen({super.key, required this.imageFile, this.onDelete});

  @override
  Widget build(BuildContext context) {
    String fileName = imageFile.path.split(Platform.pathSeparator).last;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black.withValues(alpha: 0.7),
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          fileName,
          style: const TextStyle(fontSize: 14),
        ),
        actions: [
          // Save to Phone Gallery Button
          IconButton(
            icon: const Icon(Icons.download_rounded, color: Color(0xFF00E5FF)),
            tooltip: 'Lưu về thư viện',
            onPressed: () async {
              bool ok = await saveImageToGallery(imageFile);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(ok ? 'Đã lưu ảnh vào thư viện thiết bị!' : 'Không thể lưu ảnh vào thư viện!'),
                    backgroundColor: ok ? Colors.green : Colors.red,
                    duration: const Duration(seconds: 2),
                  ),
                );
              }
            },
          ),
          if (onDelete != null)
            IconButton(
              icon: const Icon(Icons.delete_forever, color: Colors.redAccent),
              tooltip: 'Xóa ảnh',
              onPressed: () {
                Navigator.pop(context);
                onDelete!();
              },
            ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(
          panEnabled: true,
          minScale: 0.5,
          maxScale: 4.0,
          child: Image.file(imageFile),
        ),
      ),
    );
  }
}
