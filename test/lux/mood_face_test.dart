import 'package:e1547/lux/widget/drawer_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lux1547 v4.1: the mood face is a pure function of the dial
/// position — it must render at every position without error and
/// repaint whenever the position changes (that is what makes the
/// expression move smoothly while the dial is dragged).
void main() {
  Future<CustomPainter?> painterAt(WidgetTester tester, double value) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: MoodFace(value: value)),
        ),
      ),
    );
    final CustomPaint paint = tester.widget(
      find.descendant(
        of: find.byType(MoodFace),
        matching: find.byType(CustomPaint),
      ),
    );
    return paint.painter;
  }

  testWidgets('renders across the whole dial range', (tester) async {
    for (final value in [0.0, 0.2, 0.4, 0.55, 0.7, 0.85, 1.0]) {
      await painterAt(tester, value);
      expect(find.byType(MoodFace), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('repaints when the value changes, and only then', (tester) async {
    final CustomPainter? soft = await painterAt(tester, 0.1);
    final CustomPainter? mid = await painterAt(tester, 0.5);
    final CustomPainter? wild = await painterAt(tester, 1);
    final CustomPainter? wildAgain = await painterAt(tester, 1);

    expect(soft, isNotNull);
    expect(mid!.shouldRepaint(soft!), isTrue);
    expect(wild!.shouldRepaint(mid), isTrue);
    expect(wildAgain!.shouldRepaint(wild), isFalse);
  });
}
