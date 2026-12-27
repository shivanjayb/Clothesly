# Clothesly

Clothesly helps you decide what to wear using the clothes you already own. It combines your wardrobe, where you are going, your coloring and build, and how warm you run with a local forecast to suggest an outfit, show it on a 3D model shaped like you and explain the choice. It works offline and without an account.

## How it works

1. Answer a few optional questions about yourself and photograph your clothes. On Android the app finds each piece in a photo, on the phone itself; elsewhere you name each photo. Everything is kept on the phone, and with an account also in Supabase, so it is the same on every phone.
2. The app finds your location, or uses the city you typed, and fetches the forecast. Offline it shows the last one and says when it is from. Temperature, rain, wind, humidity and UV inform the recommendation.
3. A rule-based picker adjusts the temperature for personal comfort, scores the outfits your garments can make by weather, occasion and color, and says what to leave at home. The same day and occasion yield a stable suggestion until you ask for another. **Looks to try** has more than 700 whole outfits beyond your wardrobe, including traditional dress.

Flutter provides the interface across supported targets. The recommendation logic lives in [ai_service.dart](lib/services/ai_service.dart) and, for ideas, [stylist.dart](lib/services/stylist.dart); the forecast in [weather_service.dart](lib/services/weather_service.dart); offline use and syncing in [sync.dart](lib/services/sync.dart). [CLAUDE.md](CLAUDE.md) is the map of the code and its rules, and [docs/release.md](docs/release.md) says how to release.

## Run locally

Install Flutter and use a configured browser, emulator or device. The app initializes a Supabase project in [main.dart](lib/main.dart). For an independent deployment, configure your own project and apply the schema in [supabase/migrations](supabase/migrations).
```bash
flutter pub get
flutter devices
flutter run -d chrome
flutter analyze
flutter test
```
