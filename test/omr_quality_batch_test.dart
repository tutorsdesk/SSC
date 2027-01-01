import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:tutors_desk/services/omr/omr_quality.dart';

OmFrameQuality frame({
  double sharpness = 80,
  double paperFrac = 0.6,
  int marks = 4,
  bool quad = true,
}) =>
    OmFrameQuality(
      sharpness: sharpness,
      paperFrac: paperFrac,
      marks: marks,
      quad: quad
          ? const [
              Offset(0.1, 0.1),
              Offset(0.9, 0.1),
              Offset(0.9, 0.9),
              Offset(0.1, 0.9),
            ]
          : null,
      frameW: 1280,
      frameH: 720,
    );

void main() {
  group('batch capture gate', () {
    test('a sharp, fully framed sheet may be taken', () {
      expect(omrBatchReady(frame()), isTrue);
    });

    test('a soft frame never fires, however well framed', () {
      // Still good enough for the single-shot guide — not for batch.
      expect(frame(sharpness: 45).ready, isTrue);
      expect(omrBatchReady(frame(sharpness: 45)), isFalse);
      expect(omrBatchReady(frame(sharpness: 0)), isFalse);
    });

    test('two corner marks are enough to guide, not to capture', () {
      expect(frame(marks: 2).ready, isTrue);
      expect(omrBatchReady(frame(marks: 2)), isFalse);
      expect(omrBatchReady(frame(marks: 3)), isFalse);
      expect(omrBatchReady(frame(marks: 4)), isTrue);
    });

    test('the sharpness threshold is inclusive and is the only new one', () {
      expect(omrBatchSharpness, greaterThan(40));
      expect(omrBatchReady(frame(sharpness: omrBatchSharpness)), isTrue);
      expect(omrBatchReady(frame(sharpness: omrBatchSharpness - 0.1)), isFalse);
    });

    test('no sheet outline, or a sheet too small, blocks capture', () {
      expect(omrBatchReady(frame(quad: false)), isFalse);
      expect(omrBatchReady(frame(paperFrac: 0.2)), isFalse);
    });
  });
}
