import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:divine_passport/screens/give_screen.dart';
import 'package:divine_passport/theme.dart';

void main() {
  testWidgets('Give screen shows manual payment details without checkout',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: const GiveScreen(),
    ));

    expect(find.text('Mobile Money'), findsOneWidget);
    expect(find.text('MTN Ghana'), findsOneWidget);
    expect(find.text('0544379855'), findsOneWidget);
    expect(find.text('Enoch Aminu'), findsOneWidget);
    expect(find.text('1441000219801'), findsOneWidget);
    expect(find.text('1441000332251'), findsOneWidget);
    expect(find.text('3441002202920'), findsOneWidget);
    expect(find.text('3441002202950'), findsOneWidget);
    expect(find.text('3441002202949'), findsOneWidget);
    expect(find.text('Continue to secure checkout'), findsNothing);
    expect(find.text('Show bank instructions'), findsNothing);
  });

  testWidgets('Give screen scrolls with multiple tabs mounted',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: const Scaffold(
        body: IndexedStack(
          index: 0,
          children: [GiveScreen(), GiveScreen()],
        ),
      ),
    ));

    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
