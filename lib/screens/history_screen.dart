import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_animate/flutter_animate.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<Directory> _patientDirs = [];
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
          _patientDirs = entities.whereType<Directory>().toList();
          // Sort by name descending (temporary proxy for newest)
          _patientDirs.sort((a, b) => b.path.compareTo(a.path));
        }
      }
    } catch (e) {
      debugPrint('Lỗi tải lịch sử: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildGlassCard({required Widget child}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Collection History', style: TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: Colors.white,
      ),
      body: Stack(
        children: [
          // Background Gradient
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF0F2027), Color(0xFF203A43), Color(0xFF2C5364)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
          SafeArea(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: Color(0xFF00E5FF)))
                : _patientDirs.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.folder_open, size: 80, color: Colors.white54)
                                .animate().fadeIn(duration: 800.ms).slideY(begin: 0.2, end: 0),
                            const SizedBox(height: 16),
                            const Text('No Data', style: TextStyle(fontSize: 18, color: Colors.white70))
                                .animate().fadeIn(delay: 200.ms),
                          ],
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _patientDirs.length,
                        itemBuilder: (context, index) {
                          String dirName = _patientDirs[index].path.split('/').last;
                          String initial = dirName.isNotEmpty ? dirName[0].toUpperCase() : '?';
                          
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12.0),
                            child: _buildGlassCard(
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                leading: CircleAvatar(
                                  radius: 24,
                                  backgroundColor: const Color(0xFF00E5FF).withValues(alpha: 0.2),
                                  child: Text(
                                    initial,
                                    style: const TextStyle(
                                      color: Color(0xFF00E5FF),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 20,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  dirName,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white),
                                ),
                                subtitle: const Text(
                                  'Tap to view details',
                                  style: TextStyle(color: Colors.white54),
                                ),
                                trailing: const Icon(Icons.chevron_right, color: Colors.white70),
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => PatientDetailScreen(patientDir: _patientDirs[index]),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ).animate().fadeIn(delay: (100 * index).ms).slideX(begin: 0.1, end: 0);
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class PatientDetailScreen extends StatefulWidget {
  final Directory patientDir;

  const PatientDetailScreen({super.key, required this.patientDir});

  @override
  State<PatientDetailScreen> createState() => _PatientDetailScreenState();
}

class _PatientDetailScreenState extends State<PatientDetailScreen> {
  List<File> _images = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadImages();
  }

  Future<void> _loadImages() async {
    try {
      List<File> files = [];
      List<FileSystemEntity> dateDirs = widget.patientDir.listSync();
      for (var dateDir in dateDirs) {
        if (dateDir is Directory) {
          List<FileSystemEntity> imageFiles = dateDir.listSync();
          for (var img in imageFiles) {
            if (img is File && img.path.endsWith('.jpg')) {
              files.add(img);
            }
          }
        }
      }
      setState(() {
        _images = files;
      });
    } catch (e) {
      debugPrint('Error loading details: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildGlassCard({required Widget child}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String title = widget.patientDir.path.split('/').last;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: Colors.white,
      ),
      body: Stack(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF2C5364), Color(0xFF203A43), Color(0xFF0F2027)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
          SafeArea(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: Color(0xFF00E5FF)))
                : _images.isEmpty
                    ? const Center(child: Text('No .jpg image files found', style: TextStyle(color: Colors.white70)))
                    : GridView.builder(
                        padding: const EdgeInsets.all(16),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 16,
                          mainAxisSpacing: 16,
                          childAspectRatio: 0.8,
                        ),
                        itemCount: _images.length,
                        itemBuilder: (context, index) {
                          File imgFile = _images[index];
                          String fileName = imgFile.path.split('/').last;
                          return _buildGlassCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                                    child: Image.file(imgFile, fit: BoxFit.cover),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(8.0),
                                  child: Text(
                                    fileName,
                                    style: const TextStyle(fontSize: 10, color: Colors.white),
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ).animate().fadeIn(delay: (50 * index).ms).scaleXY(begin: 0.9, end: 1.0);
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
