import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/location_service.dart';
import '../services/reminder.dart';
import '../services/style_profile.dart';
import '../services/sync.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/controls.dart';
import '../widgets/links.dart';
import '../widgets/reminder_card.dart';
import '../widgets/style_card.dart';
import '../widgets/sync_line.dart';
import '../widgets/ui.dart';
import 'about_you_screen.dart';
import 'scan_screen.dart' show scansWaiting;
import 'signin_screen.dart';
import 'style_setup_screen.dart';
import 'your_model_screen.dart';

class ProfileScreen extends StatefulWidget {
  final ValueChanged<NavTab> onNavTap;

  /// Opens ready to type a city, for someone who was just asked for one.
  final bool toCity;

  const ProfileScreen({super.key, required this.onNavTap, this.toCity = false});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _db = DatabaseService();
  final _locationCtrl = TextEditingController();
  final _cityFocus = FocusNode();
  final _whose = AuthService().currentUser?.id;

  double _tempSensitivity = 0.5;
  bool _celsius = true;
  String _savedCity = '';
  Map<String, dynamic>? _row; // as the questions start from it
  AboutYou _about = const AboutYou();
  StyleProfile? _style;
  bool _loaded = false;
  bool _stale = false; // answers were saved since the last load

  bool _locating = false;
  bool _checkingCity = false;
  String? _cityError;
  String? _cityStatus;
  String? _prefsError;
  bool _deleting = false;
  int _cleared = 0; // times everything on the phone was deleted
  bool _signingOut = false;
  String? _accountError; // beside the button, which is far below _prefsError

  @override
  void initState() {
    super.initState();
    // Once the parts above it are there, or they would push it off the screen again.
    _loadProfile().whenComplete(() {
      if (!mounted || !widget.toCity) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => _cityFocus.requestFocus());
    });
    Sync.changes.addListener(_follow);
    // Save a typed city when the field loses focus, not only on "Done".
    _cityFocus.addListener(() {
      if (!_cityFocus.hasFocus) _saveCity();
    });
  }

  /// Shows what came from the account, or was refused by it.
  Future<void> _follow() async {
    if (!_loaded && _prefsError != null) return _loadProfile(); // it may be there now
    if (!_loaded || _checkingCity || _cityFocus.hasFocus) return;
    final now = await _db.profileOnPhone();
    if (mounted && !_checkingCity && !_cityFocus.hasFocus && !mapEquals({...?now}, {...?_row})) _showProfile(now);
  }

  Future<void> _loadProfile({bool fresh = false}) async {
    try {
      final data = await _db.getProfile(fresh: fresh);
      if (mounted) _showProfile(data);
    } catch (_) {
      if (mounted) setState(() => _prefsError = "Couldn't load your settings. Pull down to try again.");
    }
  }

  void _showProfile(Map<String, dynamic>? data) {
    if (data == null) {
      return setState(() {
        _loaded = true;
        _stale = false;
        _prefsError = null;
      });
    }
    setState(() {
      _loaded = true;
      _prefsError = null;
      _stale = false;
      _row = data;
      _about = AboutYou.fromRow(data);
      _style = StyleProfile.fromRow(data);
      _tempSensitivity = (data['temp_sensitivity'] as num?)?.toDouble() ?? 0.5;
      _celsius = data['temp_unit'] != 'Fahrenheit';
      final typed = _locationCtrl.text.trim() != _savedCity;
      _savedCity = (data['location'] as String?) ?? '';
      if (!typed) _locationCtrl.text = _savedCity;
    });
  }

  static const _saveFailure = "Couldn't save. Please try again.";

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
        _prefsError = _saveFailure;
      });
    }
  }

  /// Validates the city against the weather service, then saves it.
  Future<void> _keepCity(String city) async {
    await WeatherService().getWeather(city);
    if (AuthService().currentUser?.id == _whose) await _db.updateProfile(location: city);
  }

  Future<void> _saveCity({String? city}) async {
    final value = (city ?? _locationCtrl.text).trim();
    if (value.isEmpty || value == _savedCity || _checkingCity) return;
    setState(() {
      _checkingCity = true;
      _cityError = null;
      _cityStatus = null;
    });
    try {
      await _keepCity(value);
      if (!mounted) return;
      setState(() {
        _savedCity = value;
        _locationCtrl.text = value;
        _cityStatus = 'Saved. Used whenever location is off.';
      });
      SemanticsService.sendAnnouncement(View.of(context), 'Location saved', TextDirection.ltr);
    } on UnreachableException {
      if (mounted) setState(() => _cityError = "Couldn't check “$value”. Try again when you're online.");
    } on WeatherException {
      if (mounted) setState(() => _cityError = "Couldn't find weather for “$value”. Check the spelling.");
    } catch (e) {
      if (mounted) setState(() => _cityError = _saveFailure);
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

  /// All the questions, or just the page for [only].
  Future<void> _editAbout([AboutStep? only]) async {
    // Saving writes every answer, so never start from old ones.
    if (_stale) await _loadProfile();
    if (_stale || !mounted) return;
    final profile = {...?_row, 'temp_unit': _celsius ? 'Celsius' : 'Fahrenheit'};
    await Navigator.of(context)
        .push<bool>(CupertinoPageRoute(builder: (_) => AboutYouScreen(profile: profile, only: only)));
    // Also after Back: earlier pages may have been saved by then.
    _stale = true;
    if (mounted) _loadProfile();
  }

  Future<void> _editStyle() async {
    final saved = await Navigator.of(context)
        .push<bool>(CupertinoPageRoute(builder: (_) => StyleSetupScreen(initial: styleToStart(_row))));
    if (saved != true) return;
    _stale = true;
    if (mounted) _loadProfile();
  }

  Future<void> _editModel() async {
    final saved = await Navigator.of(context).push<bool>(CupertinoPageRoute(builder: (_) => const YourModelScreen()));
    if (saved == true) _loadProfile();
  }

  Future<void> _forgetStyle() async {
    final sure = await showAppAlert<bool>(
      context,
      title: 'Forget your style?',
      message: 'Your face shape, skin tone and body shape are deleted.',
      actions: const [AlertAction('Forget my style', true, destructive: true)],
    );
    if (sure != true) return;
    try {
      await _db.saveStyle(null);
      if (mounted) setState(() => _style = null);
    } catch (e) {
      if (mounted) setState(() => _prefsError = _saveFailure);
    }
  }

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    final left = await Sync.finish();
    final scan = await scansWaiting() > 0;
    if (!mounted) return;
    setState(() => _signingOut = false);
    final unsent = left.waiting + left.refused;
    final confirmed = await showAppAlert<bool>(
      context,
      title: unsent == 0 && !scan ? null : 'Not everything is in your account',
      message: unsent == 0 && !scan
          ? 'You can sign back in at any time.'
          : [
              if (unsent > 0)
                '${unsent == 1 ? '1 change is' : '$unsent changes are'} only on this phone. If you sign out now, ${unsent == 1 ? 'it is' : 'they are'} lost.',
              if (scan) 'Your scan isn’t finished. Add its pieces in Wardrobe first, or they are ${unsent > 0 ? 'lost too' : 'lost'}.',
            ].join(' '),
      actions: [AlertAction(unsent == 0 && !scan ? 'Sign out' : 'Sign out anyway', true, destructive: true)],
    );
    if (confirmed != true || !mounted) return;
    // More may have come while they were reading, such as what a guest left.
    final now = await Sync.finish();
    if (!mounted) return;
    if (now.waiting + now.refused > unsent) return _signOut();
    final navigator = Navigator.of(context);
    try {
      await AuthService().signOut();
      _leave(navigator);
    } catch (_) {
      if (mounted) setState(() => _prefsError = "Couldn't sign out. Check your connection and try again.");
    }
  }

  /// Back to sign in, with nothing of the account left behind it, also when they
  /// went to another tab meanwhile.
  void _leave(NavigatorState navigator) {
    if (navigator.mounted) replaceAll(navigator, const SignInScreen());
  }

  Future<void> _deleteAccount() async {
    if (_deleting) return;
    final sure = await showAppAlert<bool>(
      context,
      title: 'Delete your account?',
      message: 'Your wardrobe, its photos, your saved looks, your answers and your settings are deleted for good. This can’t be undone.',
      actions: const [AlertAction('Delete my account', true, destructive: true)],
    );
    if (sure != true || !mounted) return;
    final navigator = Navigator.of(context);
    setState(() {
      _deleting = true;
      _accountError = null;
    });
    try {
      await AuthService().deleteAccount();
      _leave(navigator);
    } catch (_) {
      if (mounted) setState(() => _accountError = "Couldn't delete your account. Check your connection and try again.");
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  /// A guest's way to delete everything; an account has its own.
  Future<void> _clearPhone() async {
    final sure = await showAppAlert<bool>(
      context,
      title: 'Delete everything on this phone?',
      message: 'Your wardrobe, its photos, your saved looks, your answers and your settings are deleted for good. This can’t be undone.',
      actions: const [AlertAction('Delete everything', true, destructive: true)],
    );
    if (sure != true) return;
    try {
      await AuthService.forgetPhone();
      _cleared++;
      _stale = true;
      if (mounted) await _loadProfile();
    } catch (_) {
      if (mounted) setState(() => _accountError = "Couldn't delete everything. Please try again.");
    }
  }

  void _openSignIn() => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const SignInScreen()));

  @override
  void dispose() {
    Sync.changes.removeListener(_follow);
    // Straight to another tab, without Done: the field never lost its focus.
    final typed = _locationCtrl.text.trim();
    if (_cityError == null && !_checkingCity && typed.isNotEmpty && typed != _savedCity) _keepCity(typed).ignore();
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
    final named = [_about.name, user?.userMetadata?['full_name'] as String?]
        .map((n) => n?.trim() ?? '')
        .firstWhere((n) => n.isNotEmpty, orElse: () => '');
    final displayName = named.isNotEmpty ? named : (signedIn ? 'Clothesly member' : 'Guest');

    // A button has room for two lines, so very large text gets shorter words.
    final large = MediaQuery.textScalerOf(context).scale(10) > 14;

    return LargeTitlePage(
      title: 'Profile',
      onRefresh: () => _loadProfile(fresh: true),
      slivers: [
        // Account
        _section(
          SurfaceCard(
            radius: Radii.xl,
            padding: const EdgeInsets.all(Space.xl),
            child: Column(
              children: [
                Row(
                  children: [
                    ExcludeSemantics(child: InitialsAvatar(name: displayName, size: 64)),
                    const SizedBox(width: Space.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(displayName, style: AppText.title2(), maxLines: 2, overflow: TextOverflow.ellipsis),
                          const SizedBox(height: Space.xxs),
                          Text(user?.email ?? 'Not signed in. Everything is kept on this phone.',
                              style: AppText.subhead()),
                        ],
                      ),
                    ),
                  ],
                ),
                if (!signedIn) ...[
                  const SizedBox(height: Space.xl),
                  AppButton(label: large ? 'Sign in' : 'Sign in or create account', onPressed: _openSignIn),
                ],
              ],
            ),
          ),
          top: Space.md,
        ),
        SliverToBoxAdapter(
          child: SyncLine(
            onSignIn: _openSignIn,
            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.lg, Space.gutter, 0),
          ),
        ),
        if (_prefsError != null) _section(FormMessage(_prefsError!), top: Space.md),

        if (_loaded) ...[
          SliverToBoxAdapter(
            child: SectionHeader('About you',
                action: _knowsMe ? 'Edit all' : null, onAction: _knowsMe ? () => _editAbout() : null),
          ),
          _section(_knowsMe ? _aboutRows() : _aboutInvite()),
          const SliverToBoxAdapter(child: SectionHeader('My colors and fits')),
          _section(_style == null ? _styleInvite() : _styleCard()),
          _section(
            InsetGroup(
              gutter: false,
              topGap: false,
              footer: 'The 3D model your outfits are shown on.',
              children: [ListRow(title: 'Your model', subtitle: 'Shape, skin and hair', trailing: _chevron, onTap: _editModel)],
            ),
            top: Space.md,
          ),
        ],

        // Thermal comfort + units
        const SliverToBoxAdapter(child: SectionHeader('How you feel temperature')),
        SliverToBoxAdapter(
          child: InsetSection(
            topGap: false,
            child: SurfaceCard(
              radius: Radii.xl,
              padding: const EdgeInsets.all(Space.xl),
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
                          Flexible(child: Text('I run cold', style: AppText.caption())),
                          Flexible(child: Text('I run warm', style: AppText.caption(), textAlign: TextAlign.end)),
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
                  // Large text puts the switch on its own line.
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: Space.md,
                      runSpacing: Space.sm,
                      children: [
                        Text('Units', style: AppText.body()),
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
                  ),
                ],
              ),
            ),
          ),
        ),

        // Location
        const SliverToBoxAdapter(child: SectionHeader('Location')),
        SliverToBoxAdapter(
          child: InsetSection(
            topGap: false,
            footer: 'Weather follows your phone’s location. This city is used when location is off. '
                'Your location is only used for local weather and air quality.',
            child: SurfaceCard(
              radius: Radii.xl,
              padding: const EdgeInsets.all(Space.xl),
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
                    label: large ? 'Use my location' : 'Use my current location',
                    icon: large ? null : CupertinoIcons.location_fill,
                    variant: ButtonVariant.tinted,
                    loading: _locating,
                    onPressed: _detectLocation,
                  ),
                ],
              ),
            ),
          ),
        ),

        if (Reminder.available) ...[
          const SliverToBoxAdapter(child: SectionHeader('Morning reminder')),
          _section(ReminderCard(key: ValueKey(_cleared))),
        ],

        // Account actions
        SliverToBoxAdapter(
          child: InsetGroup(
            footer: 'Your data is used to suggest outfits and is never sold.',
            children: [
              ListRow(
                title: 'Privacy policy',
                onTap: () => launchUrl(Uri.parse(privacyPolicyUrl), mode: LaunchMode.externalApplication),
              ),
              // The licenses of the font, the models and the code ask to be shown in the app.
              ListRow(title: 'Licenses', onTap: () => showLicensePage(context: context, applicationName: 'Clothesly')),
              if (signedIn) ...[
                ListRow(title: _signingOut ? 'Signing out…' : 'Sign out', titleColor: AppColors.danger, onTap: _signOut),
                ListRow(
                  title: _deleting ? 'Deleting your account…' : 'Delete account',
                  titleColor: AppColors.danger,
                  onTap: _deleting ? null : _deleteAccount,
                ),
              ] else ...[
                ListRow(title: 'Sign in or create account', titleColor: AppColors.accent, onTap: _openSignIn),
                ListRow(title: 'Delete everything on this phone', titleColor: AppColors.danger, onTap: _clearPhone),
              ],
            ],
          ),
        ),
        if (_accountError != null) _section(FormMessage(_accountError!), top: Space.md),
      ],
    );
  }

  Widget _section(Widget child, {double top = 0}) => SliverToBoxAdapter(
        child: Padding(padding: EdgeInsets.fromLTRB(Space.gutter, top, Space.gutter, 0), child: child),
      );

  // ─── About you ─────────────────────────────────────────────────────────────

  bool get _knowsMe => !nothingAbout(_about) || _style?.body != null;

  Widget _aboutInvite() => SurfaceCard(
        radius: Radii.xl,
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('A few quick questions make your outfits fit you, your work and your celebrations.', style: AppText.body()),
            const SizedBox(height: Space.xs),
            Text('Skip any you like, and change them here later.', style: AppText.subhead()),
            const SizedBox(height: Space.lg),
            AppButton(label: 'Answer a few questions', variant: ButtonVariant.tinted, onPressed: _editAbout),
          ],
        ),
      );

  Widget _aboutRows() {
    String? both(String? a, String? b) => a == null && b == null ? null : [?a, ?b].join(', ');
    final (cm, kg) = (_about.heightCm, _about.weightKg);
    final rows = [
      (AboutStep.name, 'Name and age', both(_about.name, _about.age?.toString())),
      (AboutStep.gender, 'Gender', _about.gender?.label),
      (AboutStep.background, 'Ethnicity', _about.ethnicity),
      (AboutStep.job, 'Job', _about.job),
      (
        AboutStep.size,
        'Height and weight',
        both(cm == null ? null : formatHeight(cm, metric: _celsius), kg == null ? null : formatWeight(kg, metric: _celsius)),
      ),
      (AboutStep.shape, 'Body shape', _style?.body?.label),
    ];
    return InsetGroup(
      gutter: false,
      topGap: false,
      footer: 'Only used to suggest clothes.',
      children: [
        for (final (step, title, value) in rows)
          ListRow(title: title, subtitle: value ?? 'Not set', trailing: _chevron, onTap: () => _editAbout(step)),
      ],
    );
  }

  static const _chevron = Icon(CupertinoIcons.chevron_forward, size: 16, color: AppColors.inkTertiary);

  Widget _styleInvite() => SurfaceCard(
        radius: Radii.xl,
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Find the colors and fits that suit your face and body.', style: AppText.body()),
            const SizedBox(height: Space.lg),
            AppButton(label: 'Set up my style', variant: ButtonVariant.tinted, onPressed: _editStyle),
          ],
        ),
      );

  Widget _styleCard() => Column(
        children: [
          if (_style!.knowsColour || _style!.body != null || _style!.face != null) ...[
            StyleCard(_style!),
            const SizedBox(height: Space.md),
          ],
          InsetGroup(
            gutter: false,
            topGap: false,
            children: [
              ListRow(title: 'Change my style', trailing: _chevron, onTap: _editStyle),
              ListRow(title: 'Forget my style', titleColor: AppColors.danger, onTap: _forgetStyle),
            ],
          ),
        ],
      );
}
