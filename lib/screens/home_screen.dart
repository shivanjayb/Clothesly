import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../theme/app_theme.dart';
import '../widgets/app_bar.dart';
import '../widgets/bottom_nav.dart';
import '../services/database_service.dart';
import '../services/weather_service.dart';
import '../services/ai_service.dart';

class HomeScreen extends StatefulWidget {
  final ValueChanged<NavTab> onNavTap;

  const HomeScreen({super.key, required this.onNavTap});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _db = DatabaseService();
  final _weatherService = WeatherService();
  final _aiService = AIService();

  Map<String, dynamic>? _profile;
  WeatherData? _weather;
  RecommendationResult? _recommendation;
  bool _loadingRecommend = true;
  int _styleIndex = 0;
  final List<String> _styles = ['Casual', 'Formal', 'Sporty', 'Minimalist'];

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    final profile = await _db.getProfile();
    if (mounted) setState(() => _profile = profile);

    if (profile != null) {
      final weather = await _weatherService.getWeather(profile['location'] ?? 'Seattle');
      if (mounted) setState(() => _weather = weather);

      final wardrobe = await _db.getClothes();
      final recommend = await _aiService.predictClothes(
        weather: weather,
        wardrobe: wardrobe,
        sensitivity: profile['temp_sensitivity'] ?? 0.5,
      );
      if (mounted) {
        setState(() {
          _recommendation = recommend;
          _loadingRecommend = false;
        });
      }
    }
  }

  void _showReasoning() {
    if (_recommendation == null) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('AI Reasoning', style: headlineMd()),
        content: Text(_recommendation!.reasoning, style: bodyMd()),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Got it')),
        ],
      ),
    );
  }

  Future<void> _changeStyle() async {
    setState(() {
      _loadingRecommend = true;
      _styleIndex = (_styleIndex + 1) % _styles.length;
    });
    final wardrobe = await _db.getClothes();
    if (_weather != null) {
      final recommend = await _aiService.predictClothes(
        weather: _weather!,
        wardrobe: wardrobe,
        style: _styles[_styleIndex],
        sensitivity: _profile?['temp_sensitivity'] ?? 0.5,
      );
      if (mounted) {
        setState(() {
          _recommendation = recommend;
          _loadingRecommend = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFEAEDED),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(56),
        child: ClotheslyAppBar(
          showProfile: true, 
          showSearch: true,
          locationLabel: _weather?.cityName ?? _profile?['location'] ?? 'Current Location',
          sublabel: 'Deliver to ${_profile?['full_name'] ?? 'User'}',
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        child: Column(
          children: [
            // Alert Banner
            _AlertBanner(),
            const SizedBox(height: 10),

            // Weather Summary Card
            _WeatherCard(
              location: _weather?.cityName ?? _profile?['location'] ?? 'Current Location',
              temp: _weather?.temp.toStringAsFixed(0) ?? '...',
              condition: _weather?.condition ?? '...',
              description: _weather?.description ?? 'Loading weather...',
              onViewForecast: () => widget.onNavTap(NavTab.forecast),
            ),
            const SizedBox(height: 10),

            // Quick Actions
            _QuickActions(onAction: (a) {
              if (a == 'add') widget.onNavTap(NavTab.wardrobe);
              if (a == 'location_on') widget.onNavTap(NavTab.profile);
              if (a == 'styler') _changeStyle();
              if (a == 'refresh') _loadAll();
            }),
            const SizedBox(height: 10),

            // Recommended Outfit Card
            _RecommendedCard(
              items: _recommendation?.items ?? [],
              loading: _loadingRecommend,
              onWhy: _showReasoning,
              onChangeStyle: _changeStyle,
              isRainy: _weather != null && (_weather!.condition.toLowerCase().contains('rain') || _weather!.rainChance > 40),
            ),
            const SizedBox(height: 10),

            // Weekly Preview
            _WeeklyPreview(daily: _weather?.daily ?? []),
          ],
        ),
      ),
      bottomNavigationBar: ClotheslyBottomNav(
        activeTab: NavTab.home,
        onTap: widget.onNavTap,
      ),
    );
  }
}

class _AlertBanner extends StatefulWidget {
  @override
  State<_AlertBanner> createState() => _AlertBannerState();
}

class _AlertBannerState extends State<_AlertBanner> {
  bool _visible = true;

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        border: Border.all(color: const Color(0xFFFECACA)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Colors.red.shade100,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.warning_amber_rounded,
                color: Colors.red.shade600, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Rain expected soon',
                    style: bodyMd(
                        color: const Color(0xFF111827),
                        weight: FontWeight.w700)),
                Text("Don't forget to grab your umbrella.",
                    style: bodySm(color: const Color(0xFF4B5563))),
              ],
            ),
          ),
          GestureDetector(
            onTap: () => setState(() => _visible = false),
            child: const Icon(Icons.close, color: Color(0xFF9CA3AF), size: 16),
          ),
        ],
      ),
    );
  }
}

class _WeatherCard extends StatelessWidget {
  final String location;
  final String temp;
  final String condition;
  final String description;
  final VoidCallback onViewForecast;

  const _WeatherCard({
    required this.location,
    required this.temp,
    required this.condition,
    required this.description,
    required this.onViewForecast,
  });

  @override
  Widget build(BuildContext context) {
    return _AmazonCard(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(location,
                          style: labelBold(color: AppColors.secondary)),
                      const SizedBox(height: 4),
                      Text('$temp°C',
                          style: headlineLg(color: const Color(0xFF111827))),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Text(condition,
                              style: bodyMd(color: const Color(0xFF4B5563))),
                          const SizedBox(width: 6),
                          Text('•',
                              style: bodyMd(color: const Color(0xFF9CA3AF))),
                          const SizedBox(width: 6),
                          Text(description,
                              style: bodyMd(color: const Color(0xFF4B5563))),
                        ],
                      ),
                    ],
                  ),
                ),
                Icon(
                  condition.toLowerCase().contains('cloud')
                      ? Icons.cloud_outlined
                      : condition.toLowerCase().contains('rain')
                          ? Icons.grain
                          : Icons.wb_sunny,
                  color: AppColors.orange,
                  size: 52,
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFEAEDED)),
          InkWell(
            onTap: onViewForecast,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('View full forecast',
                      style: labelBold(color: AppColors.primary)),
                  const Icon(Icons.chevron_right,
                      color: AppColors.primary, size: 16),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  final Function(String) onAction;
  const _QuickActions({required this.onAction});

  final _actions = const [
    ('location_on', Icons.location_on_outlined, 'Change location'),
    ('styler', Icons.style_outlined, 'Switch style'),
    ('add', Icons.add, 'Add clothing'),
    ('refresh', Icons.refresh, 'Refresh'),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: _actions
            .map((a) => Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _QuickChip(
                    icon: a.$2,
                    label: a.$3,
                    onTap: () => onAction(a.$1),
                  ),
                ))
            .toList(),
      ),
    );
  }
}

class _QuickChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _QuickChip({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppColors.cardBorder),
          borderRadius: BorderRadius.circular(8),
          boxShadow: const [
            BoxShadow(
                color: Color(0x0D000000), blurRadius: 2, offset: Offset(0, 1)),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: const Color(0xFF374151)),
            const SizedBox(width: 6),
            Text(label, style: labelBold(color: const Color(0xFF374151))),
          ],
        ),
      ),
    );
  }
}

class _RecommendedCard extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  final bool loading;
  final VoidCallback onWhy;
  final VoidCallback onChangeStyle;
  final bool isRainy;

  const _RecommendedCard({
    required this.items,
    required this.loading,
    required this.onWhy,
    required this.onChangeStyle,
    this.isRainy = false,
  });

  @override
  Widget build(BuildContext context) {
    return _AmazonCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isRainy)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
              decoration: const BoxDecoration(
                color: Color(0xFFFFF7ED),
                border: Border(bottom: BorderSide(color: Color(0xFFFFEDD5))),
              ),
              child: Row(
                children: [
                  const Icon(Icons.umbrella_outlined, color: AppColors.orange, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('Rain expected today. Stay dry!', 
                        style: labelBold(color: AppColors.orange).copyWith(fontSize: 12)),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Recommended for Today',
                    style: headlineMd(color: const Color(0xFF111827))),
                const SizedBox(height: 2),
                Text('Based on current weather in your area',
                    style: bodySm(color: const Color(0xFF6B7280))),
                const SizedBox(height: 16),
                if (loading)
                  const SizedBox(
                    height: 120,
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (items.isEmpty)
                  Container(
                    height: 120,
                    alignment: Alignment.center,
                    child: Text('Add more items to your wardrobe for better AI picks!',
                        textAlign: TextAlign.center,
                        style: bodyMd(color: AppColors.secondary)),
                  )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 1.0,
                    ),
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final item = items[i];
                      return _OutfitTile(
                        imageUrl: item['image_url'] ??
                            'https://images.unsplash.com/photo-1521572163474-6864f9cf17ab?q=80&w=800',
                        name: item['name'],
                        sub: item['category'].toString().split('-').first.trim(),
                        isAddon: false,
                      );
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            color: const Color(0xFFF9FAFB),
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: loading ? null : onWhy,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF1F2937),
                      side: const BorderSide(color: AppColors.cardBorder),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4)),
                    ),
                    child: Text('Why this?', style: labelBold()),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton(
                    onPressed: loading ? null : onChangeStyle,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.orange,
                      foregroundColor: const Color(0xFF131921),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4)),
                    ),
                    child: Text('Change style', style: labelBold()),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OutfitTile extends StatelessWidget {
  final String imageUrl;
  final String name;
  final String sub;
  final bool isAddon;

  const _OutfitTile({
    required this.imageUrl,
    required this.name,
    required this.sub,
    required this.isAddon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: isAddon ? const Color(0xFFF0FDFA) : AppColors.surfaceContainer,
        border: isAddon
            ? Border.all(color: const Color(0xFFCCFBF1))
            : null,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        children: [
          Expanded(
            child: CachedNetworkImage(
              imageUrl: imageUrl,
              fit: BoxFit.contain,
              placeholder: (_, __) => const Center(
                  child: CircularProgressIndicator(strokeWidth: 2)),
              errorWidget: (_, __, ___) =>
                  const Icon(Icons.image_not_supported),
            ),
          ),
          const SizedBox(height: 6),
          Text(name,
              style: labelBold(color: const Color(0xFF1F2937)),
              textAlign: TextAlign.center),
          Text(sub,
              style: TextStyle(
                fontSize: 10,
                color: isAddon
                    ? const Color(0xFF0F766E)
                    : const Color(0xFF6B7280),
                fontWeight: isAddon ? FontWeight.w700 : FontWeight.w400,
              ),
              textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

class _WeeklyPreview extends StatelessWidget {
  final List<DailyForecast> daily;
  const _WeeklyPreview({required this.daily});

  @override
  Widget build(BuildContext context) {
    if (daily.isEmpty) return const SizedBox.shrink();

    return _AmazonCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text('Next Few Days',
                style: headlineMd(color: const Color(0xFF111827))),
          ),
          const Divider(height: 1, color: Color(0xFFEAEDED)),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: daily
                  .map((d) => Padding(
                        padding: const EdgeInsets.only(right: 24),
                        child: _DayPreview(
                          day: d.day.toUpperCase(),
                          icon: d.condition.toLowerCase().contains('rain') ? Icons.grain : Icons.wb_sunny,
                          iconColor: d.condition.toLowerCase().contains('rain') ? AppColors.secondary : AppColors.orange,
                          temp: '${d.maxTemp.toInt()}°C',
                          cond: d.condition,
                        ),
                      ))
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayPreview extends StatelessWidget {
  final String day;
  final IconData icon;
  final Color iconColor;
  final String temp;
  final String cond;

  const _DayPreview({
    required this.day,
    required this.icon,
    required this.iconColor,
    required this.temp,
    required this.cond,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 60,
      child: Column(
        children: [
          Text(day,
              style: labelCaps(color: const Color(0xFF6B7280))),
          const SizedBox(height: 6),
          Icon(icon, color: iconColor, size: 28),
          const SizedBox(height: 6),
          Text(temp,
              style: labelBold(color: const Color(0xFF111827))),
          const SizedBox(height: 2),
          Text(cond,
              style: TextStyle(
                  fontSize: 10, color: const Color(0xFF6B7280))),
        ],
      ),
    );
  }
}

class _AmazonCard extends StatelessWidget {
  final Widget child;
  const _AmazonCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.cardBorder),
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(
              color: Color(0x0D000000), blurRadius: 2, offset: Offset(0, 1)),
        ],
      ),
      child: child,
    );
  }
}
