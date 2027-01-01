import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:tutors_desk/services/omr/omr_geometry.dart';
import 'package:tutors_desk/services/omr/omr_qr.dart';
import 'package:tutors_desk/services/omr/omr_scanner.dart';

// ════════════════════════════════════════════════════════════════════
// OMR smoke test.
//
// A synthetic 30-question sheet — two columns, blank top-right quadrant,
// Roll / Registration / Subject / Set boxes in the middle, blank signature
// footer — is photographed (mild perspective, uneven light, a tutor's red
// note in the margin) and scanned end to end. This is the check CI runs as
// "OMR smoke": orientation (rot 0), the answers read off the bubbles, the
// four identity readouts, and the bands the overlay markers are drawn in.
//
// Deliberately self-contained (its own small renderer) so it stays a smoke
// test: the full pipeline suite lives in omr_scanner_test.dart.
// ════════════════════════════════════════════════════════════════════

img.Image _page(int w, int h) {
  final im = img.Image(width: w, height: h, numChannels: 4);
  final px = im.getBytes();
  for (var i = 0; i < w * h; i++) {
    px[i * 4] = 255;
    px[i * 4 + 1] = 255;
    px[i * 4 + 2] = 255;
    px[i * 4 + 3] = 255;
  }
  return im;
}

void _rect(img.Image im, int x0, int y0, int ww, int hh, int gray) {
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

void _disk(img.Image im, int cx, int cy, double rad, int gray) {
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

void _ring(img.Image im, int cx, int cy, double rad, int gray) {
  final px = im.getBytes();
  final ri = (rad + 1).ceil();
  for (var dy = -ri; dy <= ri; dy++) {
    for (var dx = -ri; dx <= ri; dx++) {
      final d = math.sqrt(dx * dx + dy * dy);
      if (d > rad + 1 || d < rad - 1) continue;
      final x = cx + dx, y = cy + dy;
      if (x < 0 || y < 0 || x >= im.width || y >= im.height) continue;
      final i = (y * im.width + x) * 4;
      px[i] = gray;
      px[i + 1] = gray;
      px[i + 2] = gray;
    }
  }
}

/// A tutor's red pen note — annotation, not print.
void _redRect(img.Image im, int x0, int y0, int ww, int hh) {
  final px = im.getBytes();
  for (var y = y0; y < y0 + hh; y++) {
    for (var x = x0; x < x0 + ww; x++) {
      if (x < 0 || y < 0 || x >= im.width || y >= im.height) continue;
      final i = (y * im.width + x) * 4;
      px[i] = 210;
      px[i + 1] = 40;
      px[i + 2] = 50;
    }
  }
}

/// The sparse printed letter inside an empty bubble.
void _glyph(img.Image im, int cx, int cy, int gray) {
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

/// Rasterises the sheet: corner marks, the question grid, the identity
/// panels, the set box. Nothing is printed below the set box — that blank
/// signature band is what the orientation vote leans on.
img.Image _sheet({
  required int total,
  required List<int> answers,
  required String roll,
  required String registration,
  required String subject,
  required int setOption,
}) {
  final geo = OMrGeometry(total);
  final im = _page(OMrGeometry.pageW.round(), OMrGeometry.pageH.round());
  final r = OMrGeometry.bubbleRadiusPx;

  for (var i = 0; i < 4; i++) {
    final t = OMrGeometry.markTopLeft(i);
    _rect(
      im,
      t[0].round(),
      t[1].round(),
      OMrGeometry.markSize.round(),
      OMrGeometry.markSize.round(),
      26,
    );
  }

  for (var no = 1; no <= total; no++) {
    for (var o = 0; o < 4; o++) {
      final p = geo.questionBubble(no, o);
      final x = p.dx.round(), y = p.dy.round();
      _ring(im, x, y, r, 90);
      if (answers[no - 1] == o) {
        _disk(im, x, y, r * 0.82, 20);
      } else {
        _glyph(im, x, y, 60);
      }
    }
    // Each question sits in its own printed box.
    final i = no - 1;
    final col = (i / geo.perColumn).floor();
    final row = i % geo.perColumn;
    final x = geo.columnX(col).round();
    final rowY = OMrGeometry.questionsTop +
        OMrGeometry.boxHeaderH +
        row * OMrGeometry.rowH;
    final y = rowY.round();
    final wq = geo.questionWidth.round();
    final hq = OMrGeometry.rowH.round();
    _rect(im, x, y, wq, 1, 90);
    _rect(im, x, y + hq, wq, 1, 90);
    _rect(im, x, y, 1, hq, 90);
    _rect(im, x + wq, y, 1, hq, 90);
  }

  void panel(int index, int cols, String digits) {
    for (var c = 0; c < cols; c++) {
      for (var d = 0; d < 10; d++) {
        final p = geo.digitBubble(index, c, d);
        final x = p.dx.round(), y = p.dy.round();
        _ring(im, x, y, r, 90);
        if (c < digits.length && digits[c] == '$d') {
          _disk(im, x, y, r * 0.82, 20);
        } else {
          _glyph(im, x, y, 60);
        }
      }
    }
    // Framed panel with a printed label line above the digit rows.
    final px = <double>[
      geo.rollPanelX,
      geo.registrationPanelX,
      geo.subjectPanelX,
    ][index];
    final pw = <double>[
      geo.rollPanelW,
      geo.registrationPanelW,
      geo.subjectPanelW,
    ][index];
    final y = geo.identityTop.round();
    final w = pw.round();
    final h = OMrGeometry.panelH.round();
    _rect(im, px.round(), y, w, 1, 90);
    _rect(im, px.round(), y + h, w, 1, 90);
    _rect(im, px.round(), y, 1, h, 90);
    _rect(im, px.round() + w, y, 1, h, 90);
    _rect(im, px.round() + 6, y + 5, w - 12, 3, 70);
  }

  panel(0, 6, roll);
  panel(1, 10, registration);
  panel(2, 3, subject);

  for (var o = 0; o < 4; o++) {
    final p = geo.setBubble(o);
    final x = p.dx.round(), y = p.dy.round();
    _ring(im, x, y, r, 90);
    if (setOption == o) {
      _disk(im, x, y, r * 0.82, 20);
    } else {
      _glyph(im, x, y, 60);
    }
  }

  // The printed QR identity block, in the same place paper_pdf puts it. It
  // must neither upset the four-corner fit nor the orientation probes — and
  // the scan must hand it back decoded.
  final qr = OmQrMatrix.encode(
    OmQrPayload.forTitle('OMR smoke', total: total, setIndex: setOption).text,
  );
  if (qr != null) {
    final module = OmQrLayout.size / qr.size;
    for (var row = 0; row < qr.size; row++) {
      for (var col = 0; col < qr.size; col++) {
        if (!qr.modules[row][col]) continue;
        _rect(
          im,
          (OmQrLayout.pageRect.left + col * module).round(),
          (OmQrLayout.pageRect.top + row * module).round(),
          module.round(),
          module.round(),
          20,
        );
      }
    }
  }
  return im;
}

/// Puts the sheet into a photo frame through [h] (page px → photo px), on a
/// mid-grey desk so the paper mask has an edge to find.
img.Image _photo(img.Image page, List<double> h, int pw, int ph) {
  final im = _page(pw, ph);
  final out = im.getBytes();
  for (var i = 0; i < pw * ph; i++) {
    out[i * 4] = 128;
    out[i * 4 + 1] = 128;
    out[i * 4 + 2] = 128;
  }
  final src = page.getBytes();
  for (var y = 0; y < page.height; y++) {
    for (var x = 0; x < page.width; x++) {
      final w = h[6] * x + h[7] * y + 1;
      final px = ((h[0] * x + h[1] * y + h[2]) / w).round();
      final py = ((h[3] * x + h[4] * y + h[5]) / w).round();
      if (px < 0 || py < 0 || px >= pw || py >= ph) continue;
      final s = (y * page.width + x) * 4;
      final d = (py * pw + px) * 4;
      out[d] = src[s];
      out[d + 1] = src[s + 1];
      out[d + 2] = src[s + 2];
      out[d + 3] = 255;
    }
  }
  return im;
}

/// Light falling off from right to left, like a hand over the page.
void _shade(img.Image im, double minLight) {
  final px = im.getBytes();
  final w = im.width;
  for (var y = 0; y < im.height; y++) {
    for (var x = 0; x < w; x++) {
      final f = minLight + (1 - minLight) * (x / (w - 1));
      final i = (y * w + x) * 4;
      for (var c = 0; c < 3; c++) {
        px[i + c] = math.min(255, (px[i + c] * f).round());
      }
    }
  }
}

void main() {
  const total = 30;
  final answers = List<int>.generate(total, (i) => i % 4);

  test('a synthetic OMR sheet scans end to end, upright', () async {
    final page = _sheet(
      total: total,
      answers: answers,
      roll: '004521',
      registration: '0034567891',
      subject: '208',
      setOption: 3,
    );
    // A red pen note in the blank top-right margin — annotation, not print,
    // and small enough never to pass for a corner mark.
    _redRect(page, 1180, 620, 120, 6);
    _redRect(page, 1180, 632, 96, 6);

    final h = OMrScanner.homographyFrom4(
      <Offset>[
        OMrGeometry.markCenter(0),
        OMrGeometry.markCenter(1),
        OMrGeometry.markCenter(2),
        OMrGeometry.markCenter(3),
      ],
      const <Offset>[
        Offset(180, 260), // TL
        Offset(1440, 200), // TR
        Offset(220, 2010), // BL
        Offset(1420, 1930), // BR
      ],
    );
    expect(h, isNotNull);

    final photo = _photo(page, h!, 1600, 2200);
    _shade(photo, 0.6);

    final res = await OMrScanner.scan(
      img.encodeJpg(photo, quality: 92),
      total: total,
    );

    // 1. The scan produced a real read.
    expect(res.ok, isTrue, reason: res.error);
    expect(res.workWidth, greaterThan(0));
    expect(res.workHeight, greaterThan(0));

    // 2. Orientation: the sheet is upright in the frame, and the recorded
    //    vote says so (rot 0 with the grid band the structured one).
    final align = res.debug?['alignProbe']?.toString() ?? '';
    expect(align, startsWith('rot=0'), reason: 'align probe: $align');
    final pattern = RegExp(r'g([0-9.]+)/[0-9.]+ b([0-9.]+)');
    final probe = pattern.firstMatch(align);
    expect(probe, isNotNull, reason: 'align probe: $align');
    final gridVar = double.parse(probe!.group(1)!);
    final blankVar = double.parse(probe.group(2)!);
    expect(
      gridVar,
      greaterThan(blankVar),
      reason: 'grid ${gridVar.toStringAsFixed(0)} vs blank '
          '${blankVar.toStringAsFixed(0)} — the sheet was read upside down',
    );

    // 3. The bubbles were read back exactly as filled.
    //    (The 4-point solver returns 8 coefficients: h8 is implicitly 1.)
    expect(res.homography.length, 8);
    expect(res.answers, answers);

    // 4. Every identity readout is valid.
    expect(res.roll, '004521');
    expect(res.registration, '0034567891');

    // 4b. The QR block in the header decoded, and it names this sheet.
    final qr = res.qr;
    expect(qr, isNotNull, reason: 'QR block: ${res.debug?['qr']}');
    expect(qr!.total, total);
    expect(qr.setIndex, 3);
    expect(
      qr.token,
      OmQrPayload.forTitle('OMR smoke', total: total, setIndex: 3).token,
    );
    expect(res.subjectCode, '208');
    expect(res.setCode, 3);

    // 5. The bands the OMR screen highlights: MCQ markers on the grid at
    //    the top, identity markers in the middle, set marker below them,
    //    signature space at the bottom.
    final geo = OMrGeometry(total);
    Offset at(Offset pagePt) =>
        OMrScanner.applyHomography(res.homography, pagePt);
    final firstMcq = at(geo.questionBubble(1, 0));
    final lastMcq = at(geo.questionBubble(total, 0));
    final identity = at(geo.digitBubble(0, 0, 0));
    final setBox = at(geo.setBubble(0));
    final footer = at(
      Offset(OMrGeometry.pageW / 2, OMrGeometry.pageH - 100),
    );
    final workH = res.workHeight.toDouble();
    expect(firstMcq.dy, lessThan(workH * 0.25));
    expect(lastMcq.dy, lessThan(workH * 0.55));
    expect(identity.dy, greaterThan(lastMcq.dy));
    expect(setBox.dy, greaterThan(identity.dy));
    expect(footer.dy, greaterThan(workH * 0.75));
    expect(firstMcq.dx, lessThan(res.workWidth * 0.55));
  });
}
