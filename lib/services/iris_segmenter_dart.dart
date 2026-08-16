import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Dart port of lung-ROI iris unwrap (Android-safe, no Python).
class IrisSegmenterDart {
  IrisSegmenterDart({this.outputSize = 400});

  final int outputSize;

  /// Returns (full iris crop PNG bytes, lung ROI PNG bytes).
  /// Ảnh đầu vào đã CLAHE ở native (K7+CLAHE) — không CLAHE lại khi xuất.
  ({Uint8List irisBytes, Uint8List roiBytes}) process(
    Uint8List imageBytes, {
    required String eyeSide,
  }) {
    final totalStopwatch = Stopwatch()..start();
    final stageStopwatch = Stopwatch();
    final Map<String, double> timingsInSeconds = {};

    // 1. Decode & Bake Orientation
    stageStopwatch.start();
    final decoded = img.decodeImage(imageBytes);
    if (decoded == null) {
      throw Exception('Không đọc được ảnh đầu vào.');
    }
    final src = img.bakeOrientation(decoded);
    timingsInSeconds['1. Decode & Bake Orientation'] = stageStopwatch.elapsedMicroseconds / 1000000.0;

    // 2. Grayscale & Enhancement
    stageStopwatch.reset();
    final gray = img.grayscale(src);
    final enhanced = _enhanceGray(gray);
    timingsInSeconds['2. Grayscale & Enhance'] = stageStopwatch.elapsedMicroseconds / 1000000.0;

    // 3. Detect Pupil (BFS Dark Blob)
    stageStopwatch.reset();
    final pupil = _detectPupil(enhanced);
    timingsInSeconds['3. Detect Pupil (BFS Blob)'] = stageStopwatch.elapsedMicroseconds / 1000000.0;

    // 4. Detect Iris Radius
    stageStopwatch.reset();
    var irisR = (_detectIrisRadius(enhanced, pupil) * 1.03).round();
    timingsInSeconds['4. Detect Iris Radius (Gradient)'] = stageStopwatch.elapsedMicroseconds / 1000000.0;

    // 5. Dynamic Radius & Eyelid Occlusion
    stageStopwatch.reset();
    final double gamma = pupil.r / irisR.toDouble();
    final double kInner = 0.30 + 0.15 * gamma;
    final double kOuter = 0.85 + 0.08 * gamma;

    var rInner = (pupil.r + kInner * (irisR - pupil.r)).round();
    var rOuter = math.min(
      (irisR * 0.98).round(),
      (pupil.r + kOuter * (irisR - pupil.r)).round(),
    );

    // Đảm bảo ROI lấy trong vòng mống mắt, không nhảy ra nền.
    if (irisR <= rInner + 4) {
      irisR = (pupil.r * 2.8).round().clamp(rInner + 8, math.min(src.width, src.height) ~/ 2);
      rOuter = math.min(
        (irisR * 0.98).round(),
        (pupil.r + kOuter * (irisR - pupil.r)).round(),
      );
    }

    final double eyelidOcclusionPct = _calculateEyelidOcclusionPercent(
      enhanced,
      pupil.x,
      pupil.y,
      pupil.r,
      irisR,
    );
    timingsInSeconds['5. Occlusion & Dynamic Radius'] = stageStopwatch.elapsedMicroseconds / 1000000.0;

    // 6. Unwrap Lung ROI (Bilinear Interpolation)
    stageStopwatch.reset();
    final roi = _unwrapLungRoi(
      src,
      pupil.x,
      pupil.y,
      rInner,
      rOuter,
      eyeSide,
    );
    timingsInSeconds['6. Unwrap Lung ROI (Bilinear)'] = stageStopwatch.elapsedMicroseconds / 1000000.0;

    // 7. Crop Iris Mask & Resize
    stageStopwatch.reset();
    final irisCrop = _cropIris(src, pupil.x, pupil.y, irisR);
    timingsInSeconds['7. Crop Iris Mask & Resize'] = stageStopwatch.elapsedMicroseconds / 1000000.0;

    // 8. PNG Lossless Encoding
    stageStopwatch.reset();
    final irisBytes = Uint8List.fromList(img.encodePng(irisCrop));
    final roiBytes = Uint8List.fromList(img.encodePng(roi));
    timingsInSeconds['8. PNG Lossless Encoding'] = stageStopwatch.elapsedMicroseconds / 1000000.0;

    totalStopwatch.stop();
    final double totalSeconds = totalStopwatch.elapsedMicroseconds / 1000000.0;

    // In log chi tiết theo GIÂY
    debugPrint('\n=================== [BENCHMARK THỜI GIAN XỬ LÝ CẮT ẢNH] ===================');
    debugPrint('📷 Kích thước ảnh: ${src.width}x${src.height} px | Mắt: $eyeSide');
    debugPrint('👁️ Mống mắt bị mí mắt che: ${eyelidOcclusionPct.toStringAsFixed(2)}%');
    debugPrint('-----------------------------------------------------------------------------');
    timingsInSeconds.forEach((stageName, sec) {
      final double pct = totalSeconds > 0 ? (sec / totalSeconds) * 100.0 : 0.0;
      debugPrint(' • ${stageName.padRight(36)}: ${sec.toStringAsFixed(4).padLeft(7)} giây (${pct.toStringAsFixed(1).padLeft(5)}%)');
    });
    debugPrint('-----------------------------------------------------------------------------');
    debugPrint(' ⏱️ TỔNG THỜI GIAN THỰC HIỆN: ${totalSeconds.toStringAsFixed(4)} giây (~${(totalSeconds * 1000).round()} ms)');
    debugPrint('=============================================================================\n');

    return (irisBytes: irisBytes, roiBytes: roiBytes);
  }

  /// Enhance nhẹ cho detect — khớp IrisApp (blur + stretch), không CLAHE lại.
  img.Image _enhanceGray(img.Image gray) {
    final blurred = img.gaussianBlur(gray, radius: 2);
    final out = img.Image.from(blurred);
    int minV = 255;
    int maxV = 0;
    for (final p in out) {
      final v = p.r.toInt();
      if (v < minV) minV = v;
      if (v > maxV) maxV = v;
    }
    final range = math.max(1, maxV - minV);
    for (final p in out) {
      final v = (((p.r - minV) * 255) / range).round().clamp(0, 255);
      p.r = v;
      p.g = v;
      p.b = v;
    }
    return out;
  }

  ({int x, int y, int r}) _detectPupil(img.Image gray) {
    final w = gray.width;
    final h = gray.height;
    final margin = (w * 0.12).round();
    final x0 = margin;
    final y0 = margin;
    final x1 = w - margin;
    final y1 = h - margin;
    final minDim = math.min(w, h);
    final maxPupilR = (minDim * 0.22).round();
    final minPupilR = math.max(4, (minDim * 0.02).round());

    final samples = <int>[];
    for (int y = y0; y < y1; y += 2) {
      for (int x = x0; x < x1; x += 2) {
        samples.add(gray.getPixel(x, y).r.toInt());
      }
    }
    samples.sort();
    if (samples.isEmpty) {
      return (x: w ~/ 2, y: h ~/ 2, r: minDim ~/ 10);
    }

    for (final pct in [0.02, 0.035, 0.05, 0.08]) {
      final thr = samples[(samples.length * pct).floor().clamp(0, samples.length - 1)];
      final candidate = _bestDarkBlob(
        gray,
        x0: x0,
        y0: y0,
        x1: x1,
        y1: y1,
        thr: thr,
        minPupilR: minPupilR,
        maxPupilR: maxPupilR,
      );
      if (candidate != null) return candidate;
    }

    return (x: w ~/ 2, y: h ~/ 2, r: minDim ~/ 10);
  }

  ({int x, int y, int r})? _bestDarkBlob(
      img.Image gray, {
        required int x0,
        required int y0,
        required int x1,
        required int y1,
        required int thr,
        required int minPupilR,
        required int maxPupilR,
      }) {
    final w = gray.width;
    final h = gray.height;
    final rw = x1 - x0;
    final rh = y1 - y0;
    if (rw <= 0 || rh <= 0) return null;

    final visited = List<bool>.filled(rw * rh, false);
    final imgCx = w / 2.0;
    final imgCy = h / 2.0;

    double bestScore = -1;
    ({int x, int y, int r})? best;

    for (int y = y0; y < y1; y++) {
      for (int x = x0; x < x1; x++) {
        final li = (y - y0) * rw + (x - x0);
        if (visited[li]) continue;
        if (gray.getPixel(x, y).r.toInt() > thr) {
          visited[li] = true;
          continue;
        }

        final qx = <int>[x];
        final qy = <int>[y];
        visited[li] = true;
        double sumX = 0, sumY = 0;
        var count = 0;
        var minX = x, maxX = x, minY = y, maxY = y;

        while (qx.isNotEmpty) {
          final cx = qx.removeLast();
          final cy = qy.removeLast();
          sumX += cx;
          sumY += cy;
          count++;
          if (cx < minX) minX = cx;
          if (cx > maxX) maxX = cx;
          if (cy < minY) minY = cy;
          if (cy > maxY) maxY = cy;

          for (final d in const [
            [-1, 0],
            [1, 0],
            [0, -1],
            [0, 1],
          ]) {
            final nx = cx + d[0];
            final ny = cy + d[1];
            if (nx < x0 || ny < y0 || nx >= x1 || ny >= y1) continue;
            final ni = (ny - y0) * rw + (nx - x0);
            if (visited[ni]) continue;
            visited[ni] = true;
            if (gray.getPixel(nx, ny).r.toInt() <= thr) {
              qx.add(nx);
              qy.add(ny);
            }
          }
        }

        if (count < 40) continue;

        final cx = sumX / count;
        final cy = sumY / count;
        final rBox = (((maxX - minX) + (maxY - minY)) / 4.0);
        if (rBox < minPupilR || rBox > maxPupilR) continue;

        final circularity = count / (math.pi * rBox * rBox + 1e-6);
        if (circularity < 0.55) continue;

        final dist = math.sqrt(
          (cx - imgCx) * (cx - imgCx) + (cy - imgCy) * (cy - imgCy),
        );
        final score = circularity * 2.0 - (dist / minDimSafe(w, h));
        if (score > bestScore) {
          bestScore = score;
          best = (x: cx.round(), y: cy.round(), r: math.max(minPupilR, rBox.round()));
        }
      }
    }
    return best;
  }

  double minDimSafe(int w, int h) => math.max(1.0, math.min(w, h).toDouble());

  int _detectIrisRadius(img.Image gray, ({int x, int y, int r}) pupil) {
    final w = gray.width;
    final h = gray.height;
    final maxR = (pupil.r * 4.0).round();
    final rStart = (pupil.r * 1.2).round();
    final radii = <double>[];

    for (int i = 0; i < 360; i += 2) {
      final theta = i * math.pi / 180.0;
      final dx = math.cos(theta);
      final dy = math.sin(theta);
      int? prev;
      var maxGrad = 0;
      var bestR = -1;

      for (int r = rStart; r < maxR; r++) {
        final x = (pupil.x + r * dx).round();
        final y = (pupil.y + r * dy).round();
        if (x < 0 || y < 0 || x >= w || y >= h) break;
        final val = gray.getPixel(x, y).r.toInt();
        if (prev != null) {
          final grad = val - prev;
          if (grad > maxGrad) {
            maxGrad = grad;
            bestR = r;
          }
        }
        prev = val;
      }

      final use = i < 50 || i > 310 || (i > 130 && i < 230);
      if (bestR > 0 && use) {
        radii.add(bestR.toDouble());
      }
    }

    if (radii.length < 6) {
      return (pupil.r * 2.5).round();
    }
    radii.sort();
    return radii[radii.length ~/ 2].round();
  }

  img.Image _unwrapLungRoi(
      img.Image src,
      int px,
      int py,
      int rInner,
      int rOuter,
      String eyeSide,
      ) {
    final startAngle = (eyeSide == 'right' || eyeSide == 'Phai') ? 150.0 : -30.0;
    final endAngle = (eyeSide == 'right' || eyeSide == 'Phai') ? 210.0 : 30.0;
    const w = 256;
    const h = 128;
    final out = img.Image(width: w, height: h);

    for (int yi = 0; yi < h; yi++) {
      final r = rInner + (rOuter - rInner) * (yi / (h - 1));
      for (int xi = 0; xi < w; xi++) {
        final t = startAngle + (endAngle - startAngle) * (xi / (w - 1));
        final rad = t * math.pi / 180.0;
        final x = px + r * math.cos(rad);
        final y = py + r * math.sin(rad);
        final sampled = _sampleBilinear(src, x, y);
        out.setPixelRgba(xi, yi, sampled.$1, sampled.$2, sampled.$3, 255);
      }
    }
    return out;
  }

  (int, int, int) _sampleBilinear(img.Image src, double x, double y) {
    if (x < 0 || y < 0 || x >= src.width - 1 || y >= src.height - 1) {
      final ix = x.round().clamp(0, src.width - 1);
      final iy = y.round().clamp(0, src.height - 1);
      if (x < 0 || y < 0 || x >= src.width || y >= src.height) {
        return (0, 0, 0);
      }
      final p = src.getPixel(ix, iy);
      return (p.r.toInt(), p.g.toInt(), p.b.toInt());
    }

    final x0 = x.floor();
    final y0 = y.floor();
    final x1 = x0 + 1;
    final y1 = y0 + 1;
    final fx = x - x0;
    final fy = y - y0;

    final p00 = src.getPixel(x0, y0);
    final p10 = src.getPixel(x1, y0);
    final p01 = src.getPixel(x0, y1);
    final p11 = src.getPixel(x1, y1);

    int mix(num a, num b, num c, num d) {
      final top = a * (1 - fx) + b * fx;
      final bot = c * (1 - fx) + d * fx;
      return (top * (1 - fy) + bot * fy).round().clamp(0, 255);
    }

    return (
    mix(p00.r, p10.r, p01.r, p11.r),
    mix(p00.g, p10.g, p01.g, p11.g),
    mix(p00.b, p10.b, p01.b, p11.b),
    );
  }

  img.Image _cropIris(img.Image src, int px, int py, int irisR) {
    final x0 = math.max(0, px - irisR);
    final y0 = math.max(0, py - irisR);
    final x1 = math.min(src.width, px + irisR);
    final y1 = math.min(src.height, py + irisR);
    final crop = img.copyCrop(
      src,
      x: x0,
      y: y0,
      width: math.max(1, x1 - x0),
      height: math.max(1, y1 - y0),
    );

    final cx = px - x0;
    final cy = py - y0;
    final r2 = irisR * irisR;
    for (final p in crop) {
      final dx = p.x.toInt() - cx;
      final dy = p.y.toInt() - cy;
      if (dx * dx + dy * dy > r2) {
        p
          ..r = 0
          ..g = 0
          ..b = 0;
      }
    }

    return img.copyResize(
      crop,
      width: outputSize,
      height: outputSize,
      interpolation: img.Interpolation.cubic,
    );
  }

  double _calculateEyelidOcclusionPercent(
      img.Image gray,
      int px,
      int py,
      int pr,
      int ir,
      ) {
    final w = gray.width;
    final h = gray.height;
    int totalIrisPixels = 0;
    int occludedPixels = 0;

    final pr2 = pr * pr;
    final ir2 = ir * ir;
    const int skinThreshold = 155;

    final x0 = math.max(0, px - ir);
    final x1 = math.min(w, px + ir);
    final y0 = math.max(0, py - ir);
    final y1 = math.min(h, py + ir);

    for (int y = y0; y < y1; y++) {
      for (int x = x0; x < x1; x++) {
        final dx = x - px;
        final dy = y - py;
        final d2 = dx * dx + dy * dy;

        if (d2 >= pr2 && d2 <= ir2) {
          totalIrisPixels++;
          final val = gray.getPixel(x, y).r.toInt();

          if ((y < py - (pr * 0.3) || y > py + (pr * 0.3)) && val >= skinThreshold) {
            occludedPixels++;
          }
        }
      }
    }

    if (totalIrisPixels == 0) return 0.0;
    return (occludedPixels / totalIrisPixels.toDouble()) * 100.0;
  }
}
