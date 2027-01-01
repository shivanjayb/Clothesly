import 'package:flutter/cupertino.dart';

import '../theme/app_theme.dart';
import 'weather_service.dart';

/// One line of clothing advice for a day, with the icon that goes with it.
typedef WearTip = ({IconData icon, Color color, String text});

/// Above this chance of rain, advice assumes it will rain.
const double kLikelyRain = 40;

/// The words have to fit every plan, from a wedding to a day at home; only a
/// workout has its own in the cold, where nobody trains in a coat.
WearTip wearTip(DailyForecast day, {double rainChance = 0, double snowChance = 0, bool training = false}) {
  if (snowChance > kLikelyRain && snowChance > rainChance) {
    return (icon: CupertinoIcons.snow, color: AppColors.cold, text: training ? 'Warm layers and shoes with grip' : 'Warm coat and shoes with grip');
  }
  if (isRainy(day.condition) || rainChance > kLikelyRain) {
    // Nobody wears a jacket for warm rain, or trains in one when it is mild.
    if (day.maxTemp > (training ? 12 : 26)) return (icon: CupertinoIcons.umbrella_fill, color: AppColors.cold, text: 'Light fabrics that dry fast, and closed shoes');
    return (icon: CupertinoIcons.umbrella_fill, color: AppColors.cold, text: 'Waterproof layer and closed shoes');
  }
  if (day.maxTemp < 6) {
    return (icon: CupertinoIcons.snow, color: AppColors.cold, text: training ? 'Warm training layers and gloves' : 'Warm coat, warm layers and a scarf');
  }
  if (day.maxTemp < 10 && !training) {
    return (icon: CupertinoIcons.wind, color: AppColors.cold, text: 'Jacket or coat, and closed shoes');
  }
  if (day.maxTemp < 17) {
    return (icon: CupertinoIcons.wind, color: AppColors.ink, text: 'Light jacket or a warm top');
  }
  if (day.maxTemp > 26) {
    return (icon: CupertinoIcons.sun_max_fill, color: AppColors.warm, text: 'Breathable fabrics, keep it light');
  }
  return (
    icon: CupertinoIcons.checkmark_seal_fill,
    color: AppColors.success,
    text: 'Light clothes, and a layer for the evening',
  );
}

/// Today's advice, for what is left of the day: once the rain and the warm hours
/// are over, they are no reason to dress for them. Half way between now and the
/// warmest hour to come, so a cold morning isn't dressed for its afternoon.
WearTip wearTipToday(WeatherData weather, {bool training = false}) {
  final now = weather.wearTemp, later = weather.laterToday?.warmest.temp ?? now, day = weather.daily.first;
  return wearTip(
    DailyForecast(day: day.day, maxTemp: later > now ? (now + later) / 2 : now, minTemp: day.minTemp, condition: weather.condition),
    rainChance: weather.rainChance,
    snowChance: weather.snowChance,
    training: training,
  );
}

/// Today's advice as the headline on the window. Mentions rain or snow when it's likely.
String todayHeadline(WeatherData weather, {bool training = false}) {
  if (weather.daily.isEmpty) return weather.condition;
  final tip = wearTipToday(weather, training: training).text;
  final (:name, :chance) = weather.falling;
  return chance > kLikelyRain ? '$tip. Up to $chance% chance of ${name.toLowerCase()}.' : '$tip.';
}
