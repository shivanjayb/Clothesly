import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/main.dart';
import 'package:shivanjay/screens/profile_screen.dart';
import 'package:shivanjay/screens/signin_screen.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/local_store_io.dart' as disk;
import 'package:shivanjay/services/sync.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/rail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_account.dart';

/// What a review of the whole app found just before its first release.
void main() {
  late FakeAccount account;
  final db = DatabaseService();

  setUpAll(() => FakeAccount.connect(() => account));
  setUp(() async {
    account = FakeAccount();
    await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
    Sync.patience = const Duration(milliseconds: 200);
  });

  Future<void> wait(WidgetTester tester, [int frames = 12]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> press(WidgetTester tester, String words) async {
    final it = find.text(words);
    if (it.evaluate().isEmpty) await tester.scrollUntilVisible(it, 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(it.last);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(it.last);
  }

  testWidgets('a rail of two hundred pieces only holds those near the front', (tester) async {
    final built = <int>{};
    var front = 0;
    Widget rail([int? show]) => MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(800, 600), disableAnimations: true),
            child: Rail(
              lineKey: 'coats', count: 200, height: 400, pieceWidth: 300, show: show,
              onFocus: (i) => front = i,
              builder: (_, i, _, _, _) {
                built.add(i);
                return Text('$i');
              },
            ),
          ),
        );
    await tester.pumpWidget(rail());
    await tester.pump();
    expect(built.length, inInclusiveRange(4, 20));
    built.clear();
    await tester.pumpWidget(rail(150));
    await tester.pump();
    await tester.pump();
    expect(front, 150);
    expect(built, containsAll([145, 150, 155]));
    expect(built.where((i) => i > 100).length, lessThan(30));
    // All that can be seen from here is there.
    for (var i = 146; i <= 154; i++) {
      expect(find.text('$i'), findsOneWidget);
    }
  });

  testWidgets('signing out leaves the app also from another tab', (tester) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await FakeAccount.signIn();
    final tab = ValueNotifier(0);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.theme,
      onGenerateRoute: namedPage,
      home: Scaffold(
        body: ValueListenableBuilder(
          valueListenable: tab,
          builder: (_, at, _) => at == 0 ? ProfileScreen(onNavTap: (_) {}) : const Text('Today'),
        ),
      ),
    ));
    await wait(tester);
    await press(tester, 'Sign out');
    await wait(tester);
    account.delay = const Duration(seconds: 1);
    await tester.tap(find.text('Sign out').last);
    await tester.pump(const Duration(milliseconds: 100));
    tab.value = 1;
    await wait(tester, 30);
    expect(Supabase.instance.client.auth.currentUser, isNull);
    expect(find.byType(SignInScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 3));
  });

  test('a model the database has no place for counts as only on this phone', () async {
    account.hasModel = false;
    await FakeAccount.signIn();
    await db.getProfile(fresh: true);
    expect(await Sync.finish(), (waiting: 0, refused: 0, failing: false, signedOut: false));
    await db.saveModel({'hair': 'long'});
    expect((await Sync.finish()).waiting, 1);
    account.hasModel = true;
    account.profile()['model'] = null;
    await db.getProfile(fresh: true);
    expect((await Sync.finish()).waiting, 0);
    expect(account.profile()['model'], {'hair': 'long'});
  });

  test('a photo that didn’t fit leaves nothing half-written behind', () async {
    final folder = await Directory.systemTemp.createTemp('store');
    final before = disk.storeFolder;
    disk.storeFolder = () async => folder;
    addTearDown(() async {
      disk.storeFolder = before;
      await folder.delete(recursive: true);
    });
    // Something in its place makes the last step fail, as a full disk does the first.
    await Directory('${folder.path}/store/photos/a.jpg/x').create(recursive: true);
    await expectLater(disk.writeBytes('photos/a.jpg', Uint8List(100000)), throwsA(anything));
    expect(File('${folder.path}/store/photos/a.jpg.part').existsSync(), isFalse);
  });
}
