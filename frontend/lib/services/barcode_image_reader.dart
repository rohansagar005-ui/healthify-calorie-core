import 'dart:typed_data';
import 'dart:ui' as ui;

/// Pure-Dart 1D barcode reader for EAN-13, UPC-A, and EAN-8 photos.
/// Decodes multi-angle scanlines directly from [ui.Image] pixels without
/// requiring any new native platform plugin (compatible with Shorebird OTA).
class BarcodeImageReader {
  static const List<List<int>> _lPatterns = [
    [3, 2, 1, 1], // 0
    [2, 2, 2, 1], // 1
    [2, 1, 2, 2], // 2
    [1, 4, 1, 1], // 3
    [1, 1, 3, 2], // 4
    [1, 2, 3, 1], // 5
    [1, 1, 1, 4], // 6
    [1, 3, 1, 2], // 7
    [1, 2, 1, 3], // 8
    [3, 1, 1, 2], // 9
  ];

  static final List<List<int>> _gPatterns =
      _lPatterns.map((p) => p.reversed.toList(growable: false)).toList(growable: false);

  static const Map<String, int> _ean13FirstDigitByParity = {
    'LLLLLL': 0,
    'LLGLGG': 1,
    'LLGGLG': 2,
    'LLGGGL': 3,
    'LGLLGG': 4,
    'LGGLLG': 5,
    'LGGGLL': 6,
    'LGLGLG': 7,
    'LGLGGL': 8,
    'LGGLGL': 9,
  };

  /// Decodes an EAN-13 / UPC-A / EAN-8 barcode from encoded image bytes (JPEG/PNG/WebP).
  static Future<String?> decodeFromBytes(Uint8List imageBytes) async {
    try {
      final codec = await ui.instantiateImageCodec(imageBytes, targetWidth: 960);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final width = image.width;
      final height = image.height;
      image.dispose();
      codec.dispose();
      if (byteData == null || width < 60 || height < 20) return null;
      return decodeFromRgba(byteData.buffer.asUint8List(), width, height);
    } catch (_) {
      return null;
    }
  }

  /// Decodes an EAN-13 / UPC-A / EAN-8 barcode from raw RGBA pixel buffer.
  static String? decodeFromRgba(Uint8List rgba, int width, int height) {
    if (width < 60 || height < 20 || rgba.length < width * height * 4) return null;

    final luma = Uint8List(width * height);
    for (var i = 0, p = 0; i < luma.length; i++, p += 4) {
      // ITU-R BT.601 luma
      luma[i] = (rgba[p] * 77 + rgba[p + 1] * 150 + rgba[p + 2] * 29) >> 8;
    }

    // 1. Scan horizontal rows across the frame (top-to-bottom every ~4% step)
    final rowCount = 24;
    for (var step = 1; step < rowCount; step++) {
      final y = (height * step) ~/ rowCount;
      final line = Uint8List.sublistView(luma, y * width, (y + 1) * width);
      final hit = _decodeScanline(line);
      if (hit != null) return hit;
    }

    // 2. Scan vertical columns (in case phone/bottle held at 90 degrees)
    final colBuf = Uint8List(height);
    final colCount = 24;
    for (var step = 1; step < colCount; step++) {
      final x = (width * step) ~/ colCount;
      for (var y = 0; y < height; y++) {
        colBuf[y] = luma[y * width + x];
      }
      final hit = _decodeScanline(colBuf);
      if (hit != null) return hit;
    }

    return null;
  }

  static String? _decodeScanline(Uint8List line) {
    if (line.length < 60) return null;
    final binary = _binarizeAdaptive(line);
    if (binary == null) return null;

    final runs = _extractRuns(binary);
    if (runs.length < 43) return null;

    final forward = _decodeRuns(runs);
    if (forward != null) return forward;

    final reversed = _decodeRuns(runs.reversed.toList(growable: false));
    if (reversed != null) return reversed;

    return null;
  }

  /// Windowed min/max adaptive thresholding handles uneven lighting / shadows on packaging.
  static Uint8List? _binarizeAdaptive(Uint8List line) {
    final n = line.length;
    var globalMin = 255;
    var globalMax = 0;
    for (var i = 0; i < n; i++) {
      final v = line[i];
      if (v < globalMin) globalMin = v;
      if (v > globalMax) globalMax = v;
    }
    if (globalMax - globalMin < 22) return null;

    final out = Uint8List(n);
    final halfWin = (n ~/ 10).clamp(16, 48);
    for (var i = 0; i < n; i++) {
      final start = (i - halfWin).clamp(0, n - 1);
      final end = (i + halfWin).clamp(0, n - 1);
      var lMin = 255;
      var lMax = 0;
      for (var j = start; j <= end; j++) {
        final v = line[j];
        if (v < lMin) lMin = v;
        if (v > lMax) lMax = v;
      }
      final contrast = lMax - lMin;
      final thresh = contrast >= 20 ? (lMin + lMax) >> 1 : (globalMin + globalMax) >> 1;
      out[i] = line[i] < thresh ? 1 : 0; // 1 = dark bar, 0 = white space
    }
    return out;
  }

  static List<({bool dark, int len})> _extractRuns(Uint8List binary) {
    final runs = <({bool dark, int len})>[];
    var cur = binary[0];
    var count = 1;
    for (var i = 1; i < binary.length; i++) {
      if (binary[i] == cur) {
        count++;
      } else {
        runs.add((dark: cur == 1, len: count));
        cur = binary[i];
        count = 1;
      }
    }
    runs.add((dark: cur == 1, len: count));
    return runs;
  }

  static String? _decodeRuns(List<({bool dark, int len})> runs) {
    for (var i = 0; i <= runs.length - 43; i++) {
      if (!runs[i].dark) continue;
      // Optional quiet zone check before start guard
      if (i > 0 && !runs[i - 1].dark && runs[i - 1].len < runs[i].len * 2) continue;

      // Start guard: dark, light, dark roughly 1:1:1
      if (i + 2 >= runs.length) break;
      final g0 = runs[i];
      final g1 = runs[i + 1];
      final g2 = runs[i + 2];
      if (!g0.dark || g1.dark || !g2.dark) continue;
      final mod = (g0.len + g1.len + g2.len) / 3.0;
      if (mod < 0.8 ||
          (g0.len - mod).abs() > mod * 0.65 ||
          (g1.len - mod).abs() > mod * 0.65 ||
          (g2.len - mod).abs() > mod * 0.65) {
        continue;
      }

      if (i + 59 <= runs.length) {
        final ean13 = _tryDecodeEan13At(runs, i);
        if (ean13 != null) return ean13;
      }
      if (i + 43 <= runs.length) {
        final ean8 = _tryDecodeEan8At(runs, i);
        if (ean8 != null) return ean8;
      }
    }
    return null;
  }

  static String? _tryDecodeEan13At(List<({bool dark, int len})> runs, int startIdx) {
    // Center guard is at startIdx + 3 + 24 = startIdx + 27 (5 bars: W B W B W)
    final c = startIdx + 27;
    if (runs[c].dark || !runs[c + 1].dark || runs[c + 2].dark || !runs[c + 3].dark || runs[c + 4].dark) {
      return null;
    }
    final cMod = (runs[c].len + runs[c + 1].len + runs[c + 2].len + runs[c + 3].len + runs[c + 4].len) / 5.0;
    for (var k = 0; k < 5; k++) {
      if ((runs[c + k].len - cMod).abs() > cMod * 0.7) return null;
    }

    // End guard at startIdx + 56 (3 bars: B W B)
    final e = startIdx + 56;
    if (!runs[e].dark || runs[e + 1].dark || !runs[e + 2].dark) return null;

    final parityBuf = StringBuffer();
    final digits = <int>[];

    // Left 6 digits
    for (var d = 0; d < 6; d++) {
      final base = startIdx + 3 + d * 4;
      final w = [runs[base].len, runs[base + 1].len, runs[base + 2].len, runs[base + 3].len];
      final match = _matchDigit(w, allowG: true);
      if (match == null) return null;
      digits.add(match.$1);
      parityBuf.write(match.$2 ? 'G' : 'L');
    }

    final firstDigit = _ean13FirstDigitByParity[parityBuf.toString()];
    if (firstDigit == null) return null;

    // Right 6 digits (all R-code, whose bar widths equal L-code widths)
    for (var d = 0; d < 6; d++) {
      final base = startIdx + 32 + d * 4;
      final w = [runs[base].len, runs[base + 1].len, runs[base + 2].len, runs[base + 3].len];
      final match = _matchDigit(w, allowG: false);
      if (match == null) return null;
      digits.add(match.$1);
    }

    final all = [firstDigit, ...digits];
    if (!_isValidCheckDigit(all)) return null;
    return all.join();
  }

  static String? _tryDecodeEan8At(List<({bool dark, int len})> runs, int startIdx) {
    // Center guard at startIdx + 3 + 16 = startIdx + 19 (5 bars: W B W B W)
    final c = startIdx + 19;
    if (runs[c].dark || !runs[c + 1].dark || runs[c + 2].dark || !runs[c + 3].dark || runs[c + 4].dark) {
      return null;
    }
    final e = startIdx + 40;
    if (!runs[e].dark || runs[e + 1].dark || !runs[e + 2].dark) return null;

    final digits = <int>[];
    for (var d = 0; d < 4; d++) {
      final base = startIdx + 3 + d * 4;
      final w = [runs[base].len, runs[base + 1].len, runs[base + 2].len, runs[base + 3].len];
      final match = _matchDigit(w, allowG: false);
      if (match == null) return null;
      digits.add(match.$1);
    }
    for (var d = 0; d < 4; d++) {
      final base = startIdx + 24 + d * 4;
      final w = [runs[base].len, runs[base + 1].len, runs[base + 2].len, runs[base + 3].len];
      final match = _matchDigit(w, allowG: false);
      if (match == null) return null;
      digits.add(match.$1);
    }

    if (!_isValidCheckDigit(digits)) return null;
    return digits.join();
  }

  /// Returns `(digit, isGCode)` or `null` if bar widths don't match cleanly.
  static (int, bool)? _matchDigit(List<int> w, {required bool allowG}) {
    final total = w[0] + w[1] + w[2] + w[3];
    if (total <= 0) return null;

    var bestDigit = -1;
    var bestIsG = false;
    var bestErr = 999.0;

    for (var d = 0; d < 10; d++) {
      final errL = _patternError(w, total, _lPatterns[d]);
      if (errL < bestErr) {
        bestErr = errL;
        bestDigit = d;
        bestIsG = false;
      }
      if (allowG) {
        final errG = _patternError(w, total, _gPatterns[d]);
        if (errG < bestErr) {
          bestErr = errG;
          bestDigit = d;
          bestIsG = true;
        }
      }
    }

    if (bestErr > 0.28 || bestDigit < 0) return null;
    return (bestDigit, bestIsG);
  }

  static double _patternError(List<int> w, int total, List<int> pat) {
    var totalErr = 0.0;
    for (var i = 0; i < 4; i++) {
      final diff = (w[i] / total - pat[i] / 7.0).abs();
      if (diff > 0.14) return 999.0;
      totalErr += diff;
    }
    return totalErr;
  }

  static bool _isValidCheckDigit(List<int> digits) {
    var sum = 0;
    final n = digits.length;
    for (var i = 0; i < n; i++) {
      final fromRight = n - 1 - i;
      sum += (fromRight % 2 == 1) ? digits[i] * 3 : digits[i];
    }
    return sum % 10 == 0;
  }
}
