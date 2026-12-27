# Clothesly: project map

Flutter app (package `shivanjay`) that shows the weather where someone is, then what to wear and what to skip, as ideas or from their own wardrobe, on a 3D model. Occasion, tradition, coloring and what they told us count too.
Backend: Supabase (auth + `profiles`, `clothes`, `saved_looks` tables; schema in `supabase/migrations`). Weather: wttr.in (no key). Air quality: Open-Meteo (no key, free for non-commercial use only, credit shown). Geocoding: Nominatim.

## Save tokens: read the graph first
A graphify knowledge graph of `lib/` lives in `graphify-out/` (gitignored, local):
- `graphify-out/GRAPH_REPORT.md`: communities, hub nodes, suggested questions. Read this before opening files.
- `graphify-out/graph.json`: query it with `graphify query "<question>"`, `graphify path A B`, or `graphify explain X`.
- After code changes, refresh it with `/graphify lib --update` (AST only, no LLM tokens).
Only open source files the graph points you to.

## Layout (lib/)
| File | Role |
|---|---|
| `main.dart` | Supabase init, `ClotheslyApp`, `MainShell` (floating tab bar, fade-through tab switch) |
| `theme/app_theme.dart` | **Design tokens**: `AppColors`, `Shadows`, `Daylight` and `sceneFor(condition)`, `Space`, `Radii`, `Motion`, `AppText` (bundled Hanken Grotesk), `formatTemp`, `weatherIcon`, `isRainy` |
| `widgets/ui.dart` | **Component kit**: `Panel`, `SurfaceCard`, `Heading`, `Pressable` (focus ring, keyboard, semantics), `AppButton`, `IconCircleButton`, `HintPill`, `PageDots`, `SectionHeader`, `InsetSection`/`InsetGroup`, `ChoiceRow`, `ListRow`, `IconTile`, `AppSwitch`, `AppTextField`, `FieldError`, `FormMessage`, `ErrorState`, `EmptyState`, `SkeletonBox`, `LargeTitlePage`, `ContentWidth`, `showAppSheet`, `navClearance()` |
| `widgets/controls.dart` | `PillSelector` (equal choices, tap or slide; behind the tab bar and `AppSegmented`), `AppSlider`, `showAppAlert` + `AlertAction` |
| `widgets/showroom.dart` | `Showroom` (plain wall behind every page), `RoomStage` (picture of the room at the top of one), `WindowWeather.show(condition)` for the daylight in it |
| `widgets/garment3d.dart` | **The 3D clothes**: `GarmentModel.of(name, type)`, `GarmentView` (a piece on its hanger in its own color), `DressedModel` (the outfit on a mannequin), `TurnController` (drag, fling, turn to a side) |
| `widgets/rail.dart` | **The signature**: `Rail` (one piece in front, swipe; a new `lineKey` rolls in new pieces), `RailRow` (scrollable rail), `HangingWordmark`, `Swing` pendulum physics |
| `widgets/garment.dart` | `GarmentTint` (color from the name or the photo), `GarmentPicture`, `GarmentCard` (white card), drawings for pieces without a photo or model |
| `widgets/body_figures.dart` | `BodyShapePicker`: five plain figures to choose from |
| `widgets/google_button.dart` | `GoogleButton`: "Continue with Google", on sign in and sign up. Works once it is switched on in Supabase (`docs/release.md`); the way back into the app is `signInCallback` |
| `widgets/motion.dart` | `Reveal` (staggered entrance), `RevealWords`, `CountTo` |
| `widgets/weather_tiles.dart` | `WhyTiles` on Today: temperature scale, rain filling a tile, wind, humidity, UV, air quality |
| `widgets/style_card.dart`, `photo_picker.dart`, `links.dart` | Someone's palette and fits; `pickPhoto`, the one way to ask for the camera or library; `TextLink` and `CreditLink` (photo and data credits) |
| `widgets/hour_line.dart`, `hour_timeline.dart` | Forecast's hours as a line; Today's play button + hour ruler, which stops only on real forecast hours |
| `widgets/bottom_nav.dart` | `NavTab` enum + floating tab bar |
| `screens/signin_screen.dart`, `create_account_screen.dart` | Sign in (exports `AuthHero`, `LegalNote`, and `goToApp`, which decides who gets the questions) and sign up |
| `screens/about_you_screen.dart` | The questions after signing in, one to a page, all skippable; Profile opens single pages with `only:` |
| `screens/style_setup_screen.dart` | The last question: face photo, body photo, then the reading, every part of which can be changed |
| `screens/home_screen.dart` | "Today": weather and the outfit on the model, hours, headline, occasions, My clothes / Ideas (own clothes first, once they make an outfit), "Another outfit", save the look, its pieces on a `Rail`, what to skip, why, next days |
| `screens/forecast_screen.dart` | Now, `HourLine`, daily range bars, what-to-wear tips |
| `screens/wardrobe_screen.dart` | A wall for each type, saved looks, filter chips with Favorites, cards, guest prompt; `showAddPieceSheet` |
| `screens/rail_screen.dart` | Everything of one type on a `Rail` |
| `screens/piece_screen.dart` | One piece to turn round, what goes with it, the one sheet to add or edit (`showPieceSheet`), and `Closet`: the clothes Wardrobe, a rail and a piece share (hearts, delete with rollback + Undo) |
| `screens/looks_screen.dart` | Saved looks: open, turn, delete |
| `screens/profile_screen.dart` | About you, colors and fits, thermal slider, units, validated city + GPS location, privacy policy, sign in / out, delete account |
| `services/*` | `AuthService`; `DatabaseService` (clothes, favorites, `SavedLook`, about you, batched seed; writes throw `NotSignedInException` for guests); `WeatherService` (throws `WeatherException`, never fake data); `Stylist` (Ideas: outfits to aim for, not from the wardrobe); `AIService` (My clothes: rule-based, the same all day until "Another outfit", honest reasoning); `style_profile.dart` (`AboutYou`, `StyleProfile`) and `style_rules.dart` (palettes and fits); `about_rules.dart` (what age, job, height and build change), `avoid_rules.dart` (what to skip), `color_harmony.dart`; `traditions.dart` (dress of the background someone names, then of the region, then the country); `PhotoAnalysis`; `LocationService`; `OutfitPhotos` (library photos); `OwnPhotos` (their own); `TryOn` (switched off); `sample_wardrobe.dart`; `Catalog` (shared clothing types/styles and `Occasion`); `wear_tips.dart` (one advice rule for Today and Forecast) |
| `../docs/` | The public site (GitHub Pages): privacy policy and account deletion, which both stores link to. `docs/release.md` says how to release |
| `../tool/showroom/`, `../assets/showroom/` | How the 3D clothes and the room are made, and the packed result |

Clothing `category` is stored as `"<Type> - <Style>"`, split on `' - '` because `T-shirt` has its own hyphen (e.g. `Hoodie - Casual`); use `Catalog` for every list of types/styles.
Temperatures arrive in Celsius; display through `formatTemp(c, useCelsius: profile['temp_unit'] != 'Fahrenheit')`.

## What people tell us, and photos of people
- Age (kept as a birth year), gender, ethnicity, job, height, weight and body shape are optional, used only to suggest clothes, and can be changed in Profile. Never comment on a number or a body. The outfit logic is rules, so the app never calls it AI.
- Face and body photos are read on the phone, held in memory only, and never uploaded, saved or logged. Only words (`face_shape`, `skin_depth`, `undertone`, `body_shape`, `wears`) are stored.
- Dart decodes the photo and calls the `clothesly/photo_analysis` channel: `PhotoAnalysis.kt` (ML Kit) and `PhotoPoints.swift` (Apple Vision, called by `PhotoAnalysis.swift`) return points, and Dart turns them into a reading. Keep the rules in Dart so both phones agree.
- On the iPhone simulator Vision's face points are noise and it reads no bodies. `PhotoPoints` looks twice and refuses a face when the looks differ. CI checks the real points by running `PhotoPoints.swift` on a Mac (`.github/scripts/photos`).
- ML Kit sends Google its own usage statistics, never the photo. Say so in the store privacy forms.
- Trying clothes on your own photo is switched off: `kTryOnActive` stays false until the privacy policy says where such a photo goes.
- Readings are estimates: always let the person change them, and say only what suits.
- `image_picker` opens the system camera, so Android needs no camera permission. iOS has its usage strings.

## Photos of clothes
- `assets/photos.json` is a hand-picked list of links to free-licence Unsplash photos, each with its photographer and page. Nothing is downloaded into the app, and the credit is shown wherever the photo is.
- A piece is only shown with a photo of that garment in that color (`colour`, a name from `styleColors`); otherwise its card shows the 3D model, or a drawing when there is none. Look at a photo before adding it, and never scrape an image search.
- To change source, implement `OutfitPhotos`.
- People's own photos go through `OwnPhotos`: shrunk on the phone to 900 px (roughly 50 to 150 KB, no location or camera details), then kept in the private `clothes` storage bucket under `<user id>/`. `image_url` holds that path; anything starting with `http` is a library link. Load pictures through `OwnPhotos.source`, because private files need the signed-in person's token.
- Files never change once saved. Replacing a photo saves a new file and deletes the old one; removing a piece deletes its file only once Undo is gone.

## The 3D clothes
- Our own models, made in Blender from `tool/showroom` (`pip install bpy pillow scipy scikit-image`). `garments.py` cuts, sews and hangs each piece and renders 24 steps of a turn in light grey; `worn.py` a mannequin (MakeHuman, CC0) and each layer on it; `room.py` the wall and floor. Render with `--out` outside the project; full renders are slow, so try `--only 0 --scale .3` first.
- `python pack.py CLOTHES MODEL ../../assets/showroom` packs those two folders of renders: a `.bin` of WebP pictures per kind (`on_` = worn) and `showroom.json`, which says where each picture is and goes. It writes that list anew, leaving out any kind without all 24 steps, so keep every render.
- A step has `cloth` (dyed by the app in the piece's color), `hard` (hanger, buttons, zips: keeps its color) and `shadow` (hanging pieces and the mannequin).
- A new kind needs an entry in `PIECES`, a value in `GarmentModel` and words in `GarmentModel.of`; to be worn, also `WORN` and `DressedModel`. `of` returns null when no model is like the piece, and its picture hangs on a white card instead. Never show a model of something else.
- The mannequin shows what a piece is and its color, not the exact fit.

## Android and iOS
- App ID `io.github.shivanjayb.clothesly` on both, permanent once released. Store signing comes from `android/key.properties`, which is never committed; without it the test key signs.
- New data collected or a new service called: update `docs/privacy.html` and `ios/Runner/PrivacyInfo.xcprivacy` in the same change.
- Accounts are deleted by `AuthService.deleteAccount`: photos first, then `delete_my_account()` in the database, which refuses while photos are left.
- One Flutter codebase, native build for each. Flutter 3.50 or newer; Android minSdk 24; iOS 15. Plugins come through Swift Package Manager, so there is no Podfile.
- `.github/workflows/apps.yml` builds both on every pull request, opens the app on an emulator and a simulator (`integration_test/app_test.dart`, sample data in `sample_backend.dart`) and uploads the APK and screenshots.
- Release builds must stay unshrunk (`isMinifyEnabled = false`): R8 removes constructors ML Kit finds by name, and the emulator test is a debug build, so it would not notice.
- The device test also runs the native photo reading on two library photos (Android; for iOS that check runs on a Mac).
- System bars: use `AppTheme.systemBars`, never `SystemUiOverlayStyle.dark` (it paints Android's navigation bar black).
- The app is always light, also on a phone in dark mode. Launch screens, `@color/canvas`, `web/` and `docs/style.css` match `AppColors.canvas`. `tool/icon.js` draws every icon; change it there and re-run.
- A new permission needs its line in both `AndroidManifest.xml` and `Info.plist`; iOS refuses without a usage string.

## The one signature: the rail
- Clothes hang from a dark rail in a daylit room. Use `Rail` (or `RailRow`, a row you scroll); don't build other carousels for pieces.
- Things that hang move like things that hang: drive them with `Swing` (wind comes from the forecast's real `windKmh`), never a decorative loop. `Swing` sleeps when still.
- Screens that load a forecast call `WindowWeather.show`, so the daylight follows the weather.
- New motion must show a change of state; springs for things that move, `Reveal` for things that arrive.

## UI rules (light showroom)
- Cream wall, white cards and pills with soft `Shadows`, near-black text, one orange, lots of air. Light theme only.
- A page or part introduces itself with a `Heading`: small orange capitals, a bold black heading, a grey sentence.
- One black pill (`AppButton` primary) per screen or card; it turns orange with a check (`ButtonVariant.done`) when its job is done. `secondary` is white, for the wall; `tinted` is for inside white cards.
- `AppColors.accent` is for words; `glow` is for shapes, never text on white.
- Never hardcode colors, sizes or text styles in screens: use `AppColors`, `Shadows`, `Space`, `Radii`, `AppText`.
- Every tappable thing goes through `Pressable` (0.97 scale on touch-down, haptic) or `AppButton`.
- `Panel(floating: true)` is frosted: only where content passes underneath, because blur is expensive.
- No Flutter gradients on things that are on every screen: they can crash software OpenGL (flutter/flutter#197912).
- Scroll pages use `LargeTitlePage` (`header:` replaces the big title); bottom padding comes from `navClearance(context)`. Tabs share the `Showroom` in `MainShell`; a pushed page brings its own.
- Animations use `Motion.of(context, …)`, which respects Reduce Motion; curves `Motion.out` / `Motion.drawer`.
- Destructive actions confirm with `showAppAlert`; inline errors sit under their field, not in snackbars.
- Empty states sell the next action (`EmptyState`). Failed loads use `ErrorState` with Try again.
- Never show invented data or report success for a write that didn't happen; guests get a Sign in prompt. No prices, sizes or bag: this is a wardrobe, not a shop.
- Words are short and plain, US spelling. Text must keep >= 4.5:1, also over the room picture (`test/showroom_test.dart` checks); new tap targets >= 44pt; fixed heights scale with `MediaQuery.textScalerOf`.
- In widget tests use `pump`, not `pumpAndSettle`: the rain and wind tiles never settle.
