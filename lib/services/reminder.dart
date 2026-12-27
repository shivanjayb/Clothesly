import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter/services.dart';

/// The morning reminder: one notification a day, at a time someone picks, that
/// opens Today. Off until they turn it on, and kept on this phone only.
///
/// The phone itself rings (`Reminder.kt`, and `Reminder` in `AppDelegate.swift`),
/// so it works with the app closed and after a restart. It says nothing about
/// the weather, because nothing has looked at the weather yet.
class Reminder {
  static const _phone = MethodChannel('clothesly/reminder');

  static bool get available =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// When it rings, or null while it is off; and whether the phone would show it.
  static Future<({TimeOfDay? time, bool allowed})> status() async {
    final status = (await _phone.invokeMapMethod<String, Object?>('status'))!;
    final minutes = status['minutes'] as int?;
    return (
      time: minutes == null ? null : TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      allowed: status['allowed'] as bool,
    );
  }

  /// Asks for permission the first time. False when it was refused, and then
  /// nothing has changed.
  static Future<bool> turnOn(TimeOfDay time) async =>
      (await _phone.invokeMethod<bool>('turnOn', time.hour * 60 + time.minute))!;

  static Future<void> turnOff() => _phone.invokeMethod('turnOff');

  /// The phone's own page for this app's notifications.
  static Future<void> openSettings() => _phone.invokeMethod('openSettings');

  /// Whether tapping the reminder is what opened the app. True once.
  static Future<bool> wasTapped() async {
    if (!available) return false;
    try {
      return await _phone.invokeMethod<bool>('wasTapped') ?? false;
    } catch (_) {
      return false; // the app opens either way
    }
  }

  /// Calls [open] when the reminder is tapped while the app is running.
  static void onTap(VoidCallback open) {
    if (!available) return;
    _phone.setMethodCallHandler((call) async {
      if (call.method == 'tapped') open();
    });
  }
}
