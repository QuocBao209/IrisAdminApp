import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

class _RegionData {
  int leftNegative = 0;
  int leftPositive = 0;
  int leftUnknown = 0;
  int rightNegative = 0;
  int rightPositive = 0;
  int rightUnknown = 0;
}

class StatisticsScreen extends StatefulWidget {
  const StatisticsScreen({super.key});

  @override
  State<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends State<StatisticsScreen> {
  String _selectedPeriod = 'Tất cả';
  final List<String> _periods = ['Hôm nay', 'Tuần này', 'Tháng này', 'Tất cả'];
  bool _isLoading = true;

  int _totalPatients = 0;
  int _totalScans = 0;
  int _leftEyeCount = 0;
  int _rightEyeCount = 0;
  int _totalBytes = 0;
  bool _hasLocalData = false;

  final Map<String, _RegionData> _regionStats = {
    'roi_lung': _RegionData(),
    'roi_liver': _RegionData(),
    'roi_stomach': _RegionData(),
    'roi_heart': _RegionData(),
    'roi_kidney': _RegionData(),
    'roi_brain': _RegionData(),
    'roi_intestine': _RegionData(),
  };

  @override
  void initState() {
    super.initState();
    _loadLocalStatistics();
  }

  Future<void> _loadLocalStatistics() async {
    setState(() => _isLoading = true);

    int patients = 0;
    int scans = 0;
    int lefts = 0;
    int rights = 0;
    int bytes = 0;

    for (var key in _regionStats.keys) {
      _regionStats[key] = _RegionData();
    }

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
        final targetDir = Directory('${docDir.path}/iris_data');
        if (await targetDir.exists()) {
          final patientEntities = targetDir.listSync().whereType<Directory>().toList();
          patients = patientEntities.length;

          final now = DateTime.now();
          final todayStr = DateFormat('yyyy-MM-dd').format(now);
          final monthStr = DateFormat('yyyy-MM').format(now);

          for (var patientFolder in patientEntities) {
            final dateEntities = patientFolder.listSync().whereType<Directory>().toList();

            for (var dateFolder in dateEntities) {
              final folderDateName = dateFolder.path.split(Platform.pathSeparator).last;

              if (_selectedPeriod == 'Hôm nay' && folderDateName != todayStr) {
                continue;
              } else if (_selectedPeriod == 'Tháng này' && !folderDateName.startsWith(monthStr)) {
                continue;
              } else if (_selectedPeriod == 'Tuần này') {
                try {
                  final folderDate = DateFormat('yyyy-MM-dd').parse(folderDateName);
                  if (now.difference(folderDate).inDays > 7) continue;
                } catch (_) {}
              }

              final files = dateFolder.listSync(recursive: true).whereType<File>().toList();
              for (var file in files) {
                final filePath = file.path;
                final fileSize = await file.length();
                bytes += fileSize;

                if (filePath.endsWith('.jpg') || filePath.endsWith('.png')) {
                  scans++;
                  final isLeft = filePath.contains('_Trai.') || filePath.contains('left');
                  final isRight = filePath.contains('_Phai.') || filePath.contains('right');

                  if (isLeft) lefts++;
                  if (isRight) rights++;

                  for (var roiKey in _regionStats.keys) {
                    if (filePath.contains(roiKey)) {
                      final isPos = filePath.toLowerCase().contains('positive');
                      final isNeg = filePath.toLowerCase().contains('negative');

                      final region = _regionStats[roiKey]!;
                      if (isLeft) {
                        if (isPos) {
                          region.leftPositive++;
                        } else if (isNeg) {
                          region.leftNegative++;
                        } else {
                          region.leftUnknown++;
                        }
                      } else {
                        if (isPos) {
                          region.rightPositive++;
                        } else if (isNeg) {
                          region.rightNegative++;
                        } else {
                          region.rightUnknown++;
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Lỗi khi quét dữ liệu local thống kê: $e');
    } finally {
      if (mounted) {
        setState(() {
          _totalPatients = patients;
          _totalScans = scans;
          _leftEyeCount = lefts;
          _rightEyeCount = rights;
          _totalBytes = bytes;
          _hasLocalData = scans > 0 || patients > 0;
          _isLoading = false;
        });
      }
    }
  }

  String _formatSize(int bytes) {
    if (bytes == 0) return '0 MB';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Widget _buildGlassCard({required Widget child, EdgeInsetsGeometry? padding}) {
    return Container(
      padding: padding ?? const EdgeInsets.all(20),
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

  Widget _buildKpiCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
    String? subtitle,
  }) {
    return _buildGlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _hasLocalData ? 'Local storage' : 'No data',
                  style: const TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          if (subtitle != null) ...[
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white38, fontSize: 10),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPeriodFilter() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: _periods.map((period) {
          final isSelected = _selectedPeriod == period;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(period),
              selected: isSelected,
              onSelected: (selected) {
                if (selected) {
                  setState(() => _selectedPeriod = period);
                  _loadLocalStatistics();
                }
              },
              selectedColor: const Color(0xFF00E5FF),
              backgroundColor: Colors.white.withValues(alpha: 0.08),
              labelStyle: TextStyle(
                color: isSelected ? Colors.black : Colors.white70,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                fontSize: 13,
              ),
              side: BorderSide(
                color: isSelected ? const Color(0xFF00E5FF) : Colors.white.withValues(alpha: 0.15),
              ),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              showCheckmark: false,
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildBreakdownSection() {
    final List<Map<String, dynamic>> regions = [
      {'key': 'roi_lung', 'name': 'Vùng Phổi', 'icon': Icons.air_rounded, 'color': const Color(0xFF00E5FF)},
      {'key': 'roi_liver', 'name': 'Vùng Gan', 'icon': Icons.medical_services_outlined, 'color': Colors.amberAccent},
      {'key': 'roi_stomach', 'name': 'Vùng Dạ Dày', 'icon': Icons.restaurant_outlined, 'color': Colors.orangeAccent},
      {'key': 'roi_heart', 'name': 'Vùng Tim', 'icon': Icons.favorite_border_rounded, 'color': Colors.redAccent},
      {'key': 'roi_kidney', 'name': 'Vùng Thận', 'icon': Icons.water_drop_outlined, 'color': Colors.blueAccent},
      {'key': 'roi_brain', 'name': 'Vùng Não', 'icon': Icons.psychology_outlined, 'color': Colors.purpleAccent},
      {'key': 'roi_intestine', 'name': 'Vùng Ruột', 'icon': Icons.grain_rounded, 'color': Colors.greenAccent},
    ];

    return _buildGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.analytics_outlined, color: Color(0xFF00E5FF), size: 22),
              SizedBox(width: 8),
              Text(
                'Phân tích Chi tiết Số lượng Ảnh',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...regions.map((r) {
            final key = r['key'] as String;
            final data = _regionStats[key] ?? _RegionData();
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _buildRegionBreakdownCard(
                regionName: r['name'] as String,
                icon: r['icon'] as IconData,
                iconColor: r['color'] as Color,
                leftNegative: data.leftNegative,
                leftPositive: data.leftPositive,
                leftUnknown: data.leftUnknown,
                rightNegative: data.rightNegative,
                rightPositive: data.rightPositive,
                rightUnknown: data.rightUnknown,
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildRegionBreakdownCard({
    required String regionName,
    required IconData icon,
    required Color iconColor,
    required int leftNegative,
    required int leftPositive,
    required int leftUnknown,
    required int rightNegative,
    required int rightPositive,
    required int rightUnknown,
  }) {
    final totalRegionCount = leftNegative + leftPositive + leftUnknown + rightNegative + rightPositive + rightUnknown;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(icon, color: iconColor, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    regionName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '$totalRegionCount ảnh',
                  style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildEyeSideBreakdown(
            eyeLabel: 'Mắt trái',
            negativeCount: leftNegative,
            positiveCount: leftPositive,
            unknownCount: leftUnknown,
          ),
          const SizedBox(height: 10),
          const Divider(color: Colors.white10, height: 1),
          const SizedBox(height: 10),
          _buildEyeSideBreakdown(
            eyeLabel: 'Mắt phải',
            negativeCount: rightNegative,
            positiveCount: rightPositive,
            unknownCount: rightUnknown,
          ),
        ],
      ),
    );
  }

  Widget _buildEyeSideBreakdown({
    required String eyeLabel,
    required int negativeCount,
    required int positiveCount,
    required int unknownCount,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.remove_red_eye_outlined, size: 14, color: Colors.white70),
            const SizedBox(width: 6),
            Text(
              eyeLabel,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Row(
            children: [
              _buildStatusBadge('Negative', negativeCount, Colors.greenAccent),
              const SizedBox(width: 8),
              _buildStatusBadge('Positive', positiveCount, Colors.redAccent),
              const SizedBox(width: 8),
              _buildStatusBadge('Unknown', unknownCount, Colors.orangeAccent),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStatusBadge(String label, int count, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          children: [
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '$count',
              style: TextStyle(
                color: color,
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Statistics & Analytics', style: TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFF00E5FF)),
            onPressed: _loadLocalStatistics,
            tooltip: 'Làm mới',
          ),
        ],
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
                : RefreshIndicator(
                    onRefresh: _loadLocalStatistics,
                    color: const Color(0xFF00E5FF),
                    backgroundColor: const Color(0xFF203A43),
                    child: SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(20.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildPeriodFilter(),
                          const SizedBox(height: 20),
                          GridView.count(
                            crossAxisCount: 2,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 1.15,
                            children: [
                              _buildKpiCard(
                                title: 'Tổng Bệnh nhân',
                                value: '$_totalPatients',
                                icon: Icons.people_outline_rounded,
                                color: const Color(0xFF00E5FF),
                                subtitle: 'Hồ sơ lưu trữ',
                              ),
                              _buildKpiCard(
                                title: 'Ảnh Mống mắt',
                                value: '$_totalScans',
                                icon: Icons.remove_red_eye_outlined,
                                color: Colors.greenAccent,
                                subtitle: 'Tổng số file',
                              ),
                              _buildKpiCard(
                                title: 'Mắt Trái / Phải',
                                value: '$_leftEyeCount / $_rightEyeCount',
                                icon: Icons.remove_red_eye_rounded,
                                color: Colors.amberAccent,
                                subtitle: 'Số lượng quét',
                              ),
                              _buildKpiCard(
                                title: 'Dung lượng',
                                value: _formatSize(_totalBytes),
                                icon: Icons.sd_storage_outlined,
                                color: Colors.purpleAccent,
                                subtitle: 'Bộ nhớ đã dùng',
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          _buildBreakdownSection(),
                          const SizedBox(height: 24),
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
