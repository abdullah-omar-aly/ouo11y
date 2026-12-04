import 'package:flutter_test/flutter_test.dart';

import 'package:ouo11y_flutter_example/main.dart';

void main() {
  // `main()` does not run here, so the SDK is not started: the button must still work
  // (every SDK call is a no-op before init).
  testWidgets('counts each tap of Send event', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());

    expect(find.text('ouo11y_flutter example'), findsOneWidget);
    expect(find.text('no session'), findsOneWidget);
    expect(find.text('Events sent: 0'), findsOneWidget);

    await tester.tap(find.text('Send event'));
    await tester.pump();

    expect(find.text('Events sent: 1'), findsOneWidget);

    await tester.tap(find.text('Restart session'));
    await tester.pump();
    expect(find.text('no session'), findsOneWidget);
  });
}
