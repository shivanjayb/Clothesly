import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/location_service.dart';
import '../services/style_profile.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/glass_controls.dart';
import '../widgets/ui.dart';
import '../widgets/links.dart';
import '../widgets/style_card.dart';
import 'signin_screen.dart';
import 'style_setup_screen.dart';

class ProfileScreen extends StatefulWidget {
  final ValueChanged<NavTab> onNavTap;

  const ProfileScreen({super.key, required this.onNavTap});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _db = DatabaseService();
  final _locationCtrl = TextEditingController();
  final _cityFocus = FocusNode();

  double _tempSensitivity = 0.5;
  bool _celsius = true;
  String _savedCity = '';
  StyleProfile? _style;
  bool _loaded = false;

  bool _locating = false;
  bool _checkingCity = false;
  String? _cityError;
  String? _cityStatus;
  String? _prefsError;
  bool _deleting = false;
  String? _accountError; // beside the button, which is far below _prefsError

  @override
  void initState() {
    super.initState();
    _loadProfile();
    // Save a typed city when the field loses focus, not only on "Done".
    _cityFocus.addListener(() {
      if (!_cityFocus.hasFocus) _saveCity();
    });
  }

  Future<void> _loadProfile() async {
    try {
      final data = await _db.getProfile();
      if (!mounted) return;
      if (data == null) return setState(() => _loaded = true);
      setState(() {
        _loaded = true;
        _prefsError = null;
        _style = StyleProfile.fromRow(data);
        _tempSensitivity = (data['temp_sensitivity'] as num?)?.toDouble() ?? 0.5;
        _celsius = data['temp_unit'] != 'Fahrenheit';
        _savedCity = (data['location'] as String?) ?? '';
        _locationCtrl.text = _savedCity;
      });
    } catch (_) {
      if (mounted) setState(() => _prefsError = "Couldn't load your settings. Pull down to try again.");
    }
  }

  String _saveFailure(Object e) =>
      e is NotSignedInException ? 'Sign in to save your settings.' : "Couldn't save. Check your connection.";

  Future<void> _savePrefs({double? sensitivity, bool? celsius}) async {
    final previous = (_tempSensitivity, _celsius);
    setState(() {
      _prefsError = null;
      if (sensitivity != null) _tempSensitivity = sensitivity;
      if (celsius != null) _celsius = celsius;
    });
    try {
      await _db.updateProfile(
        tempSensitivity: sensitivity,
        tempUnit: celsius == null ? null : (celsius ? 'Celsius' : 'Fahrenheit'),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _tempSensitivity = previous.$1; // revert the control
        _celsius = previous.$2;
        _prefsError = _saveFailure(e);
      });
    }
  }

  /// Validates the city against the weather service, then saves it.
  Future<void> _saveCity({String? city}) async {
    final value = (city ?? _locationCtrl.text).trim();
    if (value.isEmpty || value == _savedCity || _checkingCity) return;
    setState(() {
      _checkingCity = true;
      _cityError = null;
      _cityStatus = null;
    });
    try {
      await WeatherService().getWeather(value);
      await _db.updateProfile(location: value);
      if (!mounted) return;
      setState(() {
        _savedCity = value;
        _locationCtrl.text = value;
        _cityStatus = 'Saved. Used whenever location is off.';
      });
      SemanticsService.sendAnnouncement(View.of(context), 'Location saved', TextDirection.ltr);
    } on WeatherException {
      if (mounted) setState(() => _cityError = "Couldn't find weather for “$value”. Check the spelling.");
    } catch (e) {
      if (mounted) setState(() => _cityError = _saveFailure(e));
    } finally {
      if (mounted) setState(() => _checkingCity = false);
    }
  }

  Future<void> _detectLocation() async {
    setState(() {
      _locating = true;
      _cityError = null;
      _cityStatus = null;
    });
    try {
      final here = await LocationService.locate();
      final city = (await WeatherService().placeAt(here.lat, here.lon)).city;
      if (!mounted) return;
      await _saveCity(city: city);
    } on WeatherException catch (e) {
      if (mounted) setState(() => _cityError = e.message);
    } catch (_) {
      if (mounted) setState(() => _cityError = "Couldn't find your location. Type your city instead.");
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _editStyle() async {
    final saved = await Navigator.of(context)
        .push<bool>(CupertinoPageRoute(builder: (_) => StyleSetupScreen(initial: _style)));
    if (saved == true) _loadProfile();
  }

  Future<void> _forgetStyle() async {
    final sure = await showAppAlert<bool>(
      context,
      title: 'Forget your style?',
      message: 'Your face shape, skin tone and body shape are deleted from your account.',
      actions: const [GlassAction('Forget my style', true, destructive: true)],
    );
    if (sure != true) return;
    try {
      await _db.saveStyle(null);
      if (mounted) setState(() => _style = null);
    } catch (e) {
      if (mounted) setState(() => _prefsError = _saveFailure(e));
    }
  }

  Future<void> _signOut() async {
    final confirmed = await showAppAlert<bool>(
      context,
      message: 'You can sign back in at any time.',
      actions: const [GlassAction('Sign out', true, destructive: true)],
    );
    if (confirmed != true || !mounted) return;
    try {
      await AuthService().signOut();
      _leave();
    } catch (_) {
      if (mounted) setState(() => _prefsError = "Couldn't sign out. Check your connection and try again.");
    }
  }

  /// Back to sign in, with nothing of the account left behind it.
  void _leave() {
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const SignInScreen()),
      (route) => false,
    );
  }

  Future<void> _deleteAccount() async {
    if (_deleting) return;
    final sure = await showAppAlert<bool>(
      context,
      title: 'Delete your account?',
      message: 'Your wardrobe, its photos, your style and your settings are deleted for good. This can’t be undone.',
      actions: const [GlassAction('Delete my account', true, destructive: true)],
    );
    if (sure != true || !mounted) return;
    setState(() {
      _deleting = true;
      _accountError = null;
    });
    try {
      await AuthService().deleteAccount();
      _leave();
    } catch (_) {
      if (mounted) setState(() => _accountError = "Couldn't delete your account. Check your connection and try again.");
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  void _openSignIn() => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const SignInScreen()));

  @override
  void dispose() {
    _locationCtrl.dispose();
    _cityFocus.dispose();
    super.dispose();
  }

  String get _modeText {
    if (_tempSensitivity < 0.4) return 'You run cold: expect an extra layer even on mild days.';
    if (_tempSensitivity > 0.6) return 'You run warm: lighter fabrics show up sooner.';
    return 'Balanced: suggestions follow the forecast as-is.';
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService().currentUser;
    final signedIn = user != null;
    final name = (user?.userMetadata?['full_name'] as String?)?.trim();
    final displayName = !signedIn ? 'Guest' : ((name == null || name.isEmpty) ? 'Clothesly member' : name);

    return LargeTitlePage(
      title: 'Profile',
      onRefresh: _loadProfile,
      slivers: [
        // Account
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, 0),
            child: SurfaceCard(
              child: Column(
                children: [
                  Row(
                    children: [
                      InitialsAvatar(name: displayName),
                      const SizedBox(width: Space.lg),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(displayName, style: AppText.title3(), maxLines: 1, overflow: TextOverflow.ellipsis),
                            const SizedBox(height: Space.xxs),
                            Text(user?.email ?? 'Not signed in: changes last until you close the app',
                                style: AppText.subhead(), maxLines: 2, overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (!signedIn) ...[
                    const SizedBox(height: Space.lg),
                    AppButton(label: 'Sign in or create account', onPressed: _openSignIn),
                  ],
                ],
              ),
            ),
          ),
        ),

        if (_prefsError != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 0),
              child: FormMessage(_prefsError!),
            ),
          ),

        // Colours and fits
        if (_loaded)
          SliverToBoxAdapter(
            child: InsetSection(
              header: 'Your style',
              child: _style == null
                  ? SurfaceCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Find the colors and fits that suit your face and body.', style: AppText.body()),
                          const SizedBox(height: Space.lg),
                          AppButton(label: 'Set up my style', variant: ButtonVariant.tinted, onPressed: _editStyle),
                        ],
                      ),
                    )
                  : Column(
                      children: [
                        if (_style!.knowsColour || _style!.body != null || _style!.face != null) ...[
                          SizedBox(width: double.infinity, child: StyleCard(_style!)),
                          const SizedBox(height: Space.md),
                        ],
                        InsetGroup(
                          gutter: false,
                          topGap: false,
                          children: [
                            ListRow(title: 'Change my style', onTap: _editStyle),
                            ListRow(title: 'Forget my style', titleColor: AppColors.danger, onTap: _forgetStyle),
                          ],
                        ),
                      ],
                    ),
            ),
          ),

        // Thermal comfort + units
        SliverToBoxAdapter(
          child: InsetSection(
            header: 'How you feel temperature',
            child: SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const ExcludeSemantics(child: Icon(CupertinoIcons.snow, color: AppColors.cold, size: 20)),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.md),
                          child: AppSlider(
                            semanticLabel: 'Temperature sensitivity, from runs cold to runs warm',
                            value: _tempSensitivity,
                            onChanged: (v) {
                              final crossed = (v < 0.4) != (_tempSensitivity < 0.4) ||
                                  (v > 0.6) != (_tempSensitivity > 0.6);
                              if (crossed) HapticFeedback.selectionClick();
                              setState(() => _tempSensitivity = v);
                            },
                            onChangeEnd: (v) => _savePrefs(sensitivity: v),
                          ),
                        ),
                      ),
                      const ExcludeSemantics(
                        child: Icon(CupertinoIcons.sun_max_fill, color: AppColors.warm, size: 20),
                      ),
                    ],
                  ),
                  ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Space.xxs),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('I run cold', style: AppText.caption()),
                          Text('I run warm', style: AppText.caption()),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.md),
                  Semantics(
                    liveRegion: true,
                    child: AnimatedSwitcher(
                      duration: Motion.of(context, Motion.quick),
                      child: Text(_modeText, key: ValueKey(_modeText), style: AppText.subhead(color: AppColors.ink)),
                    ),
                  ),
                  const SizedBox(height: Space.lg),
                  const Divider(),
                  const SizedBox(height: Space.md),
                  Row(
                    children: [
                      Expanded(child: Text('Units', style: AppText.body())),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 132, maxWidth: 180),
                        child: Semantics(
                          label: 'Temperature units',
                          child: AppSegmented<bool>(
                            segments: const {true: '°C', false: '°F'},
                            value: _celsius,
                            onChanged: (v) => _savePrefs(celsius: v),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),

        // Location
        SliverToBoxAdapter(
          child: InsetSection(
            header: 'Location',
            footer: 'Weather follows your phone’s location. This city is used when location is off. '
                'Your location is only used for local weather and air quality.',
            child: SurfaceCard(
              child: Column(
                children: [
                  AppTextField(
                    label: 'City',
                    controller: _locationCtrl,
                    focusNode: _cityFocus,
                    hint: 'e.g. London',
                    capitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    error: _cityError,
                    helper: _checkingCity ? 'Checking…' : _cityStatus,
                    onChanged: (_) {
                      if (_cityError != null || _cityStatus != null) {
                        setState(() {
                          _cityError = null;
                          _cityStatus = null;
                        });
                      }
                    },
                    onSubmitted: (_) => _saveCity(),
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
          ),
        ),

        // Account actions
        SliverToBoxAdapter(
          child: InsetGroup(
            footer: 'Your data is used to suggest outfits and is never sold.',
            children: [
              ListRow(
                title: 'Privacy policy',
                onTap: () => launchUrl(Uri.parse(privacyPolicyUrl), mode: LaunchMode.externalApplication),
              ),
              if (signedIn) ...[
                ListRow(title: 'Sign out', titleColor: AppColors.danger, onTap: _signOut),
                ListRow(
                  title: _deleting ? 'Deleting your account…' : 'Delete account',
                  titleColor: AppColors.danger,
                  onTap: _deleting ? null : _deleteAccount,
                ),
              ] else
                ListRow(title: 'Sign in or create account', titleColor: AppColors.accent, onTap: _openSignIn),
            ],
          ),
        ),
        if (_accountError != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 0),
              child: FormMessage(_accountError!),
            ),
          ),
      ],
    );
  }
}
