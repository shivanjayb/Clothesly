import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/ui.dart';
import 'signin_screen.dart';

class ProfileScreen extends StatefulWidget {
  final ValueChanged<NavTab> onNavTap;

  const ProfileScreen({super.key, required this.onNavTap});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _db = DatabaseService();

  bool _locating = false;
  bool _morningNotif = true;
  bool _rainAlerts = true;
  double _tempSensitivity = 0.5;
  bool _celsius = true;
  final _locationCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final data = await _db.getProfile();
    if (data != null && mounted) {
      setState(() {
        _tempSensitivity = (data['temp_sensitivity'] as num?)?.toDouble() ?? 0.5;
        _celsius = data['temp_unit'] != 'Fahrenheit';
        _locationCtrl.text = data['location'] ?? '';
      });
    }
  }

  Future<void> _saveSettings() async {
    await _db.updateProfile(
      tempSensitivity: _tempSensitivity,
      tempUnit: _celsius ? 'Celsius' : 'Fahrenheit',
      location: _locationCtrl.text.trim(),
    );
  }

  void _toast(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));

  Future<void> _detectLocation() async {
    setState(() => _locating = true);
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.whileInUse && permission != LocationPermission.always) {
        throw 'Location access is off. You can type a city instead.';
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
      final city = await WeatherService().getPreciseCityName(pos.latitude, pos.longitude);
      setState(() => _locationCtrl.text = city);
      await _saveSettings();
      if (mounted) _toast('Location set to $city');
    } catch (e) {
      if (mounted) _toast(e is String ? e : "Couldn't find your location. Type a city instead.");
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _signOut() async {
    final confirmed = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        message: const Text('You can sign back in at any time.'),
        actions: [
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign out'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
      ),
    );
    if (confirmed != true) return;
    await AuthService().signOut();
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const SignInScreen()),
        (route) => false,
      );
    }
  }

  @override
  void dispose() {
    _locationCtrl.dispose();
    super.dispose();
  }

  String get _modeText {
    if (_tempSensitivity < 0.4) return 'You run cold — expect an extra layer even on mild days.';
    if (_tempSensitivity > 0.6) return 'You run warm — lighter fabrics show up sooner.';
    return 'Balanced — suggestions follow the forecast as-is.';
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService().currentUser;
    final name = (user?.userMetadata?['full_name'] as String?)?.trim();
    final displayName = (name == null || name.isEmpty) ? 'Guest' : name;

    return LargeTitlePage(
      title: 'Profile',
      slivers: [
        // Account
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, 0),
            child: SurfaceCard(
              child: Row(
                children: [
                  InitialsAvatar(name: displayName),
                  const SizedBox(width: Space.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(displayName, style: AppText.title3(), maxLines: 1, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text(user?.email ?? 'Not signed in',
                            style: AppText.subhead(), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // Thermal comfort
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.lg, Space.xxl, Space.lg, Space.sm),
                  child: Text('HOW YOU FEEL TEMPERATURE', style: AppText.overline()),
                ),
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(CupertinoIcons.snow, color: AppColors.cold, size: 20),
                          Expanded(
                            child: Semantics(
                              label: 'Temperature sensitivity',
                              value: _tempSensitivity < 0.4
                                  ? 'Runs cold'
                                  : _tempSensitivity > 0.6
                                      ? 'Runs warm'
                                      : 'Balanced',
                              child: CupertinoSlider(
                                value: _tempSensitivity,
                                activeColor: AppColors.accent,
                                onChanged: (v) {
                                  final crossed = (v < 0.4) != (_tempSensitivity < 0.4) ||
                                      (v > 0.6) != (_tempSensitivity > 0.6);
                                  if (crossed) HapticFeedback.selectionClick();
                                  setState(() => _tempSensitivity = v);
                                },
                                onChangeEnd: (_) => _saveSettings(),
                              ),
                            ),
                          ),
                          const Icon(CupertinoIcons.sun_max_fill, color: AppColors.warm, size: 20),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('I run cold', style: AppText.caption()),
                            Text('I run warm', style: AppText.caption()),
                          ],
                        ),
                      ),
                      const SizedBox(height: Space.md),
                      AnimatedSwitcher(
                        duration: Motion.of(context, Motion.quick),
                        child: Text(_modeText,
                            key: ValueKey(_modeText), style: AppText.subhead(color: AppColors.ink)),
                      ),
                      const SizedBox(height: Space.lg),
                      const Divider(),
                      const SizedBox(height: Space.md),
                      Row(
                        children: [
                          Expanded(child: Text('Units', style: AppText.body())),
                          SizedBox(
                            width: 132,
                            child: AppSegmented<bool>(
                              segments: const {true: '°C', false: '°F'},
                              value: _celsius,
                              onChanged: (v) {
                                setState(() => _celsius = v);
                                _saveSettings();
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        // Location
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.lg, Space.xxl, Space.lg, Space.sm),
                  child: Text('LOCATION', style: AppText.overline()),
                ),
                SurfaceCard(
                  child: Column(
                    children: [
                      AppTextField(
                        label: 'City',
                        controller: _locationCtrl,
                        hint: 'e.g. London',
                        capitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) async {
                          await _saveSettings();
                          if (mounted) _toast('Location saved');
                        },
                      ),
                      const SizedBox(height: Space.md),
                      AppButton(
                        label: 'Use my current location',
                        icon: CupertinoIcons.location_fill,
                        variant: ButtonVariant.tinted,
                        loading: _locating,
                        onPressed: _detectLocation,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, 0),
                  child: Text('Your location is only used to fetch local weather.', style: AppText.footnote()),
                ),
              ],
            ),
          ),
        ),

        // Notifications
        SliverToBoxAdapter(
          child: InsetGroup(
            header: 'Notifications',
            children: [
              ListRow(
                leading: const IconTile(CupertinoIcons.sunrise_fill, color: AppColors.warm),
                title: 'Morning outfit',
                subtitle: 'Every day at 7:00',
                trailing: AppSwitch(value: _morningNotif, onChanged: (v) => setState(() => _morningNotif = v)),
              ),
              ListRow(
                leading: const IconTile(CupertinoIcons.cloud_rain_fill, color: AppColors.rain),
                title: 'Rain alerts',
                subtitle: 'When rain moves in unexpectedly',
                trailing: AppSwitch(value: _rainAlerts, onChanged: (v) => setState(() => _rainAlerts = v)),
              ),
            ],
          ),
        ),

        // Sign out
        SliverToBoxAdapter(
          child: InsetGroup(
            footer: 'Your data is only used to personalise outfit suggestions and is never sold or shared.',
            children: [
              ListRow(
                title: 'Sign out',
                titleColor: AppColors.danger,
                onTap: _signOut,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
