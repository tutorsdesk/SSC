// Emulator smoke test: the app's root widget builds and shows a MaterialApp.
// Run on a device with:
//   flutter test integration_test/app_smoke_test.dart -d <device-id>
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tutors_desk/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('app builds and shows a MaterialApp', (tester) async {
    await tester.pumpWidget(const ALearningApp());
    // Let the first frame and any short startup animations settle.
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(MaterialApp), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
