<div align="center">

<img src="docs/icon.png" alt="Clothesly app icon" width="96" height="96">

# Clothesly

**Know what to wear before you step outside.**

Clothesly checks the weather where you are, picks an outfit from the clothes you own, and shows it on a 3D model you can turn around.

### [Download for Android (APK, 191 MB)](https://github.com/shivanjayb/Clothesly/releases/latest/download/clothesly.apk)

Android 7.0 or newer · [Release notes](https://github.com/shivanjayb/Clothesly/releases/latest)

</div>

<table>
  <tr>
    <td width="50%"><img src="docs/showcase/today.jpg" alt="A hand holding a phone with Clothesly open. It is 52° with light rain, and a 3D model wears a navy rain jacket, khaki chinos and white sneakers."></td>
    <td width="50%"><img src="docs/showcase/wardrobe-and-looks.jpg" alt="Two phones: a wardrobe with a green and a blue shirt hanging on a rail, and a page of whole outfits to try."></td>
  </tr>
  <tr>
    <td align="center"><b>Today's outfit</b></td>
    <td align="center"><b>Your wardrobe, and looks to try</b></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/showcase/scan-and-model.jpg" alt="Two phones: clothes found in photos, ready to add to the wardrobe, and a 3D model with body shapes to choose from."></td>
    <td width="50%"><img src="docs/showcase/forecast-and-why.jpg" alt="Two phones: the forecast by the hour and day, and the reasons for today's outfit, with rain, wind, humidity and UV."></td>
  </tr>
  <tr>
    <td align="center"><b>Scan your clothes, shape your model</b></td>
    <td align="center"><b>The forecast, and why this outfit</b></td>
  </tr>
</table>

The screens are from the app, filled with sample clothes and weather.

## What it does

- **Today**: the weather, what to wear, what to leave at home, and why. Pick where you're going: everyday, office, college, business, a date and more.
- **Your wardrobe**: photograph your clothes and the Android app finds each piece, cuts it out and names its type and color. You check everything before it is added.
- **Looks to try**: more than 800 whole outfits beyond your own clothes, including traditional dress.
- **Your model**: woman, man or neutral, with your body shape, build, skin and hair color.
- **Forecast**: by the hour and for the next days, with rain, wind, humidity, UV and air quality.
- **Offline, and without an account**: your clothes stay on the phone. With an account they are also saved online.

Outfits are picked by rules that weigh the weather, the occasion and color, not by a chatbot. The same day and occasion give the same outfit until you ask for another.

## Install on Android

1. On your phone, open the [download link](https://github.com/shivanjayb/Clothesly/releases/latest/download/clothesly.apk).
2. Open the downloaded file. If Android asks, allow your browser to install apps.
3. Tap **Install**, open Clothesly, and choose **Browse as a guest** to start without an account.

If you have an earlier test build, uninstall it first: it was signed with a different key, so Android won't install this one over it. Uninstalling deletes clothes that were kept only on the phone.

Clothesly isn't on Google Play or the App Store yet, and there is no iPhone download. It has been tested on Android emulators, not yet on a range of real phones, so please [report what goes wrong](https://github.com/shivanjayb/Clothesly/issues).

## Your photos

Face and body photos are optional. They are read on the phone and never saved or uploaded: only the result is kept, such as a body shape and a skin color, and you can change it. Clothes are found in photos on the phone too. With an account, the photos of your clothes are saved in your own private storage.

## How it works

1. The app finds your location, or uses the city you typed, and fetches the forecast. Offline it shows the last one and says when it is from.
2. The picker adjusts the temperature for how warm or cold you run, then scores the outfits your clothes can make by weather, occasion and color.
3. Clothes and answers are kept on the phone and, with an account, synced to Supabase when there is a connection.

| Part | Built with |
|---|---|
| App | [Flutter](https://flutter.dev), one codebase for Android and iOS |
| Accounts and sync | [Supabase](https://supabase.com) |
| Weather | [wttr.in](https://wttr.in); air quality from [Open-Meteo](https://open-meteo.com) |
| City names | [Nominatim](https://nominatim.org), OpenStreetMap |
| Reading photos on Android | ML Kit and LiteRT, on the phone |

Your own clothes are matched in [ai_service.dart](lib/services/ai_service.dart), ideas in [stylist.dart](lib/services/stylist.dart), the forecast in [weather_service.dart](lib/services/weather_service.dart), and offline use and syncing in [sync.dart](lib/services/sync.dart). [CLAUDE.md](CLAUDE.md) is the map of the code and its rules.

## Run it yourself

Install [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or newer, then:

```bash
git clone https://github.com/shivanjayb/Clothesly.git
cd Clothesly
flutter pub get
flutter run
```

Check your changes with:

```bash
flutter analyze
flutter test
```

The app uses the Supabase project in [main.dart](lib/main.dart). To run your own, change it there and apply the files in [supabase/migrations](supabase/migrations). [docs/release.md](docs/release.md) says how to release.
