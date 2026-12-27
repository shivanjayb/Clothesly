# Clothesly

Clothesly helps you decide what to wear using the clothes you already own. It combines your wardrobe, where you are going, your coloring and build, and how warm you run with a local forecast to suggest an outfit, show it on a 3D model and explain the choice.

## How it works

1. Create an account, answer a few optional questions about yourself and add garments to your wardrobe. Supabase handles sign-in and stores profile and wardrobe data.
2. The app resolves the selected location and fetches the forecast. Temperature, rain, wind, humidity and UV inform the recommendation.
3. A rule-based picker adjusts the temperature for personal comfort, scores the outfits your garments can make by weather, occasion and color, and says what to leave at home. The same day and occasion yield a stable suggestion until you ask for another. You can also get ideas for outfits beyond your wardrobe.

Flutter provides the interface across supported targets. The recommendation logic lives in [ai_service.dart](lib/services/ai_service.dart) and, for ideas, [stylist.dart](lib/services/stylist.dart), and the location and forecast integrations live in [weather_service.dart](lib/services/weather_service.dart).

## Run locally

Install Flutter and use a configured browser, emulator or device. The app initializes a Supabase project in [main.dart](lib/main.dart). For an independent deployment, configure your own project and apply the schema in [supabase/migrations](supabase/migrations).
```bash
flutter pub get
flutter devices
flutter run -d chrome
flutter analyze
flutter test
```
