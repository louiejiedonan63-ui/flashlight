import 'package:flutter_test/flutter_test.dart';

import 'package:flashlight/main.dart';

void main() {
  testWidgets('shows flashlight controls and initial off state', (
    tester,
  ) async {
    await tester.pumpWidget(const FlashlightApp());

    expect(find.text('FLASHLIGHT'), findsOneWidget);
    expect(find.text('FLASHLIGHT OFF'), findsOneWidget);
    expect(find.text('SOS'), findsOneWidget);
    expect(find.text('STROBE'), findsOneWidget);
  });
}
