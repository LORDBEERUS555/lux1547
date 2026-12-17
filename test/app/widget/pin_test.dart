import 'package:e1547/app/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

void main() {
  setUpAll(initializeTestApp);

  Future<void> type(WidgetTester tester, String pin) async {
    for (final String digit in pin.split('')) {
      await tester.tap(find.text(digit));
      await tester.pump();
    }
  }

  testWidgets('the classic pad shows dots and no sky elements', (tester) async {
    String? entered;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PinEntry(
            title: 'Enter your PIN',
            onEntered: (pin) {
              entered = pin;
              return null;
            },
          ),
        ),
      ),
    );

    expect(find.byType(PinDots), findsOneWidget);
    expect(find.byType(SkyPinProgress), findsNothing);

    await type(tester, '1234');
    expect(entered, '1234');
  });

  testWidgets('the weather pad gathers sky elements instead of dots', (
    tester,
  ) async {
    String? entered;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PinEntry(
            title: 'Enter your PIN',
            weatherStyle: true,
            skyIcon: Icons.cloud,
            onEntered: (pin) {
              entered = pin;
              return null;
            },
          ),
        ),
      ),
    );

    expect(find.byType(PinDots), findsNothing);
    expect(find.byType(SkyPinProgress), findsOneWidget);
    expect(find.byIcon(Icons.cloud), findsNothing);

    await type(tester, '12');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.cloud), findsNWidgets(2));

    await type(tester, '34');
    expect(entered, '1234');
  });

  testWidgets('the weather pad delete key removes a sky element', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PinEntry(
            title: 'Enter your PIN',
            weatherStyle: true,
            skyIcon: Icons.star,
            onEntered: (pin) => null,
          ),
        ),
      ),
    );

    await type(tester, '123');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.star), findsNWidgets(3));

    await tester.tap(find.byIcon(Icons.backspace));
    await tester.pump();
    expect(find.byIcon(Icons.star), findsNWidgets(2));
  });
}
