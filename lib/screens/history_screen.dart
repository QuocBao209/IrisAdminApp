import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<dynamic> _patientDirs = [];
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
          _patientDirs.sort((a, b) => (b as Directory).path.compareTo((a as Directory).path));
        }
      }
    } catch (e) {
      debugPrint('Error loading history: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildCard({required Widget child}) {
    return Container(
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Collection History', style: TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
      ),
      body: Stack(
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
          SafeArea(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: Color(0xFF00E5FF)))
                : _patientDirs.isEmpty
                    ? const Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.folder_open, size: 80, color: Colors.white54),
                            SizedBox(height: 16),
                            Text('No Data', style: TextStyle(fontSize: 18, color: Colors.white70)),
                          ],
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _patientDirs.length,
                        itemBuilder: (context, index) {
                          final item = _patientDirs[index];
                          String dirName = item is Directory ? item.path.split('/').last : item.toString();
                          String initial = dirName.isNotEmpty ? dirName[0].toUpperCase() : '?';

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12.0),
                            child: _buildCard(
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
                                      builder: (context) => AdminExplorerScreen(
                                        currentDir: item is Directory ? item : null,
                                        title: dirName,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class AdminExplorerScreen extends StatefulWidget {
  final Directory? currentDir;
  final String title;

  const AdminExplorerScreen({super.key, this.currentDir, required this.title});

  @override
  State<AdminExplorerScreen> createState() => _AdminExplorerScreenState();
}

class _AdminExplorerScreenState extends State<AdminExplorerScreen> {
  List<dynamic> _dirs = [];
  List<dynamic> _files = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      if (widget.currentDir != null) {
        List<FileSystemEntity> entities = widget.currentDir!.listSync();
        _dirs = entities.whereType<Directory>().toList();
        _files = entities.whereType<File>().where((f) => f.path.endsWith('.jpg')).toList();
      }
    } catch (e) {
      debugPrint('Error loading explorer: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildCard({required Widget child}) {
    return Container(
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Stack(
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
          SafeArea(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: Color(0xFF00E5FF)))
                : (_dirs.isEmpty && _files.isEmpty)
                    ? const Center(child: Text('Empty folder', style: TextStyle(color: Colors.white70, fontSize: 16)))
                    : ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          // Render Directories
                          ..._dirs.map((dirItem) {
                            String dirName = dirItem is Directory ? dirItem.path.split('/').last : dirItem.toString();

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12.0),
                              child: _buildCard(
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                  leading: const Icon(Icons.folder_rounded, color: Color(0xFF00E5FF), size: 32),
                                  title: Text(
                                    dirName,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white),
                                  ),
                                  trailing: const Icon(Icons.chevron_right, color: Colors.white70),
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (context) => AdminExplorerScreen(
                                          currentDir: dirItem is Directory ? dirItem : null,
                                          title: dirName,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            );
                          }),

                          if (_dirs.isNotEmpty && _files.isNotEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8.0),
                              child: Divider(color: Colors.white24),
                            ),

                          // Render Files in Grid
                          if (_files.isNotEmpty)
                            GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                                childAspectRatio: 0.8,
                              ),
                              itemCount: _files.length,
                              itemBuilder: (context, index) {
                                final item = _files[index];
                                String fileName = item is File ? item.path.split('/').last : item.toString();

                                return GestureDetector(
                                  onTap: () {
                                    if (item is File) {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (context) => FullScreenImageScreen(imageFile: item),
                                        ),
                                      );
                                    }
                                  },
                                  child: _buildCard(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: [
                                        Expanded(
                                          child: ClipRRect(
                                            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                                            child: item is File
                                                ? Image.file(item, fit: BoxFit.cover)
                                                : Container(
                                                    color: Colors.white10,
                                                    child: const Icon(Icons.image, size: 40, color: Colors.white70),
                                                  ),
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
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
          ),
        ],
      ),
    );
  }
}

class FullScreenImageScreen extends StatelessWidget {
  final File imageFile;

  const FullScreenImageScreen({super.key, required this.imageFile});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          imageFile.path.split('/').last,
          style: const TextStyle(fontSize: 16),
        ),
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
