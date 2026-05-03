import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import 'signin_screen.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:geolocator/geolocator.dart';
import '../services/weather_service.dart';
import 'package:permission_handler/permission_handler.dart';

class ProfileScreen extends StatefulWidget {
  final ValueChanged<NavTab> onNavTap;

  const ProfileScreen({super.key, required this.onNavTap});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _db = DatabaseService();
  Map<String, dynamic>? _profile;
  bool _loadingProfile = true;

  bool _morningNotif = true;
  bool _rainAlerts = true;
  bool _autoLocation = false;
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
    if (data != null) {
      setState(() {
        _profile = data;
        _tempSensitivity = data['temp_sensitivity'] ?? 0.5;
        _celsius = data['temp_unit'] == 'Celsius';
        _locationCtrl.text = data['location'] ?? 'Seattle, WA';
        _loadingProfile = false;
      });
    }
  }

  Future<void> _saveSettings() async {
    await _db.updateProfile(
      tempSensitivity: _tempSensitivity,
      tempUnit: _celsius ? 'Celsius' : 'Fahrenheit',
      location: _locationCtrl.text.trim(),
    );
    _loadProfile();
  }

  Future<void> _detectLocation() async {
    setState(() => _loadingProfile = true);
    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      
      if (permission == LocationPermission.whileInUse || permission == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 10),
        );
        // Fetch precise city name using Nominatim
        final city = await WeatherService().getPreciseCityName(pos.latitude, pos.longitude);
        
        setState(() {
          _locationCtrl.text = city;
          _autoLocation = true;
        });
        await _saveSettings();
        
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Located: $city')),
          );
        }
      } else {
        throw 'Permission denied';
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Location error: $e. Using manual entry.')),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingProfile = false);
    }
  }

  @override
  void dispose() {
    _locationCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFEAEDED),
      body: Column(
        children: [
          _ProfileAppBar(),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Column(
                children: [
                  // Account
                  _SectionLabel('ACCOUNT'),
                  const SizedBox(height: 6),
                  _AmazonCard(
                    child: Row(
                      children: [
                        ClipOval(
                          child: CachedNetworkImage(
                            imageUrl:
                                'https://lh3.googleusercontent.com/aida-public/AB6AXuAiP9T9y33oP2HFyyKSQfGqM0r0fFi6t0Aa-obd6triEmtj2y-EF8eB-qJ7zmM1gU8TTOCggX-IQwaLtGdkUG11B9l86ADXqk_FqlxlzTL1goGD8esDPrhLiNWKr62Vc7KXZ-rkQrBQGl6OZV4ZXkE-bthIoMJw1S5bOqAhwpN-9nMqN6v2PU_nnisBU6HyBhKZ2AXvi6ex0EAiK5EQr9zWoyvezQlfHmYrQM4QOaI7ROUQgVKr4HVJa1-J1f4CcHgLzZ_WsXDEBVY',
                            width: 64,
                            height: 64,
                            fit: BoxFit.cover,
                            placeholder: (_, __) => Container(
                              width: 64,
                              height: 64,
                              color: AppColors.surfaceContainerHigh,
                            ),
                            errorWidget: (_, __, ___) => const CircleAvatar(
                                radius: 32, child: Icon(Icons.person)),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  AuthService().currentUser?.userMetadata?['full_name'] ??
                                      'Clothesly User',
                                  style: headlineMd()),
                              Text(
                                  AuthService().currentUser?.email ??
                                      'user@email.com',
                                  style: bodySm(color: AppColors.tertiary)),
                            ],
                          ),
                        ),
                        OutlinedButton(
                          onPressed: () async {
                            await AuthService().signOut();
                            if (mounted) {
                              Navigator.of(context).pushAndRemoveUntil(
                                MaterialPageRoute(
                                    builder: (_) => const SignInScreen()),
                                (route) => false,
                              );
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF131921),
                            side: const BorderSide(color: AppColors.cardBorder),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4)),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                          ),
                          child: Text('Sign Out', style: labelBold()),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Preferences
                  _SectionLabel('PREFERENCES'),
                  const SizedBox(height: 6),
                  _AmazonCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Body Thermal Preference',
                            style: labelBold()),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            const Icon(Icons.ac_unit, color: Colors.blue, size: 22),
                            Expanded(
                              child: SliderTheme(
                                data: SliderThemeData(
                                  activeTrackColor: AppColors.orange,
                                  thumbColor: AppColors.orange,
                                  overlayColor:
                                      AppColors.orange.withValues(alpha: 0.2),
                                  inactiveTrackColor:
                                      const Color(0xFFD1D5DB),
                                  trackHeight: 8,
                                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 12),
                                ),
                                child: Slider(
                                  value: _tempSensitivity,
                                  onChanged: (v) =>
                                      setState(() => _tempSensitivity = v),
                                  onChangeEnd: (_) => _saveSettings(),
                                ),
                              ),
                            ),
                            const Icon(Icons.wb_sunny, color: Colors.orange, size: 22),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('I feel cold easily', style: labelBold(color: Colors.blue.shade700, weight: FontWeight.w800).copyWith(fontSize: 11)),
                                  Text('Suggest warmer clothes', style: bodySm(color: AppColors.tertiary).copyWith(fontSize: 9)),
                                ],
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text('I feel hot easily', style: labelBold(color: Colors.orange.shade700, weight: FontWeight.w800).copyWith(fontSize: 11)),
                                  Text('Suggest lighter clothes', style: bodySm(color: AppColors.tertiary).copyWith(fontSize: 9)),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0F9FF),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFBAE6FD)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.info_outline, size: 16, color: Color(0xFF0369A1)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _tempSensitivity < 0.4 
                                    ? 'Stylist Mode: Prioritizing warmth. You\'ll see layers even in mild weather.'
                                    : _tempSensitivity > 0.6 
                                      ? 'Stylist Mode: Prioritizing breathability. You\'ll see lighter fabrics sooner.'
                                      : 'Stylist Mode: Balanced recommendations for standard conditions.',
                                  style: bodySm(color: const Color(0xFF0C4A6E)),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Divider(color: AppColors.surfaceVariant),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Temperature Units', style: labelBold()),
                            Container(
                              decoration: BoxDecoration(
                                color: AppColors.surfaceContainer,
                                border:
                                    Border.all(color: AppColors.cardBorder),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _TempUnit(
                                      label: '°C',
                                      active: _celsius,
                                      onTap: () {
                                        setState(() => _celsius = true);
                                        _saveSettings();
                                      }),
                                  _TempUnit(
                                      label: '°F',
                                      active: !_celsius,
                                      onTap: () {
                                        setState(() => _celsius = false);
                                        _saveSettings();
                                      }),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Notifications
                  _SectionLabel('NOTIFICATIONS'),
                  const SizedBox(height: 6),
                  _AmazonCard(
                    child: Column(
                      children: [
                        _NotifRow(
                          title: 'Morning Suggestion',
                          subtitle: 'Daily 7:00 AM outfit recommendation',
                          value: _morningNotif,
                          onChanged: (v) =>
                              setState(() => _morningNotif = v),
                        ),
                        const Divider(
                            color: AppColors.surfaceVariant, height: 1),
                        _NotifRow(
                          title: 'Rain Alerts',
                          subtitle: 'Instant updates for sudden precipitation',
                          value: _rainAlerts,
                          onChanged: (v) =>
                              setState(() => _rainAlerts = v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Location
                  _SectionLabel('LOCATION & FORECAST ACCURACY'),
                  const SizedBox(height: 6),
                  _AmazonCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Current Region', style: labelBold()),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _locationCtrl,
                          style: bodyMd(),
                          onSubmitted: (v) => _saveSettings(),
                          decoration: InputDecoration(
                            hintText: 'e.g. London, UK',
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 12),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(6),
                              borderSide: const BorderSide(color: AppColors.cardBorder),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(6),
                              borderSide: const BorderSide(color: AppColors.cardBorder),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(6),
                              borderSide: const BorderSide(color: AppColors.orange, width: 1.5),
                            ),
                            suffixIcon: IconButton(
                              icon: const Icon(Icons.search, color: AppColors.orange),
                              onPressed: () {
                                _saveSettings();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Region updated! Checking weather...'), duration: Duration(seconds: 1)),
                                );
                              },
                            ),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: _loadingProfile ? null : _detectLocation,
                            icon: _loadingProfile 
                                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                : const Icon(Icons.my_location, size: 18),
                            label: Text(_loadingProfile ? 'Detecting...' : 'Use My Current Location'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF131921),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Icon(Icons.check_circle, color: Colors.green, size: 16),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Precision GPS detection enabled. We use your coordinates to fetch hyper-local weather data.',
                                style: bodySm(color: AppColors.tertiary),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Privacy guarantee
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        vertical: 28, horizontal: 20),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceContainerLow,
                      border: Border.all(
                          color: AppColors.tertiary.withValues(alpha: 0.2),
                          style: BorderStyle.solid),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.verified_user_outlined,
                            color: AppColors.tertiary, size: 40),
                        const SizedBox(height: 8),
                        Text('Data Privacy Guaranteed',
                            style: labelBold()),
                        const SizedBox(height: 6),
                        Text(
                          'Your data is only used to personalize clothing recommendations and never shared with third parties.',
                          style: bodySm(color: AppColors.tertiary),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 80),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: ClotheslyBottomNav(
        activeTab: NavTab.profile,
        onTap: widget.onNavTap,
      ),
    );
  }
}

// ─── Sub-widgets ──────────────────────────────────────────────────────────────
class _ProfileAppBar extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 56 + MediaQuery.of(context).padding.top,
      color: AppColors.appBarBg,
      padding: EdgeInsets.only(
          top: MediaQuery.of(context).padding.top, left: 16, right: 16),
      child: Row(
        children: [
          const Icon(Icons.location_on_outlined, color: Colors.white, size: 20),
          const SizedBox(width: 6),
          Text(
            'Clothesly',
            style: GoogleFonts.inter(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.5,
            ),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.search, color: Colors.white),
            onPressed: () {},
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Text(text,
            style: labelCaps().copyWith(
                color: AppColors.tertiary,
                letterSpacing: 1,
                fontWeight: FontWeight.w600)),
      );
}

class _AmazonCard extends StatelessWidget {
  final Widget child;
  const _AmazonCard({required this.child});
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.cardBorder),
        borderRadius: BorderRadius.circular(4),
        boxShadow: const [
          BoxShadow(
              color: Color(0x0D000000), blurRadius: 2, offset: Offset(0, 1)),
        ],
      ),
      child: child,
    );
  }
}

class _NotifRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _NotifRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: labelBold()),
                Text(subtitle,
                    style: bodySm(color: AppColors.tertiary)),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: AppColors.orange,
            activeTrackColor: AppColors.orange.withValues(alpha: 0.5),
          ),
        ],
      ),
    );
  }
}

class _TempUnit extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _TempUnit({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: const EdgeInsets.all(2),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(3),
          boxShadow: active
              ? const [
                  BoxShadow(
                      color: Color(0x22000000),
                      blurRadius: 2,
                      offset: Offset(0, 1))
                ]
              : null,
        ),
        child: Text(
          label,
          style: labelBold(
              color: active ? const Color(0xFF131921) : AppColors.tertiary),
        ),
      ),
    );
  }
}
