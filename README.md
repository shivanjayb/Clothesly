<div align="center">

<img src="docs/assets/logo.svg" alt="Clothesly logo" width="120" height="120" />

# Clothesly

**Know what to wear before you step outside.**

Clothesly picks an outfit from the clothes you actually own, matched to today's local forecast and to how warm or cold you personally run.

![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.11-0175C2?logo=dart&logoColor=white)
![Supabase](https://img.shields.io/badge/Supabase-Auth%20%2B%20Postgres-3ECF8E?logo=supabase&logoColor=white)
![Platforms](https://img.shields.io/badge/platforms-iOS%20%7C%20Android%20%7C%20Web-lightgrey)

</div>

---

## Contents

- [What is Clothesly?](#what-is-clothesly)
- [Why it matters](#why-it-matters)
- [Features](#features)
- [Screenshots](#screenshots)
- [How it works](#how-it-works)
- [Tech stack](#tech-stack)
- [Project structure](#project-structure)
- [Getting started](#getting-started)
- [Building for release](#building-for-release)
- [How it was built](#how-it-was-built)
- [Roadmap](#roadmap)

---

## What is Clothesly?

Clothesly is a cross-platform wardrobe and styling app built with Flutter. You add the pieces you own, tell it where you are and whether you tend to feel cold or warm, and it suggests a complete outfit for the day based on the live weather: temperature, conditions and the chance of rain.

## Why it matters

Deciding what to wear is a small daily decision that goes wrong surprisingly often: a forecast checked in a hurry, a jacket left at home, an umbrella forgotten on the one rainy day. Clothesly brings the forecast and your closet together in one place, so the answer to "what should I wear today?" takes seconds and fits both the weather and you.

- **Personal, not generic.** Suggestions come only from your own wardrobe, never a stock catalogue.
- **Tuned to how you feel temperature.** A "runs cold / runs warm" setting shifts what the app considers chilly.
- **Honest.** If the weather can't be loaded, the app says so instead of guessing; if you're not signed in, it never pretends to save.

## Features

| | |
|---|---|
| **Today** | Live weather for your city, today's high and low, a rain alert when rain is likely, and an outfit picked from your wardrobe. Switch style (Casual, Formal, Sporty, Minimalist, Streetwear), shuffle for another combination, and tap **Why this?** for the reasoning. |
| **Forecast** | Hourly forecast for the next 24 hours, a 3-day outlook with temperature range bars, and a "what to wear" tip for each day. |
| **Wardrobe** | Add pieces by name, type and style, filter by type, remove with undo, or load a sample wardrobe to try the app quickly. |
| **Profile** | Temperature sensitivity slider, °C / °F, and location by typed city (validated against the forecast) or GPS. |
| **Accounts** | Email sign-up and sign-in with Supabase, plus a guest mode for browsing. |
| **Accessibility** | Screen-reader labels, Dynamic Type support, 44pt touch targets, WCAG-checked contrast, and Reduce Motion support. |

## Screenshots

Screenshots are coming soon.

## How it works

```mermaid
flowchart LR
    U[User] --> App[Flutter app]
    App -->|sign in, profile, wardrobe| SB[(Supabase<br/>Auth + Postgres)]
    App -->|city forecast| W[wttr.in<br/>weather API]
    App -->|GPS to city name| N[Nominatim<br/>OpenStreetMap]
    W --> R[Outfit engine]
    SB --> R
    R -->|outfit + reasoning| App
```

1. **Sign in.** Supabase Auth handles accounts. Your profile (city, units, temperature sensitivity) and wardrobe are stored in Supabase Postgres.
2. **Get the weather.** The app fetches current conditions, hourly and 3-day forecasts for your city from [wttr.in](https://wttr.in). With GPS, coordinates are turned into a city name using OpenStreetMap's Nominatim.
3. **Pick an outfit.** A rule-based outfit engine (`lib/services/ai_service.dart`):
   - adjusts the temperature by your sensitivity ("feels like" for *you*),
   - chooses a warm or light top, avoids shorts in cold or rain, picks shoes, and adds an umbrella or warm accessory when needed,
   - prefers pieces in the style you selected,
   - and keeps the same picks for the day until you ask to shuffle.
4. **Explain it.** The "Why this?" sheet is written from the pieces that were actually chosen, in your units.

Clothing is stored with a category of the form `"<Type> - <Style>"` (for example `Hoodie - Casual`), using one shared vocabulary defined in `lib/services/catalog.dart`.

## Tech stack

| Layer | Technology |
|---|---|
| App framework | [Flutter](https://flutter.dev) (Dart 3.11) for iOS, Android and Web |
| Design | Custom iOS-style "Liquid Glass" design system: tokens in `lib/theme/app_theme.dart`, components in `lib/widgets/ui.dart` |
| Backend | [Supabase](https://supabase.com): authentication and Postgres (`profiles`, `clothes` tables) |
| Weather | [wttr.in](https://wttr.in) JSON API (no key required) |
| Geocoding | [Nominatim](https://nominatim.org) (OpenStreetMap) |
| Location | `geolocator`, `permission_handler` |
| Images | `cached_network_image` |
| Networking | `http` |
| Android build | Gradle 9.5, Android Gradle Plugin 9.3, Kotlin 2.4 |

## Project structure

```
lib/
├── main.dart                     # App entry, Supabase init, tab shell with floating glass tab bar
├── theme/
│   └── app_theme.dart            # Colors, weather skies, spacing, radii, motion, type scale
├── widgets/
│   ├── ui.dart                   # Shared components (glass, buttons, fields, lists, sheets, states)
│   └── bottom_nav.dart           # Floating tab bar
├── screens/
│   ├── home_screen.dart          # Today: weather, rain alert, outfit, next days
│   ├── forecast_screen.dart      # Hourly + daily forecast and what-to-wear tips
│   ├── wardrobe_screen.dart      # Wardrobe grid, filters, add/remove pieces
│   ├── profile_screen.dart       # Sensitivity, units, location, account
│   ├── signin_screen.dart        # Sign in
│   └── create_account_screen.dart# Sign up
└── services/
    ├── auth_service.dart         # Supabase Auth wrapper
    ├── database_service.dart     # Profile and wardrobe CRUD
    ├── weather_service.dart      # wttr.in + Nominatim
    ├── ai_service.dart           # Outfit engine and explanation
    └── catalog.dart              # Shared clothing types and styles
```

## Getting started

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) (stable channel, Dart 3.11 or newer)
- For Android: Android Studio with an emulator or a device, and JDK 17–21
- For iOS: Xcode and CocoaPods (macOS only)

### Run locally

```bash
git clone https://github.com/shivanjayb/Clothesly.git
```

```bash
cd Clothesly
```

```bash
flutter pub get
```

```bash
flutter run
```

Pick a target when asked, or name one directly, for example `flutter run -d chrome` for the web version.

### Supabase setup

The app connects to a Supabase project set in `lib/main.dart`. To use your own project:

1. Create a project at [supabase.com](https://supabase.com).
2. Create a `profiles` table (`id` uuid primary key referencing `auth.users`, `full_name` text, `location` text, `temp_unit` text, `temp_sensitivity` float8, `updated_at` timestamptz).
3. Create a `clothes` table (`id` uuid primary key, `user_id` uuid referencing `auth.users`, `name` text, `category` text, `image_url` text, `weather_tags` text[], `created_at` timestamptz default `now()`).
4. Turn on Row Level Security so each user can only read and write their own rows.
5. Replace the `url` and `anonKey` in `lib/main.dart` with your project's URL and publishable (anon) key.

## Building for release

**Android APK**

```bash
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`. It is currently signed with the debug key, which is fine for testing; add a release signing configuration before publishing to Google Play.

**iOS**

```bash
flutter build ios --release
```

**Web**

```bash
flutter build web --release
```

## How it was built

1. **Foundation.** Started as a Flutter app with Supabase for accounts and storage, wttr.in for weather, and a rule-based outfit engine.
2. **Redesign.** Rebuilt the interface as an iOS-style "Liquid Glass" design: a token-based theme, a shared component kit, a floating glass tab bar, weather-tinted skies, and large-title pages.
3. **UX and accessibility review.** Ran a structured review covering accessibility, usability, visual consistency and interaction. That led to honest loading and error states, a guest mode that never fakes saving, per-field form errors, contrast fixes, screen-reader labels and Dynamic Type support.
4. **Build tooling.** Upgraded the Android build to Gradle 9.5 and AGP 9.3 to match the current Flutter release.

## Roadmap

- Dark mode
- Outfit suggestions for future days from the Forecast tab
- Photos for wardrobe pieces
- Daily outfit notifications
- Real Sign in with Apple and Google
