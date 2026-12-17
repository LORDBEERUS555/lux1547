import 'package:e1547/lux/lux.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ArstarSpeed', () {
    test('round-trips through encode/decode', () {
      final speed = ArstarSpeed(
        engine: 'qwen',
        tokensPerSecond: 6.25,
        timeToFirstTokenMs: 3200,
        tokens: 120,
        at: DateTime(2026, 12, 13),
      );
      final decoded = ArstarSpeed.decode(speed.encode());
      expect(decoded, isNotNull);
      expect(decoded!.engine, 'qwen');
      expect(decoded.tokensPerSecond, 6.25);
      expect(decoded.timeToFirstTokenMs, 3200);
      expect(decoded.tokens, 120);
    });

    test('decode rejects junk', () {
      expect(ArstarSpeed.decode(''), isNull);
      expect(ArstarSpeed.decode('not json'), isNull);
      expect(ArstarSpeed.decode('{"tps":"fast"}'), isNull);
    });

    test('the trial floor is 5 tok/s and 10 s to first token', () {
      ArstarSpeed make(double tps, int ttft) => ArstarSpeed(
        engine: 'qwen',
        tokensPerSecond: tps,
        timeToFirstTokenMs: ttft,
        tokens: 10,
        at: DateTime(2026),
      );
      expect(make(5, 10000).passesFloor, isTrue);
      expect(make(4.9, 5000).passesFloor, isFalse);
      expect(make(9, 10001).passesFloor, isFalse);
    });
  });

  group('arstarBubbleMaxWidth', () {
    test('phones keep the 85% rule exactly', () {
      expect(arstarBubbleMaxWidth(360), 306);
      expect(arstarBubbleMaxWidth(412), closeTo(350.2, 0.001));
    });

    test('wide screens are capped', () {
      expect(arstarBubbleMaxWidth(1920), 700);
      expect(arstarBubbleMaxWidth(1280), 700);
    });
  });

  group('ArstarBubble', () {
    Future<void> pumpBubble(
      WidgetTester tester, {
      required double screenWidth,
      required String text,
    }) async {
      tester.view.physicalSize = Size(screenWidth, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                ArstarBubble(
                  fromUser: true,
                  text: text,
                  maxWidth: arstarBubbleMaxWidth(screenWidth),
                  onRemember: () {},
                ),
              ],
            ),
          ),
        ),
      );
    }

    testWidgets('a one-line bubble hugs its text on a phone', (tester) async {
      await pumpBubble(tester, screenWidth: 412, text: 'Hello');
      final bubble = tester.getSize(find.byType(Container).first);
      // Before the fix this bubble was ~92dp tall and the full
      // 85% width; hugging means roughly one line plus padding.
      expect(bubble.height, lessThan(60));
      expect(bubble.width, lessThan(200));
    });

    testWidgets('a one-line bubble stays capped on a wide screen', (
      tester,
    ) async {
      await pumpBubble(tester, screenWidth: 1920, text: 'Hello');
      final bubble = tester.getSize(find.byType(Container).first);
      expect(bubble.height, lessThan(60));
      expect(bubble.width, lessThanOrEqualTo(700));
      expect(bubble.width, lessThan(200));
    });
  });

  group("What's New", () {
    test('fresh installs never see the dialog', () {
      expect(shouldShowWhatsNew('', '21.3.7'), isFalse);
    });

    test('same version never sees the dialog', () {
      expect(shouldShowWhatsNew('21.3.7', '21.3.7'), isFalse);
    });

    test('an upgrade sees the dialog', () {
      expect(shouldShowWhatsNew('21.3.6', '21.3.7'), isTrue);
    });

    test('entries since an unknown old version are just the newest', () {
      final entries = whatsNewEntriesSince('21.3.5');
      expect(entries, hasLength(1));
      expect(entries.single.version, '21.3.12');
    });

    test('entries since the current version are empty', () {
      expect(whatsNewEntriesSince('21.3.12'), isEmpty);
    });

    test('entries since 21.3.11 are just the 21.3.12 entry', () {
      final entries = whatsNewEntriesSince('21.3.11');
      expect(entries, hasLength(1));
      expect(entries.single.version, '21.3.12');
    });

    test('entries since 21.3.10 are the 21.3.12 and 21.3.11 entries', () {
      final entries = whatsNewEntriesSince('21.3.10');
      expect(entries, hasLength(2));
      expect(entries.first.version, '21.3.12');
      expect(entries.last.version, '21.3.11');
    });

    test('entries since 21.3.9 are the three newest entries', () {
      final entries = whatsNewEntriesSince('21.3.9');
      expect(entries, hasLength(3));
      expect(entries.first.version, '21.3.12');
      expect(entries.last.version, '21.3.10');
    });

    test('the credits name the real projects', () {
      final credits = whatsNewCredits.join(' ');
      expect(credits, contains('Clynamic'));
      expect(credits, contains('binaryfloof'));
      expect(credits, contains('huihui-ai'));
      expect(credits, contains('Qwen'));
      expect(credits, contains('llama.cpp'));
    });
  });

  group('honesty instruction', () {
    test('the brief carries the no-fake-browsing rule', () {
      final brief = buildArstarBrief(
        memories: const ArstarMemories(),
        thread: const ArstarThread(),
        newMessage: 'look for posts tagged urethra_x-ray',
      );
      expect(brief, contains('HONESTY ABOUT WHAT YOU CAN DO'));
      expect(brief, contains('cannot browse'));
      expect(arstarPersona, contains('cannot'));
      expect(arstarPersona, contains('browse'));
    });
  });
}
