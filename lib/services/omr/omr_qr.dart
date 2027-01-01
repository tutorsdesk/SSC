import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'omr_geometry.dart';

/// The QR block printed on every OMR sheet, read back by the scanner.
///
/// Its whole job is to tell a stack of sheets apart without the teacher
/// touching the screen: the sheet says which paper it belongs to, how many
/// questions it has and which set it is, so a camera pointed at a different
/// paper cannot silently grade forty scripts against last week's key.
///
/// The payload is deliberately tiny —
///
///     td1:p3k9x2a8f1c:30:2
///
/// — versioned (`td1`), the paper as a base-36 token, the question count and
/// the set (1–4, 0 when the sheet carries none). About 22 bytes, which fits
/// a version-2 QR with error correction M: 25 modules at 3.4 page px each in
/// the sheet's header band, readable from a phone at arm's length and
/// exactly sampleable from the scanner's own page homography.
///
/// Everything here is pure Dart — no platform channel, no plugin — so the
/// same code runs on Android, on Windows and in the test suite.
class OmQrPayload {
  /// Payload prefix; bumped if the field order ever changes.
  static const String magic = 'td1';

  /// Paper token as encoded: `p<base36 id>` for a saved paper, `x<base36
  /// hash>` when the sheet was printed from a title alone.
  final String token;

  /// Question count the sheet was printed for.
  final int total;

  /// Set index 0–3 (ক … ঘ), or -1 when the sheet carries no set.
  final int setIndex;

  const OmQrPayload({
    required this.token,
    required this.total,
    required this.setIndex,
  });

  /// The saved-paper id this sheet belongs to, or null when the sheet was
  /// printed from a title rather than a saved paper.
  String? get paperId {
    if (!token.startsWith('p') || token.length < 2) return null;
    final value = base36Decode(token.substring(1));
    return value == null ? null : 'p_$value';
  }

  /// `td1:<token>:<total>:<set>`, ASCII only.
  String get text {
    final set = setIndex < 0 ? 0 : setIndex + 1;
    return '$magic:$token:$total:$set';
  }

  /// Payload for a saved paper: its numeric id in base 36, which is short
  /// enough to keep the code on the smallest useful version.
  factory OmQrPayload.forPaper(
    String paperId, {
    required int total,
    required int setIndex,
  }) {
    final match = RegExp(r'^p_(\d+)$').firstMatch(paperId);
    final token = match == null
        ? _derivedToken('$paperId|$total|$setIndex')
        : 'p${base36Encode(int.parse(match.group(1)!))}';
    return OmQrPayload(token: token, total: total, setIndex: setIndex);
  }

  /// Payload for a sheet printed from a title (no saved-paper id): a stable
  /// hash of what identifies the paper, so re-printing the same title gives
  /// the same token and scanning still recognises the exam.
  factory OmQrPayload.forTitle(
    String title, {
    required int total,
    required int setIndex,
  }) =>
      OmQrPayload(
        token: _derivedToken('$title|$total|$setIndex'),
        total: total,
        setIndex: setIndex,
      );

  /// An `x<base36>` token from a 32-bit FNV-1a hash.
  static String _derivedToken(String seed) {
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(seed)) {
      hash = ((hash ^ byte) * 0x01000193) & 0xFFFFFFFF;
    }
    return 'x${base36Encode(hash)}';
  }

  /// Parses a payload, or null when this is not one of ours.
  static OmQrPayload? parse(String raw) {
    final text = raw.trim();
    final parts = text.split(':');
    if (parts.length != 4 || parts[0] != magic) return null;
    final token = parts[1];
    if (token.isEmpty || token.length > 20) return null;
    if (!RegExp(r'^[0-9a-z]+$').hasMatch(token)) return null;
    final total = int.tryParse(parts[2]);
    if (total == null || total < 1 || total > 100) return null;
    final set = int.tryParse(parts[3]);
    if (set == null || set < 0 || set > 4) return null;
    return OmQrPayload(
      token: token,
      total: total,
      setIndex: set == 0 ? -1 : set - 1,
    );
  }

  /// True when this payload describes the saved paper [paperId] with the
  /// given [title], [total] and [setCode].
  ///
  /// A sheet printed from a saved paper carries that paper's id outright. A
  /// sheet printed from a draft carries a token derived from the title, the
  /// question count and the set — the same three things a saved paper keeps
  /// — so the same paper can still be recognised when it is saved later.
  bool matchesPaper({
    required String paperId,
    required String title,
    required int total,
    required String setCode,
  }) {
    if (this.total != total) return false;
    final id = this.paperId;
    if (id != null) return id == paperId;
    return token ==
        OmQrPayload.forTitle(
          title,
          total: total,
          setIndex: omrSetIndex(setCode),
        ).token;
  }

  @override
  String toString() => text;
}

/// Set-code letter (ক … ঘ) to its index, or -1 when the sheet has none.
int omrSetIndex(String? setCode) {
  switch (setCode) {
    case 'ক':
      return 0;
    case 'খ':
      return 1;
    case 'গ':
      return 2;
    case 'ঘ':
      return 3;
    default:
      return -1;
  }
}

/// Where the QR block sits on the sheet, in page pixels.
///
/// The top-right is the only area that is empty in every layout: the
/// question grid starts below it, the title runs down the left, and the
/// identity panels, set box and signature space are far below. The block
/// sits just left of the top-right corner mark — clear of the mark itself,
/// of the title and guideline lines, and of both orientation probes — and
/// is aligned with the marks' top edge, so it prints as deep inside the
/// paper margin as the marks already do (24 pt ≈ 8.5 mm).
class OmQrLayout {
  OmQrLayout._();

  /// Side of the printed block, in page pixels (≈39 pt ≈ 13.7 mm).
  ///
  /// 25 modules across make a module 4.3 page px ≈ 0.55 mm — comfortably
  /// above what a phone camera needs, while still fitting the corner.
  static const double size = 108;

  /// Gap between the block and the corner mark beside it.
  static const double _markGap = 8 * OMrGeometry.k;

  /// The block's rectangle: level with the corner marks, left of the
  /// top-right one.
  static final ui.Rect pageRect = ui.Rect.fromLTWH(
    OMrGeometry.markTopLeft(1)[0] - _markGap - size,
    OMrGeometry.markTopLeft(1)[1],
    size,
    size,
  );

  /// Left edge of the block — header text stops short of it.
  static double get left => pageRect.left;
}

/// A QR code as a module matrix, ready to be drawn on the sheet.
///
/// Versions 1–4 are enough for the payload above and keep the module size on
/// paper at its largest. Error correction level M is what gets printed; the
/// reader understands all four levels.
class OmQrMatrix {
  final int version;
  final int size;
  final int eccLevel; // 0 = L, 1 = M, 2 = Q, 3 = H
  final List<List<bool>> modules;

  /// The mask pattern actually used (set by [encode]).
  int mask = 0;

  OmQrMatrix._(this.version, this.size, this.eccLevel, this.modules);

  /// Block structure per version, as (data codewords per block, ecc
  /// codewords per block, number of blocks) — the standard tables, kept
  /// only for versions 1–4 where every block has the same size.
  static const Map<int, List<List<int>>> tables = {
    0: [
      [19, 7, 1], // v1-L
      [34, 10, 1], // v2-L
      [55, 15, 1], // v3-L
      [80, 20, 1], // v4-L
    ],
    1: [
      [16, 10, 1], // v1-M
      [28, 16, 1], // v2-M
      [44, 26, 1], // v3-M
      [32, 18, 2], // v4-M
    ],
    2: [
      [13, 13, 1], // v1-Q
      [22, 18, 1], // v2-Q
      [17, 18, 2], // v3-Q
      [24, 26, 2], // v4-Q
    ],
    3: [
      [9, 17, 1], // v1-H
      [16, 22, 1], // v2-H
      [13, 22, 2], // v3-H
      [9, 16, 4], // v4-H
    ],
  };

  static int sizeOf(int version) => version * 4 + 17;

  static List<int> _alignmentPositions(int version) {
    switch (version) {
      case 1:
        return const [];
      case 2:
        return const [6, 18];
      case 3:
        return const [6, 22];
      default:
        return const [6, 26];
    }
  }

  /// Encodes [text] in byte mode, choosing the smallest version that fits.
  /// Returns null when the text is too long for a version-4 code.
  static OmQrMatrix? encode(String text, {int eccLevel = 1}) {
    final bytes = utf8.encode(text);
    final table = tables[eccLevel];
    if (table == null) return null;
    for (var v = 1; v <= 4; v++) {
      final entry = table[v - 1];
      final dataCodewords = entry[0] * entry[2];
      // 4-bit mode + 8-bit character count (versions 1–9) + payload.
      if (12 + bytes.length * 8 > dataCodewords * 8) continue;
      return _build(v, eccLevel, bytes, entry[0], entry[1], entry[2]);
    }
    return null;
  }

  // ── bit-level construction ─────────────────────────────────────────

  static List<int> _dataCodewords(List<int> bytes, int dataCodewords) {
    final bits = <bool>[];
    void add(int value, int length) {
      for (var i = length - 1; i >= 0; i--) {
        bits.add(((value >> i) & 1) != 0);
      }
    }

    add(0x4, 4); // byte mode
    add(bytes.length, 8); // character count, versions 1–9
    for (final b in bytes) {
      add(b, 8);
    }
    // Terminator, then pad to a whole codeword.
    final capacity = dataCodewords * 8;
    final room = capacity - bits.length;
    add(0, room < 4 ? room : 4);
    while (bits.length % 8 != 0) {
      bits.add(false);
    }
    final out = <int>[];
    for (var i = 0; i < bits.length; i += 8) {
      var byte = 0;
      for (var j = 0; j < 8; j++) {
        byte = (byte << 1) | (bits[i + j] ? 1 : 0);
      }
      out.add(byte);
    }
    // Alternating pad codewords.
    for (var pad = 0xEC; out.length < dataCodewords; pad ^= 0xEC ^ 0x11) {
      out.add(pad);
    }
    return out;
  }

  static OmQrMatrix? _build(
    int version,
    int eccLevel,
    List<int> bytes,
    int dataPerBlock,
    int eccPerBlock,
    int blocks,
  ) {
    final size = sizeOf(version);
    final data = _dataCodewords(bytes, dataPerBlock * blocks);
    final eccBlocks = <List<int>>[];
    for (var b = 0; b < blocks; b++) {
      final slice = data.sublist(b * dataPerBlock, (b + 1) * dataPerBlock);
      eccBlocks.add(reedSolomonEncode(slice, eccPerBlock));
    }
    // Interleave: data row by row, then the ecc columns.
    final stream = <int>[];
    for (var i = 0; i < dataPerBlock; i++) {
      for (var b = 0; b < blocks; b++) {
        stream.add(data[b * dataPerBlock + i]);
      }
    }
    for (var i = 0; i < eccPerBlock; i++) {
      for (var b = 0; b < blocks; b++) {
        stream.add(eccBlocks[b][i]);
      }
    }

    final modules = List.generate(size, (_) => List.filled(size, false));
    final reserved = List.generate(size, (_) => List.filled(size, false));

    void set(int col, int row, bool dark) {
      modules[row][col] = dark;
      reserved[row][col] = true;
    }

    void finder(int col, int row) {
      for (var dy = -1; dy <= 7; dy++) {
        for (var dx = -1; dx <= 7; dx++) {
          final c = col + dx, r = row + dy;
          if (c < 0 || c >= size || r < 0 || r >= size) continue;
          final inside = dx >= 0 && dx <= 6 && dy >= 0 && dy <= 6;
          final ring = dx == 0 || dx == 6 || dy == 0 || dy == 6;
          final core = dx >= 2 && dx <= 4 && dy >= 2 && dy <= 4;
          set(c, r, inside && (ring || core));
        }
      }
    }

    finder(0, 0);
    finder(size - 7, 0);
    finder(0, size - 7);

    for (var i = 8; i < size - 8; i++) {
      final dark = i % 2 == 0;
      set(i, 6, dark);
      set(6, i, dark);
    }

    final align = _alignmentPositions(version);
    for (final cy in align) {
      for (final cx in align) {
        if ((cx == 6 && cy == 6) ||
            (cx == 6 && cy == size - 7) ||
            (cx == size - 7 && cy == 6)) {
          continue;
        }
        for (var dy = -2; dy <= 2; dy++) {
          for (var dx = -2; dx <= 2; dx++) {
            final edge = dx.abs() == 2 || dy.abs() == 2;
            set(cx + dx, cy + dy, edge || (dx == 0 && dy == 0));
          }
        }
      }
    }

    // Dark module and the two format-information areas.
    set(8, size - 8, true);
    for (var i = 0; i < 9; i++) {
      reserved[8][i] = true;
      reserved[i][8] = true;
    }
    for (var i = 0; i < 8; i++) {
      reserved[8][size - 1 - i] = true;
      reserved[size - 1 - i][8] = true;
    }

    // ── data placement: two columns at a time, zigzagging upward ──
    var bitIndex = 0;
    final totalBits = stream.length * 8;
    for (var right = size - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5; // skip the vertical timing column
      for (var vert = 0; vert < size; vert++) {
        for (var j = 0; j < 2; j++) {
          final c = right - j;
          final upward = ((right + 1) & 2) == 0;
          final r = upward ? size - 1 - vert : vert;
          if (reserved[r][c]) continue;
          if (bitIndex < totalBits) {
            final byte = stream[bitIndex >> 3];
            modules[r][c] = ((byte >> (7 - (bitIndex & 7))) & 1) != 0;
            bitIndex++;
          }
        }
      }
    }

    // ── choose the mask with the lowest penalty ──
    var bestPenalty = -1;
    var bestMask = 0;
    List<List<bool>>? best;
    for (var mask = 0; mask < 8; mask++) {
      final candidate = [
        for (final row in modules) List<bool>.of(row),
      ];
      for (var r = 0; r < size; r++) {
        for (var c = 0; c < size; c++) {
          if (reserved[r][c]) continue;
          if (maskBit(mask, r, c)) candidate[r][c] = !candidate[r][c];
        }
      }
      writeFormat(candidate, size, eccLevel, mask);
      final penalty = _penalty(candidate, size);
      if (bestPenalty < 0 || penalty < bestPenalty) {
        bestPenalty = penalty;
        bestMask = mask;
        best = candidate;
      }
    }
    if (best == null) return null;
    return OmQrMatrix._(version, size, eccLevel, best)..mask = bestMask;
  }

  /// Writes both copies of the 15-bit format information.
  static void writeFormat(
    List<List<bool>> m,
    int size,
    int eccLevel,
    int mask,
  ) {
    const levelBits = {0: 1, 1: 0, 2: 3, 3: 2}; // L, M, Q, H
    final data = (levelBits[eccLevel]! << 3) | mask;
    var rem = data;
    for (var i = 0; i < 10; i++) {
      rem = (rem << 1) ^ ((rem >> 9) * 0x537);
    }
    final bits = ((data << 10) | rem) ^ 0x5412;

    bool bit(int i) => ((bits >> i) & 1) != 0;

    // First copy, wrapped around the top-left finder.
    for (var i = 0; i <= 5; i++) {
      m[i][8] = bit(i);
    }
    m[7][8] = bit(6);
    m[8][8] = bit(7);
    m[8][7] = bit(8);
    for (var i = 9; i < 15; i++) {
      m[8][14 - i] = bit(i);
    }
    // Second copy, split between the other two finders.
    for (var i = 0; i < 8; i++) {
      m[8][size - 1 - i] = bit(i);
    }
    for (var i = 8; i < 15; i++) {
      m[size - 15 + i][8] = bit(i);
    }
  }

  /// The eight data-mask conditions, as defined by the standard.
  static bool maskBit(int mask, int row, int col) {
    switch (mask) {
      case 0:
        return (row + col) % 2 == 0;
      case 1:
        return row % 2 == 0;
      case 2:
        return col % 3 == 0;
      case 3:
        return (row + col) % 3 == 0;
      case 4:
        return ((row ~/ 2) + (col ~/ 3)) % 2 == 0;
      case 5:
        return (row * col) % 2 + (row * col) % 3 == 0;
      case 6:
        return ((row * col) % 2 + (row * col) % 3) % 2 == 0;
      default:
        return ((row + col) % 2 + (row * col) % 3) % 2 == 0;
    }
  }

  /// The standard four penalty rules (N1 3, N2 3, N3 40, N4 10).
  static int _penalty(List<List<bool>> m, int size) {
    var score = 0;
    for (var r = 0; r < size; r++) {
      var runRow = 1, runCol = 1;
      for (var c = 1; c < size; c++) {
        runRow = m[r][c] == m[r][c - 1] ? runRow + 1 : 1;
        if (runRow == 5) score += 3;
        if (runRow > 5) score += 1;
        runCol = m[c][r] == m[c - 1][r] ? runCol + 1 : 1;
        if (runCol == 5) score += 3;
        if (runCol > 5) score += 1;
      }
    }
    for (var r = 0; r < size - 1; r++) {
      for (var c = 0; c < size - 1; c++) {
        final v = m[r][c];
        if (v == m[r][c + 1] && v == m[r + 1][c] && v == m[r + 1][c + 1]) {
          score += 3;
        }
      }
    }
    const pattern = [true, false, true, true, true, false, true];
    bool matches(List<bool> line, int start) {
      for (var i = 0; i < 7; i++) {
        if (line[start + i] != pattern[i]) return false;
      }
      var light = 0;
      for (var i = start - 4; i < start; i++) {
        if (i < 0 || !line[i]) light++;
      }
      if (light == 4) return true;
      light = 0;
      for (var i = start + 7; i < start + 11; i++) {
        if (i >= line.length || !line[i]) light++;
      }
      return light == 4;
    }

    for (var r = 0; r < size; r++) {
      final row = m[r];
      final col = [for (var c = 0; c < size; c++) m[c][r]];
      for (var i = 0; i + 7 <= size; i++) {
        if (matches(row, i)) score += 40;
        if (matches(col, i)) score += 40;
      }
    }
    var dark = 0;
    for (final row in m) {
      for (final v in row) {
        if (v) dark++;
      }
    }
    final percent = dark * 100 / (size * size);
    score += ((percent - 50).abs() / 5).floor() * 10;
    return score;
  }
}

// ── GF(256) and Reed–Solomon ──────────────────────────────────────────

final Uint8List _exp = () {
  final table = Uint8List(512);
  var x = 1;
  for (var i = 0; i < 255; i++) {
    table[i] = x;
    x <<= 1;
    if (x & 0x100 != 0) x ^= 0x11D;
  }
  for (var i = 255; i < 512; i++) {
    table[i] = table[i - 255];
  }
  return table;
}();

final Uint8List _log = () {
  final table = Uint8List(256);
  for (var i = 0; i < 255; i++) {
    table[_exp[i]] = i;
  }
  return table;
}();

int _gfMul(int a, int b) =>
    (a == 0 || b == 0) ? 0 : _exp[_log[a] + _log[b]];

int _gfInv(int a) => _exp[255 - _log[a]];

/// Reed–Solomon parity bytes for one block of [data].
List<int> reedSolomonEncode(List<int> data, int eccLength) {
  // Generator polynomial from its roots α^0 … α^(eccLength-1).
  final gen = List<int>.filled(eccLength, 0)..[eccLength - 1] = 1;
  var root = 1;
  for (var i = 0; i < eccLength; i++) {
    for (var j = 0; j < eccLength; j++) {
      gen[j] = _gfMul(gen[j], root);
      if (j + 1 < eccLength) gen[j] ^= gen[j + 1];
    }
    root = _gfMul(root, 2);
  }
  final rem = List<int>.filled(eccLength, 0);
  for (final byte in data) {
    final factor = byte ^ rem[0];
    for (var i = 0; i < eccLength - 1; i++) {
      rem[i] = rem[i + 1] ^ _gfMul(gen[i], factor);
    }
    rem[eccLength - 1] = _gfMul(gen[eccLength - 1], factor);
  }
  return rem;
}

/// Error locator polynomial by Berlekamp–Massey, lowest order first.
List<int> _errorLocator(List<int> syndromes) {
  final t = syndromes.length;
  var lambda = <int>[1];
  var prev = <int>[1];
  var length = 0;
  var shift = 1;
  var last = 1;

  List<int> scaledShifted(List<int> poly, int scale, int offset) {
    final out = List<int>.filled(poly.length + offset, 0);
    for (var i = 0; i < poly.length; i++) {
      out[i + offset] = _gfMul(poly[i], scale);
    }
    return out;
  }

  List<int> add(List<int> a, List<int> b) {
    final out = List<int>.filled(a.length > b.length ? a.length : b.length, 0);
    for (var i = 0; i < out.length; i++) {
      final av = i < a.length ? a[i] : 0;
      final bv = i < b.length ? b[i] : 0;
      out[i] = av ^ bv;
    }
    return out;
  }

  for (var n = 0; n < t; n++) {
    var delta = syndromes[n];
    for (var i = 1; i <= length; i++) {
      if (i < lambda.length) delta ^= _gfMul(lambda[i], syndromes[n - i]);
    }
    if (delta == 0) {
      shift++;
      continue;
    }
    final correction = scaledShifted(prev, _gfMul(delta, _gfInv(last)), shift);
    final updated = add(lambda, correction);
    if (2 * length <= n) {
      length = n + 1 - length;
      prev = lambda;
      last = delta;
      shift = 1;
    } else {
      shift++;
    }
    lambda = updated;
  }
  while (lambda.length > 1 && lambda.last == 0) {
    lambda.removeLast();
  }
  return lambda;
}

/// Corrects [block] (data followed by [eccLength] parity) in place.
///
/// Syndromes are computed first; a clean read costs one pass and returns
/// immediately. Otherwise Berlekamp–Massey gives the error locator, a Chien
/// search the positions, and the magnitudes are solved directly from the
/// syndromes instead of by Forney — one small linear system is easier to get
/// right than the derivative convention, and the result is verified against
/// freshly computed syndromes either way.
bool reedSolomonCorrect(List<int> block, int eccLength) {
  final n = block.length;
  List<int> syndromes() {
    final out = List<int>.filled(eccLength, 0);
    for (var j = 0; j < eccLength; j++) {
      var sum = 0;
      final root = _exp[j];
      for (var i = 0; i < n; i++) {
        sum = _gfMul(sum, root) ^ block[i];
      }
      out[j] = sum;
    }
    return out;
  }

  final s = syndromes();
  if (s.every((v) => v == 0)) return true;

  final lambda = _errorLocator(s);
  final degree = lambda.length - 1;
  if (degree < 1 || degree * 2 > eccLength) return false;

  // Chien search: byte [n-1-p] carries error locator α^p.
  final positions = <int>[];
  final locators = <int>[];
  for (var p = 0; p < n; p++) {
    final xInv = _exp[(255 - p % 255) % 255];
    var value = 0;
    var power = 1;
    for (var j = 0; j <= degree; j++) {
      value ^= _gfMul(lambda[j], power);
      power = _gfMul(power, xInv);
    }
    if (value == 0) {
      positions.add(p);
      locators.add(_exp[p % 255]);
    }
  }
  if (positions.length != degree) return false;

  // Solve Σ_k e_k · X_k^j = S_j for j = 0 … degree-1 (GF(256) elimination).
  final matrix = List.generate(degree, (j) {
    final row = List<int>.filled(degree + 1, 0);
    for (var k = 0; k < degree; k++) {
      row[k] = _power(locators[k], j);
    }
    row[degree] = s[j];
    return row;
  });
  if (!_solveInPlace(matrix, degree)) return false;

  for (var k = 0; k < degree; k++) {
    final magnitude = matrix[k][degree];
    if (magnitude == 0) return false;
    block[n - 1 - positions[k]] ^= magnitude;
  }
  return syndromes().every((v) => v == 0);
}

int _power(int base, int exponent) {
  var out = 1;
  for (var i = 0; i < exponent; i++) {
    out = _gfMul(out, base);
  }
  return out;
}

/// In-place Gauss–Jordan elimination over GF(256); the solution lands in the
/// last column.
bool _solveInPlace(List<List<int>> matrix, int size) {
  for (var col = 0; col < size; col++) {
    var pivot = -1;
    for (var row = col; row < size; row++) {
      if (matrix[row][col] != 0) {
        pivot = row;
        break;
      }
    }
    if (pivot < 0) return false;
    if (pivot != col) {
      final swap = matrix[pivot];
      matrix[pivot] = matrix[col];
      matrix[col] = swap;
    }
    final inverse = _gfInv(matrix[col][col]);
    for (var k = col; k <= size; k++) {
      matrix[col][k] = _gfMul(matrix[col][k], inverse);
    }
    for (var row = 0; row < size; row++) {
      if (row == col) continue;
      final factor = matrix[row][col];
      if (factor == 0) continue;
      for (var k = col; k <= size; k++) {
        matrix[row][k] ^= _gfMul(matrix[col][k], factor);
      }
    }
  }
  return true;
}

/// Reads the QR block back out of a scanned sheet.
///
/// The block's place on the page is fixed ([OmQrLayout]), so the reader never
/// hunts for finder patterns anywhere in the photo: it samples the module
/// grid at that rectangle through the scanner's own page homography, then
/// tries the four small versions, all four error-correction levels and all
/// eight masks until a candidate both checks out arithmetically and parses as
/// one of our payloads. Every attempt is a few thousand byte reads, so a miss
/// costs nothing worth measuring.
class OmQrReader {
  OmQrReader._();

  /// Decodes the payload printed on the sheet, or null when the sheet has no
  /// readable QR (an older print, a smudge, a cropped photo).
  static OmQrPayload? read(
    Uint8List luma,
    int width,
    int height,
    List<double> homography,
  ) {
    // The module grid is three or four pixels wide on the work image, so
    // half a pixel of registration error is enough to sample a neighbouring
    // module. Trying the centres and the eight half-pixel neighbours turns
    // that from a decode failure into a second attempt.
    for (final offsetY in _offsets) {
      for (final offsetX in _offsets) {
        for (var version = 1; version <= 4; version++) {
          final size = OmQrMatrix.sizeOf(version);
          final samples = _sampleModules(
            luma,
            width,
            height,
            homography,
            size,
            offsetX,
            offsetY,
          );
          if (samples == null) continue;
          final dark = _binarize(samples, size);
          if (!_hasFinderPatterns(dark, size)) continue;
          final reserved = _reservedMap(version, size);
          for (var ecc = 0; ecc < 4; ecc++) {
            final entry = OmQrMatrix.tables[ecc]![version - 1];
            final payload = _decode(
              dark,
              reserved,
              size,
              entry[0],
              entry[1],
              entry[2],
            );
            if (payload != null) return payload;
          }
        }
      }
    }
    return null;
  }

  /// Page-pixel nudges tried before a read is called a miss.
  static const List<double> _offsets = [0, 0.5, -0.5];

  /// Tries all eight masks for one block layout.
  static OmQrPayload? _decode(
    List<List<bool>> dark,
    List<List<bool>> reserved,
    int size,
    int dataPerBlock,
    int eccPerBlock,
    int blocks,
  ) {
    final needed = (dataPerBlock + eccPerBlock) * blocks;
    for (var mask = 0; mask < 8; mask++) {
      final stream = _codewords(dark, reserved, size, mask);
      if (stream.length < needed) continue;
      final blocksOut = <List<int>>[];
      if (!_deinterleave(
        stream,
        blocksOut,
        dataPerBlock,
        eccPerBlock,
        blocks,
      )) {
        continue;
      }
      final payload = _parseData(blocksOut);
      if (payload != null) return payload;
    }
    return null;
  }

  static bool _deinterleave(
    List<int> stream,
    List<List<int>> out,
    int dataPerBlock,
    int eccPerBlock,
    int blocks,
  ) {
    if (stream.length < (dataPerBlock + eccPerBlock) * blocks) return false;
    final data = List.generate(blocks, (_) => <int>[]);
    final ecc = List.generate(blocks, (_) => <int>[]);
    var index = 0;
    for (var i = 0; i < dataPerBlock; i++) {
      for (var b = 0; b < blocks; b++) {
        data[b].add(stream[index++]);
      }
    }
    for (var i = 0; i < eccPerBlock; i++) {
      for (var b = 0; b < blocks; b++) {
        ecc[b].add(stream[index++]);
      }
    }
    out.clear();
    for (var b = 0; b < blocks; b++) {
      final block = [...data[b], ...ecc[b]];
      if (!reedSolomonCorrect(block, eccPerBlock)) return false;
      out.add(block.sublist(0, dataPerBlock));
    }
    return true;
  }

  /// Reads the byte-mode header back out of the corrected data codewords.
  static OmQrPayload? _parseData(List<List<int>> dataBlocks) {
    final bits = <int>[];
    for (final block in dataBlocks) {
      for (final byte in block) {
        for (var bit = 7; bit >= 0; bit--) {
          bits.add((byte >> bit) & 1);
        }
      }
    }
    if (bits.length < 12) return null;
    var mode = 0;
    for (var i = 0; i < 4; i++) {
      mode = (mode << 1) | bits[i];
    }
    if (mode != 0x4) return null; // byte mode only
    var length = 0;
    for (var i = 4; i < 12; i++) {
      length = (length << 1) | bits[i];
    }
    if (length <= 0 || 12 + length * 8 > bits.length) return null;
    final bytes = <int>[];
    for (var i = 0; i < length; i++) {
      var byte = 0;
      for (var j = 0; j < 8; j++) {
        byte = (byte << 1) | bits[12 + i * 8 + j];
      }
      bytes.add(byte);
    }
    return OmQrPayload.parse(utf8.decode(bytes, allowMalformed: true));
  }

  /// Data codewords in placement order, unmasked with [mask].
  static List<int> _codewords(
    List<List<bool>> dark,
    List<List<bool>> reserved,
    int size,
    int mask,
  ) {
    final bits = <int>[];
    for (var right = size - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5;
      for (var vert = 0; vert < size; vert++) {
        for (var j = 0; j < 2; j++) {
          final c = right - j;
          final upward = ((right + 1) & 2) == 0;
          final r = upward ? size - 1 - vert : vert;
          if (reserved[r][c]) continue;
          bits.add(dark[r][c] ^ OmQrMatrix.maskBit(mask, r, c) ? 1 : 0);
        }
      }
    }
    final out = <int>[];
    for (var i = 0; i + 8 <= bits.length; i += 8) {
      var byte = 0;
      for (var j = 0; j < 8; j++) {
        byte = (byte << 1) | bits[i + j];
      }
      out.add(byte);
    }
    return out;
  }

  /// Which modules are function patterns for [version].
  static List<List<bool>> _reservedMap(int version, int size) {
    final reserved = List.generate(size, (_) => List.filled(size, false));
    void mark(int col, int row) {
      if (col >= 0 && col < size && row >= 0 && row < size) {
        reserved[row][col] = true;
      }
    }

    for (final corner in [
      [0, 0],
      [size - 7, 0],
      [0, size - 7],
    ]) {
      for (var dy = -1; dy <= 7; dy++) {
        for (var dx = -1; dx <= 7; dx++) {
          mark(corner[0] + dx, corner[1] + dy);
        }
      }
    }
    for (var i = 0; i < size; i++) {
      mark(i, 6);
      mark(6, i);
    }
    final align = OmQrMatrix._alignmentPositions(version);
    for (final cy in align) {
      for (final cx in align) {
        if ((cx == 6 && cy == 6) ||
            (cx == 6 && cy == size - 7) ||
            (cx == size - 7 && cy == 6)) {
          continue;
        }
        for (var dy = -2; dy <= 2; dy++) {
          for (var dx = -2; dx <= 2; dx++) {
            mark(cx + dx, cy + dy);
          }
        }
      }
    }
    for (var i = 0; i < 9; i++) {
      mark(8, i);
      mark(i, 8);
    }
    for (var i = 0; i < 8; i++) {
      mark(size - 1 - i, 8);
      mark(8, size - 1 - i);
    }
    return reserved;
  }

  /// Samples the module grid through the page homography, or null when the
  /// block falls outside the scanned area.
  static List<double>? _sampleModules(
    Uint8List luma,
    int width,
    int height,
    List<double> homography,
    int size,
    double offsetX,
    double offsetY,
  ) {
    final rect = OmQrLayout.pageRect;
    final step = rect.width / size;
    // Four points a quarter of a module out from the centre, all of them
    // well inside the printed module: averaging them is an anti-aliased
    // read that cannot reach into the neighbour, which a straight
    // centre-pixel pick would.
    final inset = step * 0.25;
    final samples = List<double>.filled(size * size, 0);
    for (var r = 0; r < size; r++) {
      for (var c = 0; c < size; c++) {
        final centreX = rect.left + (c + 0.5) * step + offsetX;
        final centreY = rect.top + (r + 0.5) * step + offsetY;
        var sum = 0.0;
        for (var sy = -1; sy <= 1; sy += 2) {
          for (var sx = -1; sx <= 1; sx += 2) {
            final pageX = centreX + sx * inset;
            final pageY = centreY + sy * inset;
            final w = homography[6] * pageX + homography[7] * pageY + 1;
            if (w.abs() < 1e-9) return null;
            final x = ((homography[0] * pageX +
                        homography[1] * pageY +
                        homography[2]) /
                    w)
                .round();
            final y = ((homography[3] * pageX +
                        homography[4] * pageY +
                        homography[5]) /
                    w)
                .round();
            if (x < 0 || y < 0 || x >= width || y >= height) return null;
            sum += luma[y * width + x];
          }
        }
        samples[r * size + c] = sum / 4;
      }
    }
    return samples;
  }

  /// Otsu threshold over the sampled modules; dark is below it.
  static List<List<bool>> _binarize(List<double> samples, int size) {
    final histogram = List<int>.filled(256, 0);
    for (final value in samples) {
      histogram[value.clamp(0, 255).round()]++;
    }
    final total = samples.length;
    var sum = 0.0;
    for (var i = 0; i < 256; i++) {
      sum += i * histogram[i];
    }
    var sumB = 0.0;
    var wB = 0;
    var best = 0.0;
    var threshold = 128;
    for (var t = 0; t < 256; t++) {
      wB += histogram[t];
      if (wB == 0) continue;
      final wF = total - wB;
      if (wF == 0) break;
      sumB += t * histogram[t];
      final mB = sumB / wB;
      final mF = (sum - sumB) / wF;
      final between = wB.toDouble() * wF * (mB - mF) * (mB - mF);
      if (between > best) {
        best = between;
        threshold = t;
      }
    }
    return [
      for (var r = 0; r < size; r++)
        [
          for (var c = 0; c < size; c++) samples[r * size + c] <= threshold,
        ],
    ];
  }

  /// A cheap sanity gate: at least two of the three finder patterns must look
  /// like finder patterns. Random texture almost never does.
  static bool _hasFinderPatterns(List<List<bool>> dark, int size) {
    bool finder(int col, int row) {
      for (var dy = 0; dy < 7; dy++) {
        for (var dx = 0; dx < 7; dx++) {
          final ring = dx == 0 || dx == 6 || dy == 0 || dy == 6;
          final core = dx >= 2 && dx <= 4 && dy >= 2 && dy <= 4;
          if (dark[row + dy][col + dx] != (ring || core)) return false;
        }
      }
      return true;
    }

    var found = 0;
    if (finder(0, 0)) found++;
    if (finder(size - 7, 0)) found++;
    if (finder(0, size - 7)) found++;
    return found >= 2;
  }
}

/// Base-36 helpers, used for the short paper token.
String base36Encode(int value) {
  if (value == 0) return '0';
  const digits = '0123456789abcdefghijklmnopqrstuvwxyz';
  final out = <String>[];
  var v = value;
  while (v > 0) {
    out.add(digits[v % 36]);
    v ~/= 36;
  }
  return out.reversed.join();
}

int? base36Decode(String text) {
  if (text.isEmpty) return null;
  var value = 0;
  for (final unit in text.codeUnits) {
    int digit;
    if (unit >= 0x30 && unit <= 0x39) {
      digit = unit - 0x30;
    } else if (unit >= 0x61 && unit <= 0x7A) {
      digit = unit - 0x61 + 10;
    } else {
      return null;
    }
    value = value * 36 + digit;
  }
  return value;
}
