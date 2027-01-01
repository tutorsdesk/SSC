import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:tutors_desk/services/omr/omr_geometry.dart';
import 'package:tutors_desk/services/omr/omr_qr.dart';

/// Paints [matrix] into a luma image the size of the QR block (or a
/// multiple of it), on a light background — the same picture the scanner
/// sees through the page homography after rectification.
Uint8List rasterize(
  OmQrMatrix matrix, {
  int scale = 1,
  int inkLuma = 40,
  int paperLuma = 210,
  int padLeft = 0,
  int padTop = 0,
  List<(int, int)> flip = const [],
}) {
  final side = (OmQrLayout.size * scale).ceil();
  final width = side + padLeft + 4;
  final height = side + padTop + 4;
  final pixels = Uint8List(width * height)
    ..fillRange(0, width * height, paperLuma);
  final modulePx = OmQrLayout.size * scale / matrix.size;
  for (var r = 0; r < matrix.size; r++) {
    for (var c = 0; c < matrix.size; c++) {
      var dark = matrix.modules[r][c];
      if (flip.contains((r, c))) dark = !dark;
      final x0 = padLeft + (c * modulePx).round();
      final x1 = padLeft + ((c + 1) * modulePx).round();
      final y0 = padTop + (r * modulePx).round();
      final y1 = padTop + ((r + 1) * modulePx).round();
      for (var y = y0; y < y1 && y < height; y++) {
        for (var x = x0; x < x1 && x < width; x++) {
          pixels[y * width + x] = dark ? inkLuma : paperLuma;
        }
      }
    }
  }
  return pixels;
}

/// page → image homography for a raster that starts at the QR block's
/// corner: scale by [scale], then shift by the raster's padding.
List<double> homographyFor({int scale = 1, int padLeft = 0, int padTop = 0}) {
  final s = scale.toDouble();
  return <double>[
    s,
    0,
    -OmQrLayout.pageRect.left * s + padLeft,
    0,
    s,
    -OmQrLayout.pageRect.top * s + padTop,
    0,
    0,
  ];
}

void main() {
  group('payload', () {
    test('a saved paper round-trips through the token', () {
      final payload = OmQrPayload.forPaper(
        'p_1767225600123456',
        total: 30,
        setIndex: 2,
      );
      expect(payload.text, startsWith('td1:p'));
      expect(payload.text, endsWith(':30:3'));
      final back = OmQrPayload.parse(payload.text);
      expect(back, isNotNull);
      expect(back!.paperId, 'p_1767225600123456');
      expect(back.total, 30);
      expect(back.setIndex, 2);
    });

    test('a sheet without a set code encodes set 0', () {
      final payload = OmQrPayload.forPaper('p_7', total: 50, setIndex: -1);
      expect(payload.text, 'td1:p7:50:0');
      expect(OmQrPayload.parse(payload.text)!.setIndex, -1);
    });

    test('a title-only sheet gets a stable, distinct token', () {
      final a = OmQrPayload.forTitle('Physics 1st', total: 30, setIndex: 0);
      final b = OmQrPayload.forTitle('Physics 1st', total: 30, setIndex: 0);
      final c = OmQrPayload.forTitle('Chemistry 1st', total: 30, setIndex: 0);
      expect(a.token, b.token);
      expect(a.token, isNot(c.token));
      expect(a.token, startsWith('x'));
      expect(a.paperId, isNull);
    });

    test('a paper id that is not numeric still round-trips', () {
      final payload = OmQrPayload.forPaper('abc-1', total: 25, setIndex: 1);
      expect(OmQrPayload.parse(payload.text)!.token, payload.token);
    });

    test('foreign or damaged text is rejected', () {
      for (final text in [
        '',
        'hello',
        'td1:p7:30',
        'td1:p7:0:1',
        'td1:p7:101:1',
        'td1:p7:30:9',
        'td2:p7:30:1',
        'td1::30:1',
        'td1:P7:30:1',
      ]) {
        expect(OmQrPayload.parse(text), isNull, reason: text);
      }
    });

    test('base 36 round-trips a paper id', () {
      const id = 1767225600123456;
      final text = base36Encode(id);
      expect(text.length, lessThanOrEqualTo(12));
      expect(base36Decode(text), id);
      expect(base36Decode('0'), 0);
    });
  });

  group('paper matching', () {
    test('a saved-paper sheet matches by id', () {
      final payload = OmQrPayload.forPaper('p_42', total: 30, setIndex: 1);
      expect(
        payload.matchesPaper(
          paperId: 'p_42',
          title: 'Physics',
          total: 30,
          setCode: 'খ',
        ),
        isTrue,
      );
      expect(
        payload.matchesPaper(
          paperId: 'p_43',
          title: 'Physics',
          total: 30,
          setCode: 'খ',
        ),
        isFalse,
      );
    });

    test('a title-printed sheet still matches once the paper is saved', () {
      // Printed from a draft (no id): the token comes from the title, the
      // question count and the set. Saving the paper keeps the same three,
      // so the sheet is recognised afterwards.
      final payload =
          OmQrPayload.forTitle('Physics 1st', total: 50, setIndex: 2);
      expect(
        payload.matchesPaper(
          paperId: 'p_99',
          title: 'Physics 1st',
          total: 50,
          setCode: 'গ',
        ),
        isTrue,
      );
      expect(
        payload.matchesPaper(
          paperId: 'p_99',
          title: 'Physics 2nd',
          total: 50,
          setCode: 'গ',
        ),
        isFalse,
      );
      expect(
        payload.matchesPaper(
          paperId: 'p_99',
          title: 'Physics 1st',
          total: 30,
          setCode: 'গ',
        ),
        isFalse,
      );
    });

    test('set letters map to their index', () {
      expect(omrSetIndex('ক'), 0);
      expect(omrSetIndex('ঘ'), 3);
      expect(omrSetIndex('—'), -1);
      expect(omrSetIndex(null), -1);
    });
  });

  group('matrix', () {
    test('a real payload fits version 2 at level M', () {
      final payload = OmQrPayload.forPaper(
        'p_1767225600123456',
        total: 30,
        setIndex: 2,
      );
      final matrix = OmQrMatrix.encode(payload.text);
      expect(matrix, isNotNull);
      expect(matrix!.version, 2);
      expect(matrix.size, 25);
    });

    test('the three finder patterns are drawn where a reader expects them',
        () {
      final matrix = OmQrMatrix.encode('td1:p7:30:1')!;
      final size = matrix.size;
      bool finderAt(int col, int row) {
        for (var dy = 0; dy < 7; dy++) {
          for (var dx = 0; dx < 7; dx++) {
            final ring = dx == 0 || dx == 6 || dy == 0 || dy == 6;
            final core = dx >= 2 && dx <= 4 && dy >= 2 && dy <= 4;
            if (matrix.modules[row + dy][col + dx] != (ring || core)) {
              return false;
            }
          }
        }
        return true;
      }

      expect(finderAt(0, 0), isTrue);
      expect(finderAt(size - 7, 0), isTrue);
      expect(finderAt(0, size - 7), isTrue);
      // Timing pattern alternates along row 6.
      expect(matrix.modules[6][8], isTrue);
      expect(matrix.modules[6][9], isFalse);
      // The dark module is always set.
      expect(matrix.modules[size - 8][8], isTrue);
    });

    test('the smallest version that fits is used', () {
      expect(OmQrMatrix.encode('td1:p7:10:1')!.version, 1);
      expect(OmQrMatrix.encode('td1:${'z' * 8}:30:1')!.version, 2);
    });

    test('text that cannot fit version 4 is rejected, not truncated', () {
      expect(OmQrMatrix.encode('x' * 400), isNull);
    });
  });

  group('reed-solomon', () {
    test('a clean block passes untouched', () {
      final data = List<int>.generate(16, (i) => (i * 7 + 3) & 0xFF);
      final block = [...data, ...reedSolomonEncode(data, 10)];
      expect(reedSolomonCorrect(block, 10), isTrue);
      expect(block, [...data, ...reedSolomonEncode(data, 10)]);
    });

    test('three corrupted bytes are found and repaired', () {
      final data = List<int>.generate(28, (i) => (i * 11 + 5) & 0xFF);
      final clean = [...data, ...reedSolomonEncode(data, 16)];
      final damaged = List<int>.of(clean);
      for (final index in [0, 7, 21]) {
        damaged[index] ^= 0x5A;
      }
      expect(reedSolomonCorrect(damaged, 16), isTrue);
      expect(damaged, clean);
    });

    test('damage beyond the code\'s strength is reported, not forced', () {
      final data = List<int>.generate(28, (i) => (i * 3 + 1) & 0xFF);
      final clean = [...data, ...reedSolomonEncode(data, 16)];
      final damaged = List<int>.of(clean);
      // Sixteen errors is twice what level M can repair here: the locator's
      // degree gives it away, so the block must be reported as unreadable
      // rather than repaired into a different, plausible-looking message.
      for (var i = 0; i < 16; i++) {
        damaged[i * 2] ^= 0x33;
      }
      expect(reedSolomonCorrect(damaged, 16), isFalse);
    });
  });

  group('reader', () {
    OmQrPayload payload() =>
        OmQrPayload.forPaper('p_1767225600123456', total: 30, setIndex: 2);

    test('a clean print reads back exactly', () {
      final p = payload();
      final matrix = OmQrMatrix.encode(p.text)!;
      final pixels = rasterize(matrix);
      final side = (OmQrLayout.size).ceil() + 4;
      final read = OmQrReader.read(
        pixels,
        side,
        side,
        homographyFor(),
      );
      expect(read?.text, p.text);
    });

    test('low-contrast print and a two-pixel offset still read', () {
      final p = payload();
      final matrix = OmQrMatrix.encode(p.text)!;
      final pixels = rasterize(
        matrix,
        inkLuma: 150,
        paperLuma: 205,
        padLeft: 2,
        padTop: 2,
      );
      final side = OmQrLayout.size.ceil() + 6;
      final read = OmQrReader.read(
        pixels,
        side,
        side,
        homographyFor(padLeft: 2, padTop: 2),
      );
      expect(read?.text, p.text);
    });

    test('a twice-resolution scan reads', () {
      final p = payload();
      final matrix = OmQrMatrix.encode(p.text)!;
      final pixels = rasterize(matrix, scale: 2);
      final side = (OmQrLayout.size * 2).ceil() + 4;
      final read = OmQrReader.read(
        pixels,
        side,
        side,
        homographyFor(scale: 2),
      );
      expect(read?.text, p.text);
    });

    test('a smudged print is repaired by the error correction', () {
      final p = payload();
      final matrix = OmQrMatrix.encode(p.text)!;
      // Flip three data modules — several codewords' worth of damage.
      final flips = <(int, int)>[(12, 14), (16, 9), (20, 5)];
      final pixels = rasterize(matrix, flip: flips);
      final side = OmQrLayout.size.ceil() + 4;
      final read = OmQrReader.read(
        pixels,
        side,
        side,
        homographyFor(),
      );
      expect(read?.text, p.text);
    });

    test('blank paper reads as no code', () {
      final side = OmQrLayout.size.ceil() + 4;
      final blank = Uint8List(side * side)..fillRange(0, side * side, 235);
      expect(OmQrReader.read(blank, side, side, homographyFor()), isNull);
    });

    test('a block outside the photo reads as no code', () {
      final p = payload();
      final matrix = OmQrMatrix.encode(p.text)!;
      final pixels = rasterize(matrix);
      final side = OmQrLayout.size.ceil() + 4;
      // Homography that pushes everything off the edge.
      expect(
        OmQrReader.read(pixels, side, side, [1, 0, 4000, 0, 1, 4000, 0, 0]),
        isNull,
      );
    });
  });

  group('placement', () {
    test('the block stays inside the printable page', () {
      final rect = OmQrLayout.pageRect;
      expect(rect.left, greaterThanOrEqualTo(OMrGeometry.margin));
      expect(
        rect.right,
        lessThanOrEqualTo(OMrGeometry.pageW - OMrGeometry.margin),
      );
      // As deep inside the printable area as the corner marks themselves.
      final markTop = OMrGeometry.markTopLeft(1)[1];
      expect(rect.top, greaterThanOrEqualTo(markTop));
      expect(rect.width, rect.height);
    });

    test('no corner mark falls inside the block', () {
      for (var i = 0; i < 4; i++) {
        final topLeft = OMrGeometry.markTopLeft(i);
        final mark = Rect.fromLTWH(
          topLeft[0],
          topLeft[1],
          OMrGeometry.markSize,
          OMrGeometry.markSize,
        );
        expect(OmQrLayout.pageRect.overlaps(mark), isFalse, reason: 'mark $i');
      }
    });

    test('the block clears the question grid, identity panels and set box',
        () {
      final rect = OmQrLayout.pageRect;
      for (final total in [25, 30, 50, 100]) {
        final geo = OMrGeometry(total);
        // Question boxes start at questionsTop; the block ends above them.
        expect(rect.bottom, lessThanOrEqualTo(OMrGeometry.questionsTop));
        for (var column = 0; column < geo.questionColumns; column++) {
          final box = Rect.fromLTWH(
            geo.columnX(column),
            OMrGeometry.questionsTop,
            geo.questionWidth,
            geo.questionsBottom - OMrGeometry.questionsTop,
          );
          expect(rect.overlaps(box), isFalse, reason: '$total Q col $column');
        }
        // Identity panels and the set box sit far below the header.
        expect(rect.bottom, lessThan(geo.identityTop));
        expect(rect.bottom, lessThan(geo.setTop));
      }
    });

    test('the orientation probes never sample the block', () {
      final rect = OmQrLayout.pageRect;
      for (final total in [25, 30, 50, 100]) {
        final geo = OMrGeometry(total);
        final gridH = geo.perColumn * OMrGeometry.rowH;
        final half = gridH * 0.5;
        final probeY = OMrGeometry.questionsTop +
            (half < 60 ? 60 : (half > 240 ? 240 : half));
        // Top probe: a 24 px disc in the middle of the question grid.
        final top = Rect.fromCircle(
          center: Offset(OMrGeometry.pageW / 2, probeY),
          radius: 24,
        );
        // Bottom probe: the same disc over the signature space.
        final bottom = Rect.fromCircle(
          center: Offset(OMrGeometry.pageW / 2, 2189),
          radius: 24,
        );
        expect(rect.overlaps(top), isFalse, reason: '$total Q top probe');
        expect(rect.overlaps(bottom), isFalse, reason: '$total Q bottom probe');
      }
    });
  });
}
