import 'package:flutter/cupertino.dart';

import '../theme/app_theme.dart';
import 'weather_service.dart';

/// One line of clothing advice for a day, with the icon that goes with it.
typedef WearTip = ({IconData icon, Color color, String text});

/// Above this chance of rain, advice assumes it will rain.
const double kLikelyRain = 40;

WearTip wearTip(DailyForecast day, {double rainChance = 0, double snowChance = 0}) {
  if (snowChance > kLikelyRain && snowChance > rainChance) {
    return (icon: CupertinoIcons.snow, color: AppColors.cold, text: 'Warm waterproof coat and shoes with grip');
  }
  if (isRainy(day.condition) || rainChance > kLikelyRain) {
    // Nobody wears a jacket for warm rain.
    if (day.maxTemp > 26) return (icon: CupertinoIcons.umbrella_fill, color: AppColors.cold, text: 'Light fabrics that dry fast, and closed shoes');
    return (icon: CupertinoIcons.umbrella_fill, color: AppColors.cold, text: 'Waterproof layer and closed shoes');
  }
  if (day.maxTemp < 10) {
    return (icon: CupertinoIcons.snow, color: AppColors.cold, text: 'Warm coat, knit and a scarf');
  }
  if (day.maxTemp < 17) {
    return (icon: CupertinoIcons.wind, color: AppColors.ink, text: 'Light jacket or a hoodie over a tee');
  }
  if (day.maxTemp > 26) {
    return (icon: CupertinoIcons.sun_max_fill, color: AppColors.warm, text: 'Breathable fabrics, keep it light');
  }
  return (
    icon: CupertinoIcons.checkmark_seal_fill,
    color: AppColors.success,
    text: 'A tee with an easy layer for the evening',
  );
}

/// Today's advice, for what is left of the day: once the rain and the warm hours
/// are over, they are no reason to dress for them. Half way between now and the
/// warmest hour to come, so a cold morning isn't dressed for its afternoon.
WearTip wearTipToday(WeatherData weather) {
  final now = weather.wearTemp, later = weather.laterToday?.warmest.temp ?? now, day = weather.daily.first;
  return wearTip(
    DailyForecast(day: day.day, maxTemp: later > now ? (now + later) / 2 : now, minTemp: day.minTemp, condition: weather.condition),
    rainChance: weather.rainChance,
    snowChance: weather.snowChance,
  );
}

/// Today's advice as the headline on the window. Mentions rain or snow when it's likely.
String todayHeadline(WeatherData weather) {
  if (weather.daily.isEmpty) return weather.condition;
  final tip = wearTipToday(weather).text;
  final (:name, :chance) = weather.falling;
  return chance > kLikelyRain ? '$tip. Up to $chance% chance of ${name.toLowerCase()}.' : '$tip.';
}
