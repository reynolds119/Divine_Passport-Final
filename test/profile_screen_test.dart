import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:divine_passport/core/models.dart';
import 'package:divine_passport/core/session.dart';
import 'package:divine_passport/screens/profile_screen.dart';
import 'package:divine_passport/theme.dart';

void main() {
  testWidgets('account deletion requires password confirmation',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final session = Session()
      ..signedIn(const Profile(
        userId: 'member-id',
        email: 'member@example.com',
      ));

    await tester.pumpWidget(SessionScope(
      session: session,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const Scaffold(body: ProfileScreen()),
      ),
    ));

    final deleteButton = find.widgetWithText(OutlinedButton, 'Delete account');
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();

    expect(find.text('Delete your account?'), findsOneWidget);
    final confirm = tester
        .widget<TextButton>(find.widgetWithText(TextButton, 'Delete account'));
    expect(confirm.onPressed, isNull);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Delete your account?'), findsNothing);
  });
}
