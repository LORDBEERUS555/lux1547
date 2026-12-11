import 'package:e1547/shared/widget/navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// Lux1547 v4.1 regression tests for the drawer navigation fix.
///
/// Before the fix, unique drawer destinations were opened with
/// pushNamedAndRemoveUntil and an always-false predicate: the
/// page became the only route on the stack, and Android's back
/// gesture exited the app from it. The fix keeps the engine home
/// route underneath, so back pops home.
class _FakePage extends StatelessWidget {
  const _FakePage(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      drawer: const RouterDrawer(),
      body: Center(child: Text('$name body')),
    );
  }
}

Widget _harness(RouterDrawerController controller) {
  return ChangeNotifierProvider<RouterDrawerController>.value(
    value: controller,
    child: MaterialApp(routes: controller.routes),
  );
}

RouterDrawerController _controller() {
  return RouterDrawerController(
    destinations: [
      NamedRouterDrawerDestination(
        path: '/',
        name: 'Home',
        icon: const Icon(Icons.home),
        unique: true,
        builder: (context) => const _FakePage('Home'),
      ),
      NamedRouterDrawerDestination(
        path: '/shelf',
        name: 'Shelf',
        icon: const Icon(Icons.local_library),
        unique: true,
        builder: (context) => const _FakePage('Shelf'),
      ),
    ],
  );
}

void main() {
  testWidgets('unique destination keeps home underneath: back pops home', (
    tester,
  ) async {
    await tester.pumpWidget(_harness(_controller()));
    await tester.pumpAndSettle();
    expect(find.text('Home body'), findsOneWidget);

    final NavigatorState navigator = tester.state(find.byType(Navigator));
    expect(navigator.canPop(), isFalse);

    // Open the drawer and go to the shelf.
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shelf'));
    await tester.pumpAndSettle();

    expect(find.text('Shelf body'), findsOneWidget);
    // The whole point of the fix: something is underneath, so
    // the back gesture has somewhere to go.
    expect(navigator.canPop(), isTrue);

    // System back must land on Home, not leave the app.
    // (handlePopRoute is the signal the Android back button and
    // gesture send; there is deliberately no on-screen back
    // button to tap.)
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Home body'), findsOneWidget);
    expect(navigator.canPop(), isFalse);
  });

  testWidgets('drawer marks the on-screen destination as selected', (
    tester,
  ) async {
    await tester.pumpWidget(_harness(_controller()));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shelf'));
    await tester.pumpAndSettle();

    // Reopen the drawer from the shelf: Shelf is selected, and
    // navigating back to Home from here also keeps a sane stack.
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    final ListTile shelfTile = tester.widget(
      find.ancestor(of: find.text('Shelf'), matching: find.byType(ListTile)),
    );
    expect(shelfTile.selected, isTrue);

    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('Home body'), findsOneWidget);
    final NavigatorState navigator = tester.state(find.byType(Navigator));
    expect(navigator.canPop(), isFalse);
  });
}
