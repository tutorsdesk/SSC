import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:tutors_desk/services/omr/omr_geometry.dart';
import 'package:tutors_desk/services/omr/omr_scanner.dart';

// ════════════════════════════════════════════════════════════════════
// Synthetic OMR pipeline test.
//
// A full OMR page is rasterised with [OMrGeometry] (corner marks, question
// bubbles, digit panels, set box), warped through a known homography into a
// fake photo, and OMrScanner.scan is expected to read back exactly what was
// filled in. This validates corner detection, homography solving,
// rotation disambiguation and bubble sampling together.
// ════════════════════════════════════════════════════════════════════

img.Image _canvas(int w, int h, int v) {
  final im = img.Image(width: w, height: h, numChannels: 4);
  final px = im.getBytes();
  final byte = v.toUnsigned(8);
  for (var i = 0; i < w * h; i++) {
    px[i * 4] = byte;
    px[i * 4 + 1] = byte;
    px[i * 4 + 2] = byte;
    px[i * 4 + 3] = 255;
  }
  return im;
}

void _fillRect(img.Image im, int x0, int y0, int ww, int hh, int gray) {
  final px = im.getBytes();
  for (var y = y0; y < y0 + hh; y++) {
    for (var x = x0; x < x0 + ww; x++) {
      if (x < 0 || y < 0 || x >= im.width || y >= im.height) continue;
      final i = (y * im.width + x) * 4;
      px[i] = gray;
      px[i + 1] = gray;
      px[i + 2] = gray;
    }
  }
}

void _fillDisk(img.Image im, int cx, int cy, double rad, int gray) {
  final px = im.getBytes();
  final ri = rad.ceil();
  for (var dy = -ri; dy <= ri; dy++) {
    for (var dx = -ri; dx <= ri; dx++) {
      if (dx * dx + dy * dy > rad * rad) continue;
      final x = cx + dx, y = cy + dy;
      if (x < 0 || y < 0 || x >= im.width || y >= im.height) continue;
      final i = (y * im.width + x) * 4;
      px[i] = gray;
      px[i + 1] = gray;
      px[i + 2] = gray;
    }
  }
}

void _ring(img.Image im, int cx, int cy, double rad, double stroke, int gray) {
  final px = im.getBytes();
  final outer = rad + stroke / 2;
  final ri = outer.ceil();
  for (var dy = -ri; dy <= ri; dy++) {
    for (var dx = -ri; dx <= ri; dx++) {
      final d = math.sqrt(dx * dx + dy * dy);
      if (d > outer || d < rad - stroke / 2) continue;
      final x = cx + dx, y = cy + dy;
      if (x < 0 || y < 0 || x >= im.width || y >= im.height) continue;
      final i = (y * im.width + x) * 4;
      px[i] = gray;
      px[i + 1] = gray;
      px[i + 2] = gray;
    }
  }
}

/// The printed option letter inside an empty bubble — a sparse dark cluster
/// (~10% ink in the sampling disc), exactly what the real sheet prints.
void _letterBlob(img.Image im, int cx, int cy, int gray) {
  final px = im.getBytes();
  for (var dy = -5; dy <= 5; dy++) {
    for (var dx = -3; dx <= 3; dx++) {
      if ((dx * 3 + dy * 5).abs() % 5 != 0) continue;
      final x = cx + dx, y = cy + dy;
      if (x < 0 || y < 0 || x >= im.width || y >= im.height) continue;
      final i = (y * im.width + x) * 4;
      px[i] = gray;
      px[i + 1] = gray;
      px[i + 2] = gray;
    }
  }
}

/// A tutor's red pen stroke — an annotation in the page margin, not print.
///
/// Deliberately thin and ragged (three short strokes, not a filled block):
/// a clean rectangle in a corner quadrant could otherwise be mistaken for
/// a corner mark.
void _redScribble(img.Image im, int x, int y, int len) {
  final px = im.getBytes();
  for (var pass = 0; pass < 3; pass++) {
    for (var i = 0; i < len; i++) {
      for (var t = 0; t < 3; t++) {
        final xx = x + i;
        final yy = y + pass * 9 + (i ~/ 7) % 2 + t;
        if (xx < 0 || yy < 0 || xx >= im.width || yy >= im.height) continue;
        final k = (yy * im.width + xx) * 4;
        px[k] = 210;
        px[k + 1] = 40;
        px[k + 2] = 50;
      }
    }
  }
}

void _strokeRect(img.Image im, int x, int y, int w, int h, int t, int gray) {
  final px = im.getBytes();
  void line(int x0, int y0, int x1, int y1) {
    for (var i = 0; i < t; i++) {
      for (var j = x0; j <= x1; j++) {
        final yy = y0 + i;
        if (j < 0 || yy < 0 || j >= im.width || yy >= im.height) continue;
        final k = (yy * im.width + j) * 4;
        px[k] = gray;
        px[k + 1] = gray;
        px[k + 2] = gray;
      }
    }
  }

  line(x, y, x + w, y);
  line(x, y + h, x + w, y + h);
  line(x, y, x, y + h);
  line(x + w, y, x + w, y + h);
}

/// Rasterises one OMR page from [OMrGeometry].
///
/// [answers] is the option index per question (-1 = blank). Questions listed
/// in [doubles] are double-marked with the given option pair.
img.Image _buildOmPage({
  required int total,
  required List<int> answers,
  Map<int, List<int>> doubles = const {},
  String roll = '',
  String registration = '',
  String subject = '',
  int setOption = -1,
  // Printed rim thickness in page px. The real sheet prints a ~2 px
  // stroke; a thicker one is how a worn or over-inked print looks, and it
  // must never read as a filled bubble.
  int rimStroke = 2,
}) {
  final geo = OMrGeometry(total);
  final im = _canvas(OMrGeometry.pageW.round(), OMrGeometry.pageH.round(), 255);
  final r = OMrGeometry.bubbleRadiusPx;

  for (var i = 0; i < 4; i++) {
    final t = OMrGeometry.markTopLeft(i);
    _fillRect(
      im,
      t[0].round(),
      t[1].round(),
      OMrGeometry.markSize.round(),
      OMrGeometry.markSize.round(),
      26,
    );
  }

  for (var no = 1; no <= total; no++) {
    final filled = <int>{
      if (answers[no - 1] >= 0) answers[no - 1],
      ...?doubles[no - 1],
    };
    for (var o = 0; o < 4; o++) {
      final p = geo.questionBubble(no, o);
      final x = p.dx.round(), y = p.dy.round();
      _ring(im, x, y, r, rimStroke.toDouble(), 90);
      if (filled.contains(o)) {
        _fillDisk(im, x, y, r * 0.82, 20);
      } else {
        _letterBlob(im, x, y, 60);
      }
    }
  }

  void digitPanel(int panel, int cols, String digits) {
    for (var c = 0; c < cols; c++) {
      for (var d = 0; d < 10; d++) {
        final p = geo.digitBubble(panel, c, d);
        final x = p.dx.round(), y = p.dy.round();
        _ring(im, x, y, r, rimStroke.toDouble(), 90);
        if (c < digits.length && digits[c] == '$d') {
          _fillDisk(im, x, y, r * 0.82, 20);
        } else {
          _letterBlob(im, x, y, 60);
        }
      }
    }
  }

  digitPanel(0, 6, roll);
  digitPanel(1, 10, registration);
  digitPanel(2, 3, subject);

  for (var o = 0; o < 4; o++) {
    final p = geo.setBubble(o);
    final x = p.dx.round(), y = p.dy.round();
    _ring(im, x, y, r, rimStroke.toDouble(), 90);
    if (setOption == o) {
      _fillDisk(im, x, y, r * 0.82, 20);
    } else {
      _letterBlob(im, x, y, 60);
    }
  }

  // Printed structure: each question sits in its own box and the identity
  // panels are framed — the scanner's orientation probe distinguishes the
  // grid band from the blank bottom edge through exactly this structure,
  // so the synthetic sheet must carry it.
  for (var no = 1; no <= total; no++) {
    final i = no - 1;
    final col = (i / geo.perColumn).floor();
    final row = i % geo.perColumn;
    _strokeRect(
      im,
      geo.columnX(col).round(),
      (OMrGeometry.questionsTop +
              OMrGeometry.boxHeaderH +
              row * OMrGeometry.rowH)
          .round(),
      geo.questionWidth.round(),
      OMrGeometry.rowH.round(),
      2,
      90,
    );
  }
  for (final panel in <List<double>>[
    [geo.rollPanelX, geo.rollPanelW],
    [geo.registrationPanelX, geo.registrationPanelW],
    [geo.subjectPanelX, geo.subjectPanelW],
  ]) {
    final x = panel[0].round(), pw = panel[1].round();
    final y = geo.identityTop.round();
    _strokeRect(im, x, y, pw, OMrGeometry.panelH.round(), 2, 90);
    // Label line above the digit rows.
    _fillRect(im, x + 6, y + 5, pw - 12, 4, 60);
  }
  return im;
}

/// Where the sheet's ink moves to on its way to the camera: a slight
/// barrel pull towards the page centre plus a page-curl wave across the
/// width. Neither is something a projective 4-corner fit can absorb, so the
/// panels between the marks end up a few pixels off the global fit — which
/// is exactly the residual the per-panel refinement has to undo.
Offset _curlAt(Offset p) {
  final u = p.dx / OMrGeometry.pageW - 0.5;
  final v = p.dy / OMrGeometry.pageH - 0.5;
  final r2 = u * u + v * v;
  return Offset(
    -u * r2 * 20 + 1.5 * math.sin(2 * math.pi * v),
    -v * r2 * 20 + 4.0 * math.sin(2 * math.pi * u),
  );
}

/// Rasterises [page] as if it had curled: each output pixel takes the source
/// pixel whose content moved onto it.
img.Image _curlPage(img.Image page) {
  final out = _canvas(page.width, page.height, 255);
  final po = out.getBytes();
  final pp = page.getBytes();
  for (var y = 0; y < page.height; y++) {
    for (var x = 0; x < page.width; x++) {
      final d = _curlAt(Offset(x.toDouble(), y.toDouble()));
      final sx = (x - d.dx).round();
      final sy = (y - d.dy).round();
      if (sx < 0 || sy < 0 || sx >= page.width || sy >= page.height) continue;
      final s = (sy * page.width + sx) * 4;
      final t = (y * page.width + x) * 4;
      po[t] = pp[s];
      po[t + 1] = pp[s + 1];
      po[t + 2] = pp[s + 2];
    }
  }
  return out;
}

/// A soft round luma change in photo space: positive is glare, negative is
/// shadow. The falloff is quadratic, so a corner mark keeps its shape but
/// loses (or gains) contrast unevenly across it.
void _lumaSpot(img.Image im, Offset at, double radius, int delta) {
  final px = im.getBytes();
  final ri = radius.ceil();
  final cx = at.dx.round(), cy = at.dy.round();
  for (var dy = -ri; dy <= ri; dy++) {
    final y = cy + dy;
    if (y < 0 || y >= im.height) continue;
    for (var dx = -ri; dx <= ri; dx++) {
      final x = cx + dx;
      if (x < 0 || x >= im.width) continue;
      final d = math.sqrt((dx * dx + dy * dy).toDouble()) / radius;
      if (d >= 1) continue;
      final f = (1 - d) * (1 - d);
      final i = (y * im.width + x) * 4;
      for (var c = 0; c < 3; c++) {
        final v = (px[i + c] + delta * f).round();
        px[i + c] = v < 0 ? 0 : (v > 255 ? 255 : v);
      }
    }
  }
}

/// Scatters the page pixels through homography [h] into a pw×ph photo.
img.Image _warp(img.Image page, List<double> h, int pw, int ph) {
  // A real photo shows the desk around the sheet; a pure-white frame
  // fuses with the paper in the scanner's paper mask and trips the
  // cut-off check on rotated shots.
  final out = _canvas(pw, ph, 128);
  final po = out.getBytes();
  final pp = page.getBytes();
  for (var y = 0; y < page.height; y++) {
    for (var x = 0; x < page.width; x++) {
      final w = h[6] * x + h[7] * y + 1;
      final px = ((h[0] * x + h[1] * y + h[2]) / w).round();
      final py = ((h[3] * x + h[4] * y + h[5]) / w).round();
      if (px < 0 || py < 0 || px >= pw || py >= ph) continue;
      final s = (y * page.width + x) * 4;
      final d = (py * pw + px) * 4;
      po[d] = pp[s];
      po[d + 1] = pp[s + 1];
      po[d + 2] = pp[s + 2];
      po[d + 3] = 255;
    }
  }
  return out;
}

/// Multiplies a photo's RGB by a left-to-right light falloff (shadow on the
/// left, full light on the right), like a window or a hand over the sheet.
void _shadeLeftToRight(img.Image im, double minLight) {
  final bytes = im.getBytes();
  final w = im.width;
  for (var y = 0; y < im.height; y++) {
    for (var x = 0; x < w; x++) {
      final f = minLight + (1 - minLight) * (x / (w - 1));
      final i = (y * w + x) * 4;
      for (var c = 0; c < 3; c++) {
        bytes[i + c] = math.min(255, (bytes[i + c] * f).round());
      }
    }
  }
}

List<Offset> _pageMarks() => [
      OMrGeometry.markCenter(0),
      OMrGeometry.markCenter(1),
      OMrGeometry.markCenter(2),
      OMrGeometry.markCenter(3),
    ];

/// Every question bubble centre — a dot screen keeps clear of them so it can
/// never fake ink inside a blank bubble.
List<Offset> _bubbleCentres(OMrGeometry geo) {
  final out = <Offset>[];
  for (var no = 1; no <= geo.total; no++) {
    for (var o = 0; o < 4; o++) {
      out.add(geo.questionBubble(no, o));
    }
  }
  return out;
}

/// Paints a dot screen over the page band [yTop]..[yBottom]: [size]×[size]
/// page px squares of [gray] on a [period] px lattice, skipping every dot
/// that starts within [clearPx] of a [keepClear] point.
///
/// Printed sheets carry ruling and shading of their own outside the question
/// grid; this reproduces one such printed band.
void _dotBand(
  img.Image im, {
  required double yTop,
  required double yBottom,
  required int period,
  required int size,
  required int gray,
  List<Offset> keepClear = const [],
  double clearPx = 22,
}) {
  for (var y = yTop.round(); y < yBottom; y += period) {
    for (var x = 0; x < im.width; x += period) {
      var skip = false;
      for (final c in keepClear) {
        if ((c.dx - x).abs() < clearPx && (c.dy - y).abs() < clearPx) {
          skip = true;
          break;
        }
      }
      if (!skip) _fillRect(im, x, y, size, size, gray);
    }
  }
}

/// Score the all-four-marks candidate (mask 15) got while turned [rot] × 90°
/// clockwise — read from the alignment probe log — or null when a shape gate
/// had already rejected that pairing.
double? _probeScore(OmScanResult res, int rot) {
  final log = res.debug?['set0_probe'];
  if (log is! String) return null;
  final m = RegExp('(?:^| )m15 r$rot ([0-9.]+)').firstMatch(log);
  return m == null ? null : double.parse(m.group(1)!);
}

/// One scan's alignment vote: the chosen rotation plus the probe numbers
/// that decided it.
class _Vote {
  final int rot;
  final double gridVar;
  final double gridInk;
  final double blankVar;
  final double idVar;
  const _Vote(this.rot, this.gridVar, this.gridInk, this.blankVar, this.idVar);
}

/// Parses the vote out of the scan's diagnostics entry
/// (`rot=0 … g<gridVar>/<gridInk> b<blankVar> i<identityVar>`, with a `!id`
/// suffix when the identity guard voted against the candidate).
_Vote? _alignVote(OmScanResult res) {
  final raw = res.debug?['alignProbe'];
  if (raw is! String) return null;
  final rot = RegExp(r'rot=([0-9])').firstMatch(raw);
  final grid = RegExp(r'g([0-9.]+)/([0-9.]+)').firstMatch(raw);
  final blank = RegExp(r'b([0-9.]+)').firstMatch(raw);
  final ident = RegExp(r'i([0-9.]+)').firstMatch(raw);
  if (rot == null || grid == null || blank == null || ident == null) {
    return null;
  }
  return _Vote(
    int.parse(rot.group(1)!),
    double.parse(grid.group(1)!),
    double.parse(grid.group(2)!),
    double.parse(blank.group(1)!),
    double.parse(ident.group(1)!),
  );
}

void main() {
  const total = 30;
  final answers = List<int>.generate(total, (i) => i % 4);
  answers[4] = -1; // q5 blank
  answers[9] = -1; // q10 blank
  final doubles = {
    8: [0, 1],
  }; // q9 double-marked
  answers[8] = -2; // the scanner reports a double-mark as -2

  final expectedKey = List<int>.generate(
    total,
    (i) => (i == 4 || i == 9) ? 0 : i % 4,
  );

  group('geometry', () {
    test('bubble layout stays sane for every sheet size', () {
      for (final t in [1, 5, 10, 25, 26, 30, 50, 75, 99, 100]) {
        final g = OMrGeometry(t);
        for (var no = 1; no <= t; no++) {
          for (var o = 0; o < 4; o++) {
            final p = g.questionBubble(no, o);
            expect(p.dx, greaterThan(OMrGeometry.margin - 1));
            expect(p.dx, lessThan(OMrGeometry.pageW - OMrGeometry.margin + 1));
            expect(p.dy, greaterThan(OMrGeometry.questionsTop));
            expect(p.dy, lessThan(g.questionsBottom));
          }
        }
        // Adjacent bubbles in a row must not overlap.
        final a = g.questionBubble(1, 0);
        final b = g.questionBubble(1, 1);
        expect(
          (b.dx - a.dx).abs(),
          greaterThan(2 * OMrGeometry.bubbleRadiusPx),
        );
        // Identity panels below the question grid.
        expect(g.identityTop, greaterThan(g.questionsBottom));
        expect(
          g.identityBottom,
          lessThan(OMrGeometry.pageH - OMrGeometry.margin),
        );
        expect(
          g.setTop + OMrGeometry.setH,
          lessThan(OMrGeometry.pageH - OMrGeometry.margin),
        );
      }
    });

    test('corner marks sit inside the page', () {
      for (var i = 0; i < 4; i++) {
        final t = OMrGeometry.markTopLeft(i);
        expect(t[0], greaterThanOrEqualTo(0));
        expect(t[1], greaterThanOrEqualTo(0));
        expect(
          t[0] + OMrGeometry.markSize,
          lessThanOrEqualTo(OMrGeometry.pageW),
        );
        expect(
          t[1] + OMrGeometry.markSize,
          lessThanOrEqualTo(OMrGeometry.pageH),
        );
      }
    });
  });

  group('homography', () {
    test('solves a known 4-point transform', () {
      final p = _pageMarks();
      // Simple: scale 0.5 + translate.
      final q = [for (final m in p) Offset(m.dx * 0.5 + 50, m.dy * 0.5 + 80)];
      final h = OMrScanner.homographyFrom4(p, q);
      expect(h, isNotNull);
      for (var i = 0; i < 4; i++) {
        final m = OMrScanner.applyHomography(h!, p[i]);
        expect((m.dx - q[i].dx).abs(), lessThan(1e-6));
        expect((m.dy - q[i].dy).abs(), lessThan(1e-6));
      }
    });
  });

  group('scan (synthetic photo)', () {
    test('upright sheet with mild perspective', () async {
      final page = _buildOmPage(
        total: total,
        answers: answers,
        doubles: doubles,
        roll: '001234',
        subject: '109',
        setOption: 1,
      );
      final h = OMrScanner.homographyFrom4(_pageMarks(), [
        const Offset(180, 260), // TL
        const Offset(1440, 200), // TR
        const Offset(220, 2010), // BL
        const Offset(1420, 1930), // BR
      ])!;
      final photo = _warp(page, h, 1600, 2200);
      final bytes = img.encodeJpg(photo, quality: 92);

      final res = await OMrScanner.scan(bytes, total: total);
      expect(res.ok, isTrue, reason: res.error);
      final correctedAnswers = List<int>.of(res.answers)..[4] = expectedKey[4];
      final corrected = res.corrected(
        answers: correctedAnswers,
        roll: '999999',
      );
      expect(corrected.answers[4], expectedKey[4]);
      expect(res.answers[4], -1);
      expect(corrected.correctedIndices, [4]);
      expect(corrected.inks, res.inks);
      expect(corrected.roll, '999999');
      expect(
        OMrScanner.grade(corrected, expectedKey).score,
        OMrScanner.grade(res, expectedKey).score + 1,
      );
      expect(() => res.corrected(answers: [0]), throwsArgumentError);

      expect(res.answers, answers);
      expect(res.roll, '001234');
      expect(res.subjectCode, '109');
      expect(res.setCode, 1);

      final graded = OMrScanner.grade(res, expectedKey);
      expect(graded.correct, total - 3); // 2 blank + 1 double-marked
      expect(graded.blank, 2);
      expect(graded.ambiguous, 1);
      expect(graded.wrong, 1); // double-marked counts as wrong (invalid)
      expect(graded.score, total - 3);
    });

    test('sheet rotated 90° clockwise in a landscape photo', () async {
      final page = _buildOmPage(
        total: total,
        answers: answers,
        doubles: doubles,
        roll: '001234',
        subject: '109',
        setOption: 1,
      );
      // Page TL → photo TR, TR → BR, BR → BL, BL → TL. _pageMarks() is in
      // [TL, TR, BL, BR] order, so the list below is [TR, BR, TL, BL]:
      // a cyclic photo order keeps the map an honest rotation (a non-cyclic
      // assignment folds the projective map through infinity and shreds the
      // sheet across the frame).
      final h = OMrScanner.homographyFrom4(_pageMarks(), [
        const Offset(1950, 200), // page TL → photo TR area
        const Offset(1990, 1400), // page TR → photo BR area
        const Offset(200, 150), // page BL → photo TL area
        const Offset(250, 1350), // page BR → photo BL area
      ])!;
      final photo = _warp(page, h, 2200, 1600);
      final bytes = img.encodeJpg(photo, quality: 92);

      final res = await OMrScanner.scan(bytes, total: total);
      expect(res.ok, isTrue, reason: res.error);
      expect(res.answers, answers);
      expect(res.roll, '001234');
      expect(res.setCode, 1);
    });

    test('sheet rotated 90° counter-clockwise in a landscape photo', () async {
      final page = _buildOmPage(
        total: total,
        answers: answers,
        doubles: doubles,
        roll: '001234',
        registration: '1234567890',
        subject: '109',
        setOption: 1,
      );
      // Page TL → photo BL, TR → TL, BR → TR, BL → BR: the sheet lies on its
      // left side, i.e. a phone shot stored 90° counter-clockwise. Rotating
      // the other way from the clockwise case means the winning candidate is
      // the r3 quarter-turn, not r1 — the two are different corner
      // correspondences, and only the probe decides between them.
      final h = OMrScanner.homographyFrom4(_pageMarks(), [
        const Offset(200, 1350), // page TL → photo BL
        const Offset(250, 150), // page TR → photo TL
        const Offset(1950, 1400), // page BL → photo BR
        const Offset(1990, 200), // page BR → photo TR
      ])!;
      final photo = _warp(page, h, 2200, 1600);
      final bytes = img.encodeJpg(photo, quality: 92);

      final res = await OMrScanner.scan(bytes, total: total);
      expect(res.ok, isTrue, reason: res.error);
      // Every read must come back upright: the answers, and the printed
      // Roll / Registration / Subject / Set panels that sit in the header.
      expect(res.answers, answers);
      expect(res.roll, '001234');
      expect(res.registration, '1234567890');
      expect(res.subjectCode, '109');
      expect(res.setCode, 1);
      // The sheet snapped upright: the winning alignment vote is a quarter
      // turn (never the sideways 0° reading), which is what makes the digits
      // and the bubbles sample their printed positions in a landscape frame.
      final vote = _alignVote(res);
      expect(vote, isNotNull);
      expect(vote!.rot % 2, 1);
      // The result carries the quarter turn it straightened the sheet by.
      expect(res.alignRotation, 3);
    });

    test('sideways scanner crop of a landscape page reads upright', () async {
      // The document scanner hands back a landscape page for a sheet scanned
      // on its side: the crop holds the whole sheet, just turned a quarter.
      // That used to be rejected as "only part of the sheet", because the
      // coverage gate compared the crop's long side with A4's short side.
      final page = _buildOmPage(
        total: total,
        answers: answers,
        doubles: doubles,
        roll: '001234',
        registration: '1234567890',
        subject: '109',
        setOption: 1,
      );
      // Page TL → photo TR, TR → BR, BL → TL, BR → BL: a clockwise quarter
      // turn, in cyclic order so the map stays a real rotation.
      final h = OMrScanner.homographyFrom4(_pageMarks(), [
        const Offset(2850, 150), // page TL → photo TR area
        const Offset(2800, 2000), // page TR → photo BR area
        const Offset(150, 120), // page BL → photo TL area
        const Offset(200, 1960), // page BR → photo BL area
      ])!;
      final photo = _warp(page, h, 3000, 2121);
      final bytes = img.encodeJpg(photo, quality: 92);

      final res = await OMrScanner.scan(bytes, total: total, rectified: true);
      expect(res.ok, isTrue, reason: res.error);
      expect(res.answers, answers);
      expect(res.roll, '001234');
      expect(res.registration, '1234567890');
      expect(res.subjectCode, '109');
      expect(res.setCode, 1);
      expect(res.alignRotation % 2, 1);
    });

    test('rotationOf reads the quarter turn back from the homography', () {
      // A portrait-shaped sheet in a portrait-shaped photo, turned by 0..3
      // quarter turns. The helper reports which way the sheet was lying, so a
      // read can be traced (and the review screen can say "straightened")
      // without re-running the vote.
      const tl = Offset(200, 150);
      const tr = Offset(1500, 200);
      const br = Offset(1450, 2350);
      const bl = Offset(250, 2300);
      // Photo corner each page corner lands on, at quarter turn `turn`.
      final corners = [tl, tr, br, bl];
      Offset pick(int i, int turn) => corners[(i + turn) % 4];
      List<Offset> at(int turn) =>
          [pick(0, turn), pick(1, turn), pick(3, turn), pick(2, turn)];

      for (var turn = 0; turn < 4; turn++) {
        final hom = OMrScanner.homographyFrom4(_pageMarks(), at(turn))!;
        expect(OMrScanner.rotationOf(hom), turn, reason: 'turn $turn');
      }
    });

    test('sheet rotated 180° in a portrait photo', () async {
      final page = _buildOmPage(
        total: total,
        answers: answers,
        doubles: doubles,
        roll: '001234',
        subject: '109',
        setOption: 1,
      );
      // Page TL → photo BR, TR → BL, BL → TR, BR → TL.
      final h = OMrScanner.homographyFrom4(_pageMarks(), [
        const Offset(1420, 1930), // page TL → photo BR
        const Offset(200, 1950), // page TR → photo BL
        const Offset(1440, 250), // page BL → photo TR
        const Offset(180, 260), // page BR → photo TL
      ])!;
      final photo = _warp(page, h, 1600, 2200);
      final bytes = img.encodeJpg(photo, quality: 92);

      final res = await OMrScanner.scan(bytes, total: total);
      expect(res.ok, isTrue, reason: res.error);
      expect(res.answers, answers);
      expect(res.roll, '001234');
      expect(res.subjectCode, '109');
      expect(res.setCode, 1);
    });
  });

  group('orientation probe', () {
    test('printed ink, not student ink, decides which side is the top',
        () async {
      final page = _buildOmPage(
        total: total,
        answers: answers,
        doubles: doubles,
        roll: '001234',
        subject: '109',
        setOption: 1,
      );
      final geo = OMrGeometry(total);
      // The luma-variance probe can only orient a sheet whose bottom strip
      // is *less* structured than its grid band, so on a plain page it
      // alone picks the rotation. A real sheet's blank bottom carries
      // printed ruling too, and that ties the variance vote — after which
      // only the structure-ink probe knows which end carries the grid.
      // Reproduce it: a dot screen over the grid band (20 % ink, above the
      // 15 % the probe needs) and a slightly denser-ink screen over the
      // blank bottom strip (~11 %, below that floor) tuned to carry
      // comparable luma variance. With the structure mask left empty every
      // candidate read 0 ink at both ends and the 180° vote fell back to
      // iteration order.
      final gridHalf = geo.perColumn * OMrGeometry.rowH * 0.5;
      final probeY = OMrGeometry.questionsTop +
          (gridHalf < 60 ? 60 : (gridHalf > 240 ? 240 : gridHalf));
      _dotBand(
        page,
        yTop: probeY - 45,
        yBottom: probeY + 45,
        period: 9,
        size: 4,
        gray: 90,
        keepClear: _bubbleCentres(geo),
      );
      _dotBand(
        page,
        yTop: 2189 - 45,
        yBottom: 2189 + 45,
        period: 14,
        size: 4,
        gray: 0,
      );

      List<double> shotH(List<Offset> corners) =>
          OMrScanner.homographyFrom4(_pageMarks(), corners)!;

      Future<OmScanResult> shot(List<double> h) async {
        final photo = _warp(page, h, 1600, 2200);
        return OMrScanner.scan(
          img.encodeJpg(photo, quality: 92),
          total: total,
        );
      }

      final upright = await shot(shotH(const [
        Offset(180, 260), // TL
        Offset(1440, 200), // TR
        Offset(220, 2010), // BL
        Offset(1420, 1930), // BR
      ]));
      expect(upright.ok, isTrue, reason: upright.error);
      expect(
        upright.answers,
        answers,
        reason: 'upright read with rot=${_alignVote(upright)?.rot} — '
            'probe ${upright.debug?['set0_probe']}',
      );
      expect(upright.roll, '001234');

      // Page TL → photo BR, TR → BL, BL → TR, BR → TL: the sheet lies
      // upside down in the frame.
      final upsideDown = await shot(shotH(const [
        Offset(1420, 1930),
        Offset(200, 1950),
        Offset(1440, 250),
        Offset(180, 260),
      ]));
      expect(upsideDown.ok, isTrue, reason: upsideDown.error);
      expect(
        upsideDown.answers,
        answers,
        reason: 'upside down read with rot=${_alignVote(upsideDown)?.rot} — '
            'probe ${upsideDown.debug?['set0_probe']}',
      );
      expect(upsideDown.roll, '001234');

      // The grid side must score strictly better than the same fit turned
      // 180° in both photos. A pairing that a shape gate rejected outright
      // is absent from the log and needs no score to lose.
      final upOwn = _probeScore(upright, 0);
      final upTwin = _probeScore(upright, 2);
      if (upOwn != null && upTwin != null) {
        expect(
          upOwn,
          lessThan(upTwin),
          reason: 'upright scored $upOwn against the 180° twin $upTwin',
        );
      }
      final downOwn = _probeScore(upsideDown, 2);
      final downTwin = _probeScore(upsideDown, 0);
      expect(downOwn, isNotNull, reason: 'no 180° candidate in the log');
      if (downOwn != null && downTwin != null) {
        expect(
          downOwn,
          lessThan(downTwin),
          reason: 'upside down scored $downOwn against the 180° twin '
              '$downTwin',
        );
      }
    });

    // The field bug this guards: a 30-question sheet prints two columns in
    // the left two thirds of the page, so the top-right quadrant is blank
    // paper. The old fixed probes all sat in that quadrant's reach, and a
    // 180°-flipped mapping (rot = 2) could win — every corner mark still
    // locking dead centre, while the MCQ overlay landed on the middle
    // Roll / Registration / Set boxes and the identity highlights fell into
    // the blank footer.
    test('two-column sheet with a blank top-right stays upright', () async {
      final page = _buildOmPage(
        total: total,
        answers: answers,
        doubles: doubles,
        roll: '001234',
        registration: '1234567890',
        subject: '109',
        setOption: 2,
      );
      // A tutor's red note in the blank top-right margin. It is annotation,
      // not print, and must never vote on the orientation.
      _redScribble(page, 1180, 620, 130);

      final h = OMrScanner.homographyFrom4(_pageMarks(), const [
        Offset(180, 260), // TL
        Offset(1440, 200), // TR
        Offset(220, 2010), // BL
        Offset(1420, 1930), // BR
      ])!;
      final photo = _warp(page, h, 1600, 2200);
      // Uneven light across the sheet: the probe has to stay shadow-
      // invariant, not just work under perfect studio light.
      _shadeLeftToRight(photo, 0.55);

      final res = await OMrScanner.scan(
        img.encodeJpg(photo, quality: 92),
        total: total,
      );
      expect(res.ok, isTrue, reason: res.error);

      // The vote, and the evidence behind it. The grid band must be the
      // structured one: a 180° read reports those two numbers the other way
      // round, which is exactly the reported mis-orientation.
      final vote = _alignVote(res);
      expect(vote, isNotNull, reason: 'no alignment probe recorded');
      final v = vote!;
      expect(v.rot, 0, reason: 'sheet read upside down');
      expect(v.gridVar, greaterThanOrEqualTo(100)); // grid found at the top
      expect(v.gridInk, greaterThan(0.05)); // ... and it carries print
      expect(
        v.blankVar,
        lessThan(v.gridVar * 0.5),
        reason: 'the signature band read as structured as the grid',
      );
      expect(v.idVar, greaterThan(0));

      // Readouts the identity highlights are drawn from.
      expect(res.answers, answers);
      expect(res.roll, '001234');
      expect(res.registration, '1234567890');
      expect(res.subjectCode, '109');
      expect(res.setCode, 2);

      // Where the overlay draws. MCQ markers come from questionBubble(),
      // identity markers from digitBubble() — both mapped to the photo
      // through the scan's own homography, exactly as the overlay does.
      final geo = OMrGeometry(total);
      Offset at(Offset pagePt) =>
          OMrScanner.applyHomography(res.homography, pagePt);
      final firstMcq = at(geo.questionBubble(1, 0));
      final lastMcq = at(geo.questionBubble(total, 0));
      final identity = at(geo.digitBubble(0, 0, 0));
      final setBox = at(geo.setBubble(0));
      final footer = at(Offset(OMrGeometry.pageW / 2, OMrGeometry.pageH - 100));
      final workH = res.workHeight.toDouble();
      // Grid at the top, identity band in the middle, set box below it,
      // signature space at the bottom — a flipped mapping puts the grid
      // where the identity band is.
      expect(firstMcq.dy, lessThan(workH * 0.25));
      expect(lastMcq.dy, lessThan(workH * 0.55));
      expect(identity.dy, greaterThan(lastMcq.dy));
      expect(setBox.dy, greaterThan(identity.dy));
      expect(footer.dy, greaterThan(workH * 0.75));
      // Two columns: the grid (and every MCQ marker) stays left of the
      // identity band's right-hand panel.
      expect(firstMcq.dx, lessThan(res.workWidth * 0.55));
      final subjectLeftEdge = at(
        Offset(geo.subjectPanelX, geo.identityTop),
      );
      expect(lastMcq.dx, lessThan(subjectLeftEdge.dx));
    });
  });

  group('fixed scan sensitivity', () {
    // There is no ink-intensity screen: the scanner ships with these
    // defaults and the adaptive mask absorbs the lighting. Pinned so a
    // re-introduced "sensitivity" setting shows up in review instead of
    // silently drifting the read.
    test('thresholds are fixed defaults, not user settings', () {
      expect(OMrScanner.fillThreshold, 0.45);
      expect(OMrScanner.weakThreshold, 0.22);
      expect(OMrScanner.minOptionMargin, 0.15);
      // Review flags are derived from the same numbers, never from a knob.
      final nearTie = OMrScanner.classifyRow(const [0.50, 0.40, 0.02, 0.0]);
      expect(nearTie.review, isTrue);
    });
  });

  group('identity band vs signature footer', () {
    // The bug this guards: the identity band was compared against *itself*
    // reflected through the page centre, on the assumption that the
    // reflection lands on the blank signature space. It only does for very
    // short sheets. On the standard question counts it lands back on
    // printed sheet, so the check measured print against print and could
    // add its 0.5 penalty to a *correct* upright read.
    test('the reflected identity band is never blank paper', () {
      for (final t in const [20, 25, 30, 40, 50, 100]) {
        final g = OMrGeometry(t);
        for (final f in const [0.3, 0.7]) {
          final y = g.identityTop + OMrGeometry.panelH * f;
          final reflected = OMrGeometry.pageH - y;
          expect(
            reflected,
            lessThan(g.setBottom),
            reason: '${t}Q: the reflected probe y=${reflected.round()} '
                'still sits on printed sheet (the set box ends at '
                '${g.setBottom.round()}, the signature space starts below)',
          );
        }
      }
      // 30Q reflects back into the identity band it came from; 25Q / 50Q /
      // 100Q (25 rows per column) reflect into the question grid.
      final g30 = OMrGeometry(30);
      for (final f in const [0.3, 0.7]) {
        final reflected =
            OMrGeometry.pageH - (g30.identityTop + OMrGeometry.panelH * f);
        expect(reflected, greaterThanOrEqualTo(g30.identityTop));
        expect(reflected, lessThanOrEqualTo(g30.identityBottom));
      }
      final g25 = OMrGeometry(25);
      for (final f in const [0.3, 0.7]) {
        final reflected =
            OMrGeometry.pageH - (g25.identityTop + OMrGeometry.panelH * f);
        expect(reflected, greaterThanOrEqualTo(OMrGeometry.questionsTop));
        expect(reflected, lessThanOrEqualTo(g25.questionsBottom));
      }
    });

    // Upright sheets must never be penalised by the identity guard, at any
    // column count. 25Q / 50Q / 100Q print 25 rows per column, 30Q prints
    // 15 of them in two columns.
    for (final t in const [25, 30, 50, 100]) {
      test('${t}Q upright read keeps the identity band printed', () async {
        final ans = List<int>.generate(t, (i) => i % 4);
        final page = _buildOmPage(
          total: t,
          answers: ans,
          roll: '001234',
          registration: '1234567890',
          subject: '109',
          setOption: 2,
        );
        final h = OMrScanner.homographyFrom4(_pageMarks(), const [
          Offset(180, 260), // TL
          Offset(1440, 200), // TR
          Offset(220, 2010), // BL
          Offset(1420, 1930), // BR
        ])!;
        final photo = _warp(page, h, 1600, 2200);
        _shadeLeftToRight(photo, 0.55);

        final res = await OMrScanner.scan(
          img.encodeJpg(photo, quality: 92),
          total: t,
        );
        expect(res.ok, isTrue, reason: res.error);
        final align = res.debug?['alignProbe']?.toString() ?? '';
        expect(align, startsWith('rot=0'), reason: align);
        // The code's own verdict, not a re-run of its arithmetic: no `!id`
        // on the candidate that was chosen.
        expect(
          align.contains('!id'),
          isFalse,
          reason: 'the identity guard penalised an upright ${t}Q read '
              '— $align',
        );
        final vote = _alignVote(res);
        expect(vote, isNotNull, reason: align);
        final v = vote!;
        // ... and the numbers the guard decides on: a printed band, a blank
        // footer. 60 is the probe's bare-paper floor.
        expect(
          v.idVar,
          greaterThanOrEqualTo(60),
          reason: 'identity band read as bare paper (${v.idVar}) — $align',
        );
        expect(v.idVar * 2, greaterThan(v.blankVar), reason: align);

        // The read itself still comes back clean.
        expect(res.answers, ans);
        expect(res.roll, '001234');
        expect(res.registration, '1234567890');
        expect(res.subjectCode, '109');
        expect(res.setCode, 2);
      });
    }

    // The guard is not decorative: bare paper where the identity band
    // belongs, with printed structure in the signature space, is exactly
    // the end-swap it looks for — and it votes against that candidate.
    test('a bare identity band over a printed footer is penalised', () async {
      const t = 30;
      final ans = List<int>.generate(t, (i) => i % 4);
      final geo = OMrGeometry(t);
      final page = _buildOmPage(
        total: t,
        answers: ans,
        roll: '001234',
        subject: '109',
        setOption: 2,
      );
      // Rub out the printed identity panels and put print in the signature
      // space instead — the sheet read with its two ends swapped.
      _fillRect(
        page,
        0,
        geo.identityTop.round() - 4,
        page.width,
        OMrGeometry.panelH.round() + 8,
        255,
      );
      _dotBand(
        page,
        yTop: 2189 - 45,
        yBottom: 2189 + 45,
        period: 14,
        size: 4,
        gray: 0,
      );
      final h = OMrScanner.homographyFrom4(_pageMarks(), const [
        Offset(180, 260),
        Offset(1440, 200),
        Offset(220, 2010),
        Offset(1420, 1930),
      ])!;
      final photo = _warp(page, h, 1600, 2200);
      final res = await OMrScanner.scan(
        img.encodeJpg(photo, quality: 92),
        total: t,
      );
      final log = res.debug?['set0_probe']?.toString() ?? '';
      expect(
        RegExp(r'r0 [0-9.]+ g[0-9.]+/[0-9.]+ b[0-9.]+ i[0-9.]+ !id')
            .hasMatch(log),
        isTrue,
        reason: 'no identity penalty on the upright candidate — $log',
      );
    });
  });

  group('panel refinement and corner lock', () {
    const t = 30;
    final ans = List<int>.generate(t, (i) => i % 4);
    // The photo corners the rest of this file shoots with: a mild
    // perspective, the way a phone is actually held over a sheet.
    const shot = [
      Offset(180, 260), // TL
      Offset(1440, 200), // TR
      Offset(220, 2010), // BL
      Offset(1420, 1930), // BR
    ];

    test('a clean sheet keeps every panel on the global fit', () async {
      final page = _buildOmPage(
        total: t,
        answers: ans,
        roll: '001234',
        registration: '1234567890',
        subject: '109',
        setOption: 2,
      );
      final h = OMrScanner.homographyFrom4(_pageMarks(), shot)!;
      final photo = _warp(page, h, 1600, 2200);
      final res = await OMrScanner.scan(
        img.encodeJpg(photo, quality: 92),
        total: t,
      );
      expect(res.ok, isTrue, reason: res.error);
      final geo = OMrGeometry(t);
      final keys = [
        for (var col = 0; col < geo.questionColumns; col++)
          OMrScanner.mcqPanelKey(col),
        OMrScanner.panelRoll,
        OMrScanner.panelRegistration,
        OMrScanner.panelSubject,
        OMrScanner.panelSet,
      ];
      for (final key in keys) {
        expect(
          res.panelShifts.containsKey(key),
          isTrue,
          reason: 'no shift reported for $key — ${res.panelShifts}',
        );
        final s = res.panelShift(key);
        // Nothing to correct on a flat, evenly lit sheet: the refinement
        // must not invent a shift and drag a good fit off the bubbles.
        expect(s.dx.abs(), lessThanOrEqualTo(2.0), reason: '$key dx ${s.dx}');
        expect(s.dy.abs(), lessThanOrEqualTo(2.0), reason: '$key dy ${s.dy}');
      }
      // The shifts are inspectable from the diagnostics, too.
      expect(
        res.inkDiag?.any((l) => l.startsWith('panels ')) ?? false,
        isTrue,
        reason: '${res.inkDiag?.take(2)}',
      );
      expect(res.debug?['recenter']?.toString() ?? '', startsWith('ok 4/4'));
      expect(res.answers, ans);
      expect(res.roll, '001234');
      expect(res.registration, '1234567890');
      expect(res.subjectCode, '109');
      expect(res.setCode, 2);
    });

    // A curled sheet with glare over the top-left mark and shadow under the
    // bottom-right one: the two things that used to put a mark's centre off
    // and drag the whole grid with it. Every panel still has to land on its
    // printed bubbles.
    test('curled sheet under glare and shadow still reads exactly', () async {
      final page = _buildOmPage(
        total: t,
        answers: ans,
        roll: '001234',
        registration: '1234567890',
        subject: '109',
        setOption: 2,
      );
      final hTrue = OMrScanner.homographyFrom4(_pageMarks(), shot)!;
      final photo = _warp(_curlPage(page), hTrue, 1600, 2200);
      _lumaSpot(photo, shot[0], 260, 55); // glare over TL
      _lumaSpot(photo, shot[3], 300, -80); // shadow under BR

      final res = await OMrScanner.scan(
        img.encodeJpg(photo, quality: 92),
        total: t,
      );
      expect(res.ok, isTrue, reason: res.error);
      expect(res.answers, ans);
      expect(res.roll, '001234');
      expect(res.registration, '1234567890');
      expect(res.subjectCode, '109');
      expect(res.setCode, 2);
      // All four marks were re-centred on their own squares, not just
      // thresholded once for the whole page.
      expect(
        res.debug?['recenter']?.toString() ?? '',
        startsWith('ok 4/4'),
        reason: '${res.debug?['recenter']}',
      );

      // Where the curl actually put each bubble, and what the sampler's
      // mapping predicts for it. Every panel must sit within a fraction of
      // the printed radius (16.7 page px) of the true centre — with the
      // measured shift applied, never further off than without it.
      //
      // The scan reports its homography in *work-grid* pixels (the photo
      // resampled to the sheet's 2339 px height), while [hTrue] maps the
      // page into the 1600×2200 photo, so the truth has to be brought onto
      // the same grid before the two can be compared.
      final geo = OMrGeometry(t);
      final toWork = res.workHeight / 2200.0;
      Offset trueAt(Offset p) =>
          OMrScanner.applyHomography(hTrue, p + _curlAt(p)) * toWork;
      final panels = <String, List<Offset>>{
        for (var col = 0; col < geo.questionColumns; col++)
          OMrScanner.mcqPanelKey(col): [
            for (var no = 1; no <= t; no++)
              if ((no - 1) ~/ geo.perColumn == col)
                for (var o = 0; o < 4; o++) geo.questionBubble(no, o),
          ],
        OMrScanner.panelRoll: [
          for (var c = 0; c < 6; c++)
            for (var d = 0; d < 10; d++) geo.digitBubble(0, c, d),
        ],
        OMrScanner.panelRegistration: [
          for (var c = 0; c < 10; c++)
            for (var d = 0; d < 10; d++) geo.digitBubble(1, c, d),
        ],
        OMrScanner.panelSubject: [
          for (var c = 0; c < 3; c++)
            for (var d = 0; d < 10; d++) geo.digitBubble(2, c, d),
        ],
        OMrScanner.panelSet: [
          for (var o = 0; o < 4; o++) geo.setBubble(o),
        ],
      };
      var biggest = 0.0;
      for (final e in panels.entries) {
        final shift = res.panelShift(e.key);
        biggest = math.max(biggest, shift.distance);
        var after = 0.0, before = 0.0;
        for (final p in e.value) {
          final truth = trueAt(p);
          final zero = OMrScanner.applyHomography(res.homography, p);
          final moved = OMrScanner.applyHomography(
            res.homography,
            Offset(p.dx + shift.dx, p.dy + shift.dy),
          );
          before += (zero - truth).distance;
          after += (moved - truth).distance;
        }
        final n = e.value.length;
        final off = after / n / res.scale;
        final off0 = before / n / res.scale;
        expect(
          off,
          lessThanOrEqualTo(5.0),
          reason: '${e.key}: bubbles sit ${off.toStringAsFixed(2)} page px '
              'off their true centres (${off0.toStringAsFixed(2)} without '
              'the shift)',
        );
        // A panel whose true offset is sub-pixel can be left a pixel worse
        // by the 1 px search grid; it must never be *meaningfully* worse.
        expect(
          off,
          lessThanOrEqualTo(off0 + 1.5),
          reason: '${e.key}: the shift moved the panel further off '
              '(${off.toStringAsFixed(2)} vs ${off0.toStringAsFixed(2)} px)',
        );
      }
      // The refinement has to have done something real on this sheet.
      expect(
        biggest,
        greaterThanOrEqualTo(1.5),
        reason: 'no panel moved — shifts ${res.panelShifts}',
      );
    });

    // A worn or over-inked print draws a thick rim. The fill sample must
    // stay inside the circle, so that ring cannot pass for a student's mark.
    test('a thick printed rim does not read as a mark', () async {
      final blank = List<int>.filled(t, -1);
      final page = _buildOmPage(
        total: t,
        answers: blank,
        setOption: -1,
        rimStroke: 5,
      );
      final h = OMrScanner.homographyFrom4(_pageMarks(), shot)!;
      final photo = _warp(page, h, 1600, 2200);
      final res = await OMrScanner.scan(
        img.encodeJpg(photo, quality: 92),
        total: t,
      );
      expect(res.ok, isTrue, reason: res.error);
      expect(res.answers, blank);
      expect(res.setCode, -1);
      expect(res.reviewCount, 0);
    });
  });

  group('adaptive threshold', () {
    test('marks a filled bubble in bright light and not a blank one in shade',
        () {
      const w = 200, h = 200;
      final px = Uint8List(w * h);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          px[y * w + x] = (250 - 0.7 * x).round();
        }
      }
      // Filled bubble in the bright left area: ~35% of the paper value.
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final dx = x - 40, dy = y - 100;
          if (dx * dx + dy * dy <= 36)
            px[y * w + x] = (px[y * w + x] * 0.35).round();
        }
      }
      final mask = OMrScanner.adaptiveDarkMask(px, w, h);
      expect(mask[100 * w + 40], 1, reason: 'filled bubble in light');
      // Blank bubble in the shadowed right area: same luma as its paper.
      expect(mask[100 * w + 160], 0, reason: 'blank bubble in shadow');
      // Plain paper stays clear on both sides.
      expect(mask[100 * w + 100], 0);
      expect(mask[20 * w + 20], 0);
    });

    test('synthetic sheet with a strong light falloff still reads exactly',
        () async {
      const total = 30;
      final answers = List<int>.generate(total, (i) => i % 4);
      answers[4] = -1;
      final page = _buildOmPage(
        total: total,
        answers: answers,
        roll: '001234',
        subject: '109',
        setOption: 1,
      );
      final h = OMrScanner.homographyFrom4(_pageMarks(), [
        const Offset(180, 260),
        const Offset(1440, 200),
        const Offset(220, 2010),
        const Offset(1420, 1930),
      ])!;
      final photo = _warp(page, h, 1600, 2200);
      _shadeLeftToRight(photo, 0.45);
      final res = await OMrScanner.scan(
        img.encodeJpg(photo, quality: 92),
        total: total,
      );
      expect(res.ok, isTrue, reason: res.error);
      expect(res.answers, answers);
      expect(res.roll, '001234');
    });
  });

  group('review flags and digits', () {
    List<double> row(int d, double v) =>
        [for (var i = 0; i < 4; i++) i == d ? v : 0.02];
    List<double> col(int d, double v) =>
        [for (var i = 0; i < 10; i++) i == d ? v : 0.02];

    test('clear mark is answered and not flagged', () {
      final c = OMrScanner.classifyRow(row(0, 0.9));
      expect(c.answer, 0);
      expect(c.review, isFalse);
    });

    test('blank row is not flagged', () {
      final c = OMrScanner.classifyRow([0.05, 0.04, 0.03, 0.02]);
      expect(c.answer, -1);
      expect(c.review, isFalse);
    });

    test('faint top option is blank and flagged for review', () {
      final c = OMrScanner.classifyRow([0.30, 0.05, 0.02, 0.0]);
      expect(c.answer, -1);
      expect(c.review, isTrue);
    });

    test('near-tie with the runner-up is blank and flagged', () {
      final c = OMrScanner.classifyRow([0.50, 0.40, 0.02, 0.0]);
      expect(c.answer, -1);
      expect(c.review, isTrue);
    });

    test('runner-up close to the fill level keeps the answer but is flagged',
        () {
      final c = OMrScanner.classifyRow([0.80, 0.38, 0.02, 0.0]);
      expect(c.answer, 0);
      expect(c.review, isTrue);
    });

    test('solid double-mark stays -2 and is not flagged', () {
      final c = OMrScanner.classifyRow([0.80, 0.60, 0.02, 0.0]);
      expect(c.answer, -2);
      expect(c.review, isFalse);
    });

    test('faint middle digit reads as ? and never as 0', () {
      final digits = OMrScanner.composeDigits([
        col(1, 0.9),
        col(3, 0.30), // faint middle column
        col(5, 0.9),
      ]);
      expect(digits, '1?5');
    });

    test('blank middle digit reads as ?, not 0', () {
      final digits = OMrScanner.composeDigits([
        col(1, 0.9),
        col(0, 0.02),
        col(5, 0.9),
      ]);
      expect(digits, '1?5');
    });

    test('leading blank columns read as 0 and an ambiguous trailing digit as ?',
        () {
      expect(
        OMrScanner.composeDigits([col(0, 0.02), col(4, 0.9), col(2, 0.9)]),
        '042',
      );
      // 2 and 7 both dark, within digitMargin of each other: unreadable.
      final ambiguous = List<double>.filled(10, 0.02)
        ..[2] = 0.6
        ..[7] = 0.55;
      expect(
        OMrScanner.composeDigits([col(0, 0.02), col(4, 0.9), ambiguous]),
        '04?',
      );
    });

    test('a panel with no readable digit is all ?, never 000000', () {
      expect(
        OMrScanner.composeDigits([for (var i = 0; i < 6; i++) col(0, 0.02)]),
        '??????',
      );
    });
  });
}
