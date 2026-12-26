# Clothesly — project map

Flutter app (package `shivanjay`) that suggests outfits from someone's coloring and build, the occasion, local tradition, their wardrobe and the weather where they are.
Backend: Supabase (auth + `profiles`, `clothes` tables; schema in `supabase/migrations`). Weather: wttr.in (no key). Air quality: Open-Meteo (no key, free for non-commercial use only, credit shown). Geocoding: Nominatim.

## Save tokens: read the graph first
A graphify knowledge graph of `lib/` lives in `graphify-out/` (gitignored, local):
- `graphify-out/GRAPH_REPORT.md`: communities, hub nodes, suggested questions. Read this before opening files.
- `graphify-out/graph.json`: query it with `graphify query "<question>"`, `graphify path A B`, or `graphify explain X`.
- After code changes, refresh it with `/graphify lib --update` (AST only, no LLM tokens).
Only open source files the graph points you to.

## Layout (lib/)
| File | Role |
|---|---|
| `main.dart` | Supabase init, `ClotheslyApp`, `MainShell` (owns the shared `FoggyWindow`, the floating glass tab bar, fade-through tab switch) |
| `theme/app_theme.dart` | **Design tokens**: `AppColors`, `SceneKind` + `sceneFor(condition)`, `Sky` (scene palettes, drop and frost amounts), `Space`, `Radii`, `Motion`, `AppText` type ramp (bundled Rubik), `formatTemp`, `weatherIcon`, `isRainy` |
| `widgets/ui.dart` | **Component kit**: `Glass`, `Pressable` (focus ring, keyboard, semantics; `glass: true` swells and wobbles), `AppButton` (`ButtonVariant.onLabel` for care labels), `IconCircleButton`, `SurfaceCard`, `SectionHeader`, `InsetSection`, `InsetGroup`, `ChoicePill`/`ChoiceRow`, `ListRow`, `IconTile`, `AppSwitch`, `AppTextField` (`error`, `onChanged`, `focusNode`), `FieldError`, `FormMessage`, `ErrorState`, `LargeTitlePage`, `ContentWidth`, `showAppSheet`, `InitialsAvatar`, `EmptyState`, `SkeletonBox`, `navClearance()` |
| `widgets/liquid_glass.dart` | `LiquidGlass` (bends and softens the screen behind it; clear or `readable`), `GlassRim` (light on the edge, drawn as a mesh: Flutter's gradients can crash software OpenGL, flutter/flutter#197912, so keep them off things that are on every screen) |
| `widgets/glass_controls.dart` | `GlassSelector` (equal choices with a lens you tap or slide; behind the tab bar and `AppSegmented`), `AppSlider`, `showAppAlert` + `GlassAction` |
| `widgets/clothesline.dart` | **The signature**: `Clothesline` (one card in front, swipe, `lineKey` change re-hangs), `HangingRow` (scrollable line), `HangingWordmark`, and the `Swing` pendulum physics behind them |
| `widgets/garment.dart` | `GarmentCard`, `CareLabel` (cream stitched card), `GarmentTint` (card colour from the photo or the name), `GarmentPicture`, drawings for pieces without a photo |
| `widgets/motion.dart` | `Reveal` (staggered entrance), `RevealWords`, `CountTo` |
| `widgets/weather_tiles.dart` | `WhyTiles` on Today: temperature scale, rain filling a tile, wind, humidity, UV, air quality |
| `widgets/style_card.dart` | Someone's palette and fits on a care label (Profile and setup) |
| `widgets/photo_picker.dart` | `pickPhoto`: the one way to ask for the camera or photo library |
| `widgets/links.dart` | `CreditLink`: photo and data credits |
| `widgets/hour_line.dart` | Forecast's hourly temperatures as a line with the weather hanging from it |
| `widgets/foggy_window.dart` | `FoggyWindow` (animated fogged pane, finger wipes; clears then mists over when the weather changes) and `WindowWeather.show(condition)`, which sets the weather behind every screen |
| `widgets/scene_painter.dart` | The garden scene behind the glass, painted in code once per `SceneKind` (sharp + fogged) |
| `widgets/hour_timeline.dart` | Play button + hour ruler on Today; stops only on real forecast hours |
| `widgets/bottom_nav.dart` | `NavTab` enum + floating glass tab bar |
| `screens/style_setup_screen.dart` | Right after sign in: face photo, body photo, then the reading, every part of which can be changed |
| `screens/home_screen.dart` | "Today": advice headline, occasions, outfit on the clothesline (tap the front card to turn it over), Ideas / My clothes, "Another outfit", temperature and hour timeline, why this outfit, next days |
| `screens/forecast_screen.dart` | Current conditions, `HourLine`, daily range bars, what-to-wear tips |
| `screens/wardrobe_screen.dart` | One clothesline per type, filter chips, piece sheet (tap a card; edit and remove live there), one sheet to add (`showAddPieceSheet`) or edit a piece with its own photo, delete with rollback + Undo, guest prompt |
| `screens/profile_screen.dart` | Account, thermal slider, units, validated city + GPS location, privacy policy, sign in / sign out, delete account |
| `screens/signin_screen.dart` | Sign in; exports `AuthHero`, `LegalNote` (reused by create account) |
| `screens/create_account_screen.dart` | Sign up |
| `services/*` | `AuthService`; `DatabaseService` (CRUD, batched seed; writes throw `NotSignedInException` for guests); `WeatherService` (throws `WeatherException`, never fake data); `Stylist` (ideas for an occasion, anyone's wardrobe); `AIService` (deterministic rule-based picks from their own clothes + honest reasoning); `StyleProfile` (face, skin, body, wears) and `style_rules.dart` (palettes and fits from it); `traditions.dart` (local dress by region, then country); `PhotoAnalysis` (reads face and body photos on the phone); `LocationService`; `OutfitPhotos` (real garment photos); `OwnPhotos` (photos people take of their clothes); `sample_wardrobe.dart`; `Catalog` (shared clothing types/styles and `Occasion`); `wear_tips.dart` (one advice rule for Today and Forecast) |
| `../docs/` | The public site (GitHub Pages): privacy policy and account deletion, which both stores link to. `docs/release.md` says how to release |
| `../shaders/foggy_glass.frag` | Fog, ripples, drops, trails, frost. `kMaxLuma` caps brightness so text stays readable |
| `../shaders/liquid_glass.frag` | Refraction at a rounded rim, magnification, colour fringe, and the same brightness cap |

Clothing `category` is stored as `"<Type> - <Style>"`, split on `' - '` because `T-shirt` has its own hyphen (e.g. `Hoodie - Casual`); use `Catalog` for every list of types/styles.
Temperatures arrive in Celsius; display through `formatTemp(c, useCelsius: profile['temp_unit'] != 'Fahrenheit')`.

## Photos of people
- Face and body photos are read on the phone, held in memory only, and never uploaded, saved or logged. Only words (`face_shape`, `skin_depth`, `undertone`, `body_shape`, `wears`) are stored.
- Dart decodes the photo and calls the `clothesly/photo_analysis` channel: `PhotoAnalysis.kt` (ML Kit) and `PhotoPoints.swift` (Apple Vision, called by `PhotoAnalysis.swift`) return points, and Dart turns them into a reading. Keep the rules in Dart so both phones agree.
- On the iPhone simulator Vision's face points are noise and it reads no bodies. `PhotoPoints` looks twice and refuses a face when the looks differ. CI checks the real points by running `PhotoPoints.swift` on a Mac (`.github/scripts/photos`).
- ML Kit sends Google its own usage statistics, never the photo. Say so in the store privacy forms.
- Readings are estimates: always let the person change them, and describe a body only by what suits it.
- `image_picker` opens the system camera, so Android needs no camera permission. iOS has its usage strings.

## Photos of clothes
- `assets/photos.json` is a hand-picked list of links to free-licence Unsplash photos, each with its photographer and page. Nothing is downloaded into the app, and the credit is shown wherever the photo is.
- A piece is only shown with a photo of that garment in that color (`colour`, a name from `styleColors`); otherwise it gets a drawing. Look at a photo before adding it, and never scrape an image search.
- To change source, implement `OutfitPhotos`.
- People's own photos go through `OwnPhotos`: shrunk on the phone to 900 px (roughly 50 to 150 KB, no location or camera details), then kept in the private `clothes` storage bucket under `<user id>/`. `image_url` holds that path; anything starting with `http` is a library link. Load pictures through `OwnPhotos.source`, because private files need the signed-in person's token.
- Files never change once saved. Replacing a photo saves a new file and deletes the old one; removing a piece deletes its file only once Undo is gone.

## Android and iOS
- App ID `io.github.shivanjayb.clothesly` on both, permanent once released. Store signing comes from `android/key.properties`, which is never committed; without it the test key signs.
- New data collected or a new service called: update `docs/privacy.html` and `ios/Runner/PrivacyInfo.xcprivacy` in the same change.
- Accounts are deleted by `AuthService.deleteAccount`: photos first, then `delete_my_account()` in the database, which refuses while photos are left.
- One Flutter codebase, native build for each. Flutter 3.50 or newer; Android minSdk 24; iOS 15. Plugins come through Swift Package Manager, so there is no Podfile.
- `.github/workflows/apps.yml` builds both on every pull request, opens the app on an emulator and a simulator (`integration_test/app_test.dart`, sample data in `sample_backend.dart`) and uploads the APK and screenshots.
- Release builds must stay unshrunk (`isMinifyEnabled = false`): R8 removes constructors ML Kit finds by name, and the emulator test is a debug build, so it would not notice.
- The device test also runs the native photo reading on two library photos (Android; for iOS that check runs on a Mac).
- System bars: use `AppTheme.systemBars`, never `SystemUiOverlayStyle.light` (it paints Android's navigation bar black).
- Launch screens and `@color/canvas` match `AppColors.canvas`. The app icon is drawn by `tool/icon.js`; change it there and re-run.
- A new permission needs its line in both `AndroidManifest.xml` and `Info.plist`; iOS refuses without a usage string.

## The one signature: the clothesline
- Clothes are always pegged to a line in front of the window. Use `Clothesline` / `HangingRow`; don't build other carousels or grids for pieces.
- Things that hang move like things that hang: drive them with `Swing` (wind comes from the forecast's real `windKmh`), never a decorative loop. `Swing` sleeps when still.
- Paper and cloth (`GarmentCard`, `CareLabel`) use `AppColors.onLabel*` text; glass uses `AppColors.ink*`. Don't mix them.
- Card colour comes from the garment via `GarmentTint`; the control under the line picks up the front card's colour.
- Everything else stays quiet. New motion must show a change of state; springs for things that move, `Reveal` for things that arrive.

## UI rules (Foggy Glass)
- Every screen sits on a `FoggyWindow`. Tabs share the one in `MainShell`; a pushed full screen brings its own. Screens that load weather call `WindowWeather.show`.
- Headline facts are set straight on the glass; grouped content goes on `Glass` / `SurfaceCard` panels. No opaque page backgrounds.
- Never hardcode colours, sizes or text styles in screens: use `AppColors`, `Space`, `Radii`, `AppText`.
- Every tappable thing goes through `Pressable` (0.97 scale on touch-down, haptic) or `AppButton`. Buttons and pills use `glass: true`; rows and cards don't.
- `Glass(blur: true)` only where content or photos pass underneath (tab bar, `IconCircleButton(overPhoto: true)`): the window is already fogged, and blur is expensive.
- `LiquidGlass` reads the screen, so it only works where the phone draws with Impeller (all iPhones, nearly all Androids); web and widget tests get its `fallback`. Never put it under an `Opacity` or fade: there it sees nothing. Animate its `blur` and `bend` instead, as `showAppAlert` does.
- To see it without a phone: `flutter test --enable-impeller --update-goldens` on a throwaway golden test, with a Vulkan driver such as lavapipe in `VK_DRIVER_FILES`.
- Scroll pages use `LargeTitlePage` (`header:` replaces the big title); bottom padding comes from `navClearance(context)`.
- Animations use `Motion.of(context, …)` so Reduce Motion is respected; curves `Motion.out` / `Motion.drawer`.
- Destructive actions confirm with `showAppAlert`; inline errors sit under their field, not in snackbars.
- Empty states sell the next action (`EmptyState`, or a `CareLabel` note on Today's line). Failed loads use `ErrorState` with Try again.
- Never show invented data or report success for a write that didn't happen; guests get a Sign in prompt.
- Text on the window and glass must keep >= 4.5:1; `test/foggy_glass_test.dart` checks the tokens against `kMaxLuma`; new tap targets >= 44pt; fixed heights scale with `MediaQuery.textScalerOf`.
- Dark theme only. In widget tests use `pump`, not `pumpAndSettle`: the window never settles.
