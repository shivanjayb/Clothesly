import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/app_bar.dart';
import '../widgets/bottom_nav.dart';
import '../services/database_service.dart';
import '../services/weather_service.dart';

class ForecastScreen extends StatefulWidget {
  final ValueChanged<NavTab> onNavTap;

  const ForecastScreen({super.key, required this.onNavTap});

  @override
  State<ForecastScreen> createState() => _ForecastScreenState();
}

class _ForecastScreenState extends State<ForecastScreen> {
  final _db = DatabaseService();
  final _weatherService = WeatherService();

  Map<String, dynamic>? _profile;
  WeatherData? _weather;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    final profile = await _db.getProfile();
    if (mounted) setState(() => _profile = profile);

    if (profile != null) {
      final weather = await _weatherService.getWeather(profile['location'] ?? 'Seattle');
      if (mounted) setState(() => _weather = weather);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F4F6),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(56),
        child: ClotheslyAppBar(
          showProfile: true,
          showSearch: true,
          locationLabel: _weather?.cityName ?? _profile?['location'] ?? 'Current Location',
          sublabel: 'Deliver to ${_profile?['full_name'] ?? 'User'}',
        ),
      ),
      body: _loading 
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
            onRefresh: _loadAll,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Hourly Forecast', style: headlineMd()),
                  const SizedBox(height: 12),
                  _HourlyGrid(hourly: _weather?.hourly ?? []),
                  const SizedBox(height: 24),
                  Text('Wardrobe Outlook', style: headlineMd()),
                  const SizedBox(height: 12),
                  _DailyForecast(daily: _weather?.daily ?? []),
                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
      bottomNavigationBar: ClotheslyBottomNav(
        activeTab: NavTab.forecast,
        onTap: widget.onNavTap,
      ),
    );
  }
}

class _HourlyGrid extends StatelessWidget {
  final List<HourlyForecast> hourly;
  const _HourlyGrid({required this.hourly});

  @override
  Widget build(BuildContext context) {
    if (hourly.isEmpty) return const SizedBox.shrink();
    
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: hourly.map((h) {
          return Container(
            width: 85,
            margin: const EdgeInsets.only(right: 12),
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              children: [
                Text(h.time, style: bodySm(color: const Color(0xFF6B7280))),
                const SizedBox(height: 8),
                Icon(
                  h.condition.toLowerCase().contains('rain') ? Icons.umbrella : Icons.wb_sunny,
                  color: h.condition.toLowerCase().contains('rain') ? Colors.blue : AppColors.orange,
                  size: 24,
                ),
                const SizedBox(height: 8),
                Text('${h.temp.toInt()}°', style: labelBold(color: const Color(0xFF111827))),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _DailyForecast extends StatelessWidget {
  final List<DailyForecast> daily;
  const _DailyForecast({required this.daily});

  @override
  Widget build(BuildContext context) {
    if (daily.isEmpty) return const SizedBox.shrink();

    return Column(
      children: daily.map((d) {
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE5E7EB)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 80,
                child: Text(d.day,
                    style: labelBold(color: const Color(0xFF374151))),
              ),
              Icon(
                d.condition.toLowerCase().contains('rain') ? Icons.umbrella : Icons.wb_sunny,
                color: d.condition.toLowerCase().contains('rain') ? Colors.blue : AppColors.orange,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(d.condition, style: bodyMd(color: const Color(0xFF4B5563))),
              ),
              Text('${d.maxTemp.toInt()}° / ${d.minTemp.toInt()}°',
                  style: bodyMd(color: const Color(0xFF111827), weight: FontWeight.w600)),
            ],
          ),
        );
      }).toList(),
    );
  }
}
