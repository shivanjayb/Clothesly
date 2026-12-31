import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/reminder.dart';
import '../theme/app_theme.dart';
import 'ui.dart';

/// Profile's switch for the morning reminder, and the time it comes.
class ReminderCard extends StatefulWidget {
  const ReminderCard({super.key});

  @override
  State<ReminderCard> createState() => _ReminderCardState();
}

class _ReminderCardState extends State<ReminderCard> with WidgetsBindingObserver {
  bool _on = false;
  bool _allowed = true;
  TimeOfDay _time = const TimeOfDay(hour: 7, minute: 30);
  bool _loaded = false;
  bool _busy = false;
  bool _refused = false; // just now, by the person or by the phone's settings
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // They may be back from the phone's settings.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) _load();
  }

  Future<void> _load() async {
    try {
      final status = await Reminder.status();
      if (!mounted || _busy) return;
      setState(() {
        _loaded = true;
        _on = status.time != null;
        _allowed = status.allowed;
        if (status.allowed) _refused = false;
        _time = status.time ?? _time;
      });
    } catch (_) {
      if (mounted) setState(() => _problem = "Couldn't read your reminder.");
    }
  }

  /// [time] null turns it off. The switch only moves once the phone agrees.
  Future<void> _set(TimeOfDay? time) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
      _refused = false;
    });
    try {
      var done = true;
      time == null ? await Reminder.turnOff() : done = await Reminder.turnOn(time);
      if (!mounted) return;
      setState(() {
        if (time == null) {
          _on = false;
        } else if (done) {
          _on = _allowed = true;
          _time = time;
        } else {
          _refused = true;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _problem = "Couldn't change your reminder. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickTime() async {
    final picked = await showAppSheet<TimeOfDay>(context, builder: (_) => _TimeSheet(_time));
    if (picked != null && picked != _time && mounted) await _set(picked);
  }

  @override
  Widget build(BuildContext context) {
    final blocked = _refused || (_on && !_allowed);
    return Column(
      children: [
        InsetGroup(
          gutter: false,
          topGap: false,
          footer: 'One notification a day, at about ${_time.format(context)}. It opens Today.',
          children: [
            ListRow(
              title: 'Tell me when to get dressed',
              trailing: AppSwitch(value: _on, onChanged: (on) => _loaded ? _set(on ? _time : null) : _load()),
            ),
            if (_on)
              ListRow(
                title: 'Time',
                subtitle: _time.format(context),
                trailing: const Icon(CupertinoIcons.chevron_forward, size: 16, color: AppColors.inkTertiary),
                onTap: _pickTime,
              ),
            if (blocked)
              const ListRow(
                title: 'Open Settings',
                titleColor: AppColors.accent,
                onTap: Reminder.openSettings,
              ),
          ],
        ),
        if (blocked || _problem != null) ...[
          const SizedBox(height: Space.md),
          FormMessage(_problem ??
              'Your phone isn’t letting Clothesly send notifications. Allow them in Settings to get this reminder.'),
        ],
      ],
    );
  }
}

class _TimeSheet extends StatefulWidget {
  final TimeOfDay time;
  const _TimeSheet(this.time);

  @override
  State<_TimeSheet> createState() => _TimeSheetState();
}

class _TimeSheetState extends State<_TimeSheet> {
  late TimeOfDay _time = widget.time;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(header: true, child: Text('Remind me at', style: AppText.title2())),
            const SizedBox(height: Space.md),
            SizedBox(
              height: 180,
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.time,
                initialDateTime: DateTime(2000, 1, 1, _time.hour, _time.minute),
                use24hFormat: MediaQuery.alwaysUse24HourFormatOf(context),
                onDateTimeChanged: (t) => _time = TimeOfDay.fromDateTime(t),
              ),
            ),
            const SizedBox(height: Space.lg),
            AppButton(label: 'Set the time', onPressed: () => Navigator.of(context).pop(_time)),
          ],
        ),
      );
}
