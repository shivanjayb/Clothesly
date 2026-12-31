import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/reminder.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/reminder_card.dart';
import 'package:shivanjay/widgets/ui.dart';

/// A phone that keeps a reminder, with notifications allowed or not.
class _Phone {
  int? minutes;
  bool allowed = true; // in its settings
  bool saysYes = true; // to the question
  bool broken = false;
  final asked = <String>[];

  Future<Object?> answer(MethodCall call) async {
    asked.add(call.method);
    if (broken) throw PlatformException(code: 'no');
    switch (call.method) {
      case 'status':
        return {'minutes': minutes, 'allowed': allowed};
      case 'turnOn':
        allowed = saysYes;
        if (saysYes) minutes = call.arguments as int;
        return saysYes;
      case 'turnOff':
        minutes = null;
    }
    return null;
  }
}

void main() {
  late _Phone phone;

  Future<void> show(WidgetTester tester, {double text = 1, Size size = const Size(390, 844)}) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('clothesly/reminder'), phone.answer);
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.theme,
      home: const Scaffold(body: SingleChildScrollView(child: ReminderCard())),
    ));
    await tester.pump();
  }

  Future<void> flip(WidgetTester tester) async {
    await tester.tap(find.byType(CupertinoSwitch));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  bool on(WidgetTester tester) => tester.widget<AppSwitch>(find.byType(AppSwitch)).value;

  setUp(() => phone = _Phone());

  testWidgets('is off, and asks nothing until it is turned on', (tester) async {
    await show(tester);
    expect(on(tester), isFalse);
    expect(find.text('Time'), findsNothing);
    expect(find.textContaining('at about 7:30 AM'), findsOneWidget); // before anyone can see the clock
    expect(phone.asked, ['status']);
  });

  testWidgets('turns on at half past seven, and off again', (tester) async {
    await show(tester);
    await flip(tester);
    expect(phone.minutes, 7 * 60 + 30);
    expect(on(tester), isTrue);
    expect(find.text('7:30 AM'), findsOneWidget);
    await flip(tester);
    expect(phone.minutes, isNull);
    expect(on(tester), isFalse);
  });

  testWidgets('a refused question leaves it off and points to Settings', (tester) async {
    phone.saysYes = false;
    await show(tester);
    await flip(tester);
    expect(on(tester), isFalse);
    expect(find.textContaining('isn’t letting Clothesly'), findsOneWidget);
    await tester.tap(find.text('Open Settings'));
    expect(phone.asked.last, 'openSettings');

    // Allowed there; back in the app the message is gone.
    phone.allowed = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    expect(find.text('Open Settings'), findsNothing);
  });

  testWidgets('says so when notifications were switched off later', (tester) async {
    phone
      ..minutes = 480
      ..allowed = false;
    await show(tester);
    expect(on(tester), isTrue);
    expect(find.text('8:00 AM'), findsOneWidget);
    expect(find.text('Open Settings'), findsOneWidget);
  });

  testWidgets('another time is only shown once the phone has it', (tester) async {
    phone.minutes = 480;
    await show(tester);
    Future<void> pick() async {
      await tester.tap(find.text('Time'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.drag(find.text('8').first, const Offset(0, 40)); // an hour or so earlier
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Set the time'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    phone.broken = true;
    await pick();
    expect(find.text('8:00 AM'), findsOneWidget);
    expect(find.textContaining("Couldn't change"), findsOneWidget);
    phone.broken = false;
    await pick();
    expect(phone.minutes, lessThan(480));
    expect(find.text('8:00 AM'), findsNothing);
  });

  testWidgets('fits a small phone with very large text, picker included', (tester) async {
    phone
      ..minutes = 480
      ..allowed = false;
    await show(tester, text: 2, size: const Size(320, 568));
    await tester.tap(find.text('Time'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Set the time'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('opens the app on Today only for a tap, and never breaks the start', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    expect(await Reminder.wasTapped(), isFalse); // nobody answers here
  });
}
