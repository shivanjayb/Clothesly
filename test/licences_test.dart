import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/screens/profile_screen.dart';
import 'package:shivanjay/theme/app_theme.dart';

import 'fake_account.dart';

void main() {
  final server = FakeAccount();
  setUpAll(() => FakeAccount.connect(() => server));

  testWidgets('Profile opens the licenses of what the app is made of', (tester) async {
    tester.view
      ..physicalSize = const Size(390, 3000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.theme, home: Scaffold(body: ProfileScreen(onNavTap: (_) {}))));
    Future<void> wait() async {
      for (var i = 0; i < 14; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    await wait();
    await tester.tap(find.text('Licenses'));
    await wait();
    expect(find.byType(LicensePage), findsOneWidget);
  });
}
