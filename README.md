# Clothesly

Clothesly helps you decide what to wear using the clothes you already own. It combines your wardrobe, preferred style and thermal comfort with a local forecast to suggest an outfit and explain the choice.

## How it works

1. Create an account and add garments to your wardrobe. Supabase handles sign-in and stores profile and wardrobe data.
2. The app resolves the selected location and fetches the forecast. Temperature and chance of rain inform the recommendation.
3. A rule-based picker filters available garments by category and style, adjusts the temperature for personal comfort, and selects an outfit. The same day and style yield a stable suggestion until you shuffle.

Flutter provides the interface across supported targets. The recommendation logic lives in [ai_service.dart](lib/services/ai_service.dart), and the location and forecast integrations live in [weather_service.dart](lib/services/weather_service.dart).

## Run locally

Install Flutter and use a configured browser, emulator or device. The app initializes a Supabase project in [main.dart](lib/main.dart). For an independent deployment, configure your own project and provision the data expected by the [database service](lib/services/database_service.dart).
```bash
flutter pub get
flutter devices
flutter run -d chrome
flutter analyze
flutter test
```
