import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shivanjay/main.dart';
import 'package:shivanjay/screens/profile_screen.dart';
import 'package:shivanjay/screens/signin_screen.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/local_store_io.dart' as disk;
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/sync.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/sync_line.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_account.dart';

void main() {
  late FakeAccount server;
  final db = DatabaseService();

  setUpAll(() => FakeAccount.connect(() => server));
  setUp(() {
    server = FakeAccount();
    return FakeAccount.signIn();
  });

  Future<void> wait(WidgetTester tester) async {
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> show(WidgetTester tester, Widget child, {double text = 1}) async {
    tester.view
      ..physicalSize = const Size(390, 3000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      onGenerateRoute: namedPage,
      theme: AppTheme.theme,
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
      home: Scaffold(body: child),
    ));
    await wait(tester);
  }

  /// Runs what a page would, while the clock of the test moves.
  Future<void> run(WidgetTester tester, Future<void> Function() work) async {
    var done = false;
    Object? failed;
    work().then((_) => done = true, onError: (Object e) {
      failed = e;
      done = true;
    });
    for (var i = 0; i < 60 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(failed, isNull);
    expect(done, isTrue);
  }

  Widget line() => SyncLine(wardrobe: true, onSignIn: () {});

  testWidgets('nothing to say while the account has everything', (tester) async {
    await show(tester, line());
    await run(tester, () => db.addCloth(name: 'Navy Tee', category: 'Top - Casual'));
    expect(server.clothes.length, 1);
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('offline: saved here, and Try again sends it', (tester) async {
    await show(tester, line());
    await run(tester, db.getClothes);
    server.online = false;
    await run(tester, () => db.addCloth(name: 'Navy Tee', category: 'Top - Casual'));
    await wait(tester);
    expect(find.text('Saved on this phone. It will sync when you’re online.'), findsOneWidget);
    expect(tester.getSize(find.bySemanticsLabel('Try again')).height, greaterThanOrEqualTo(44));
    await tester.tap(find.text('Try again'));
    await wait(tester);
    expect(find.text('Try again'), findsOneWidget); // still offline, and it says so
    server.online = true;
    await tester.tap(find.text('Try again'));
    await wait(tester);
    expect(find.byType(Text), findsNothing);
    expect(server.clothes.length, 1);
  });

  testWidgets('refused: names it, and discards only when asked twice', (tester) async {
    await show(tester, line(), text: 2);
    await run(tester, db.getClothes);
    server.online = false;
    await run(tester, () => db.addCloth(name: 'Navy Tee', category: 'Top - Casual'));
    server
      ..online = true
      ..refuse = (request, what) => what == 'POST clothes' ? http.Response('{"code":"23514","message":"no"}', 400, request: request) : null;
    await run(tester, Sync.tryAgain);
    await wait(tester);
    expect(find.text('Your change to “Navy Tee” couldn’t be saved to your account. It’s only on this phone.'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await wait(tester);
    expect(Sync.state.value.refused, 1);
    await tester.tap(find.text('Discard').last);
    await wait(tester);
    expect(find.byType(Text), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('signing out warns about what is only on this phone', (tester) async {
    await show(tester, ProfileScreen(onNavTap: (_) {}));
    server.online = false;
    await run(tester, () => db.addCloth(name: 'Navy Tee', category: 'Top - Casual'));
    await tester.ensureVisible(find.text('Sign out'));
    await tester.tap(find.text('Sign out'));
    await wait(tester);
    expect(find.text('Not everything is in your account'), findsOneWidget);
    expect(find.text('1 change is only on this phone. If you sign out now, it is lost.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await wait(tester);
    expect(DatabaseService.isSignedIn, isTrue);

    server.online = true; // asking again sends it first
    await tester.tap(find.text('Sign out'));
    await wait(tester);
    expect(find.text('You can sign back in at any time.'), findsOneWidget);
    expect(server.clothes.length, 1);
    await tester.tap(find.text('Sign out').last);
    await wait(tester);
    await wait(tester); // the server is told in the background
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(disk.memory!.keys.where((k) => k.contains(ann)), isEmpty);
  });

  testWidgets('signing out asks again when more came while they were reading', (tester) async {
    await show(tester, ProfileScreen(onNavTap: (_) {}));
    await tester.ensureVisible(find.text('Sign out'));
    await tester.tap(find.text('Sign out'));
    await wait(tester);
    server.online = false;
    await run(tester, () => db.addCloth(name: 'Navy Tee', category: 'Top - Casual'));
    await tester.tap(find.text('Sign out').last);
    await wait(tester);
    expect(DatabaseService.isSignedIn, isTrue);
    expect(find.text('Not everything is in your account'), findsOneWidget);
  });

  testWidgets('a guest can delete everything on the phone', (tester) async {
    await tester.runAsync(Supabase.instance.client.auth.signOut);
    await show(tester, ProfileScreen(onNavTap: (_) {}));
    await run(tester, () => db.addCloth(name: 'Navy Tee', category: 'Top - Casual'));
    await run(tester, () => db.updateProfile(location: 'Lisbon'));
    await run(tester, () => db.saveAbout(const AboutYou(job: 'Teacher')));
    await wait(tester);
    expect(find.text('Teacher'), findsOneWidget);
    for (final kept in ['recent-looks', 'scan/list', 'scan/theirs', 'photo_use', 'forecast']) {
      await tester.runAsync(() => LocalStore.write(kept, <String, Object>{}));
    }
    expect(find.text('Not signed in. Everything is kept on this phone.'), findsOneWidget);
    await tester.ensureVisible(find.text('Delete everything on this phone'));
    await tester.tap(find.text('Delete everything on this phone'));
    await wait(tester);
    expect(disk.memory, isNotEmpty);
    await tester.tap(find.text('Delete everything'));
    await wait(tester);
    expect(disk.memory, isEmpty);
    expect(find.text('Teacher'), findsNothing);
    expect(find.text('Lisbon'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await wait(tester);
    expect(disk.memory, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings the account got from another phone show here', (tester) async {
    await show(tester, ProfileScreen(onNavTap: (_) {}));
    server.edit(server.profile(), {'job': 'Teacher'});
    await run(tester, () => db.getProfile(fresh: true));
    await wait(tester);
    expect(find.text('Teacher'), findsOneWidget);
  });
}
