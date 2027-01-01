# Clothesly: project map

Flutter app (package `shivanjay`) that shows the weather where someone is, then what to wear and what to skip, from their own wardrobe or a collection of looks, on a 3D model shaped like them. Occasion, tradition, coloring and what they told us count too. It works offline and without an account.
Backend: Supabase (auth, `profiles`, `clothes`, `saved_looks`, a private bucket for photos of clothes, and the read-only `catalog_garments`, `catalog_outfits`, `catalog_version`; schema in `supabase/migrations`). Weather: wttr.in (no key). Air quality: Open-Meteo (no key, free for non-commercial use only, credit shown). Geocoding: Nominatim.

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
| `widgets/ui.dart` | **Component kit**: `Panel`, `SurfaceCard`, `Heading`, `Pressable` (focus ring, keyboard, semantics), `AppButton`, `IconCircleButton`, `HintPill`, `PageDots`, `SectionHeader`, `InsetSection`/`InsetGroup`, `ChoiceRow`, `ChoicePill` (with `dot:` for a color), `ColourDot`, `ListRow`, `IconTile`, `AppSwitch`, `AppTextField`, `FieldError`, `FormMessage`, `ErrorState`, `EmptyState`, `SkeletonBox`, `LargeTitlePage`, `ContentWidth`, `showAppSheet`, `navClearance()` |
| `widgets/controls.dart` | `PillSelector` (equal choices, tap or slide; behind the tab bar and `AppSegmented`), `AppSlider`, `showAppAlert` + `AlertAction` |
| `widgets/showroom.dart` | `Showroom` (plain wall behind every page), `RoomStage` (picture of the room at the top of one), `WindowWeather.show(condition)` for the daylight in it |
| `widgets/garment3d.dart` | **The 3D clothes**: `GarmentModel.of(name, type)`, `GarmentView` (a piece on its hanger in its own color), `DressedModel` (the outfit on the woman, man or neutral model, bent to `BodyModel.current` or to `who:`), `TurnController` (drag, fling, turn to a side), `Turnable` (wrap a model someone can turn: a screen reader hears what it shows and which side, and can turn it) |
| `widgets/rail.dart` | **The signature**: `Rail` (one piece in front, swipe; a new `lineKey` rolls in new pieces), `RailRow` (scrollable rail), `HangingWordmark`, `Swing` pendulum physics |
| `widgets/garment.dart` | `GarmentTint` (color from the name, shaded by the person's own cut-out when that fits, or from the photo), `GarmentPicture`, `GarmentCard` (white card), drawings for pieces without a photo or model |
| `widgets/body_figures.dart` | `BodyShapePicker`: five plain figures to choose from |
| `widgets/google_button.dart` | `GoogleButton`: "Continue with Google", on sign in and sign up. Works once it is switched on in Supabase (`docs/release.md`); the way back into the app is `signInCallback` |
| `widgets/motion.dart` | `Reveal` (staggered entrance), `RevealWords`, `CountTo`, `WhileSeen` (tells what moves whether it is on the screen) |
| `widgets/keeps_up.dart` | `KeepsUp`: Today and Forecast load again when the app comes back or the next three hours begin |
| `widgets/weather_tiles.dart` | `WhyTiles` on Today: temperature scale, rain filling a tile, wind, humidity, UV, air quality |
| `widgets/photo_picker.dart` | The only way to the camera or library: `pickPhoto` (pass `use:`, so a photo survives Android closing the app), `photosToScan` for many, `lostPhotos` |
| `widgets/sync_line.dart` | `SyncLine` (what is only on this phone, Try again, Discard) and `SavedForecastLine` |
| `widgets/style_card.dart`, `links.dart` | Someone's palette and fits; `TextLink` and `CreditLink` (photo and data credits) |
| `widgets/reminder_card.dart`, `broken.dart` | The morning reminder in Profile; `BrokenPart` (instead of Flutter's grey box in a release) and `BrokenStart` (the app could not open) |
| `widgets/hour_line.dart`, `hour_timeline.dart` | Forecast's hours as a line; Today's play button + hour ruler, which stops only on real forecast hours |
| `widgets/bottom_nav.dart` | `NavTab` enum + floating tab bar |
| `screens/signin_screen.dart`, `create_account_screen.dart` | Sign in (exports `AuthHero`, `LegalNote`, and `goToApp`, which decides who gets the questions) and sign up |
| `screens/about_you_screen.dart` | The questions after signing in, one to a page, all skippable; Profile opens single pages with `only:`. The two rows below are the last two of the eight |
| `screens/style_setup_screen.dart` | Face photo, body photo, then the reading, every part of which can be changed |
| `screens/your_model_screen.dart` | "Your model": figure, body shape, build, skin and hair with a live turning preview. Also from Profile and from the model on Today |
| `screens/home_screen.dart` | "Today": weather and the outfit on the model, hours, headline, occasions, My clothes / Ideas (own clothes first as soon as they make a whole outfit, `RecommendationResult.whole`, decided again on each load until the person picks), "Another outfit", save the look, its pieces on a `Rail`, "More looks to try", what to skip, why, next days. On a phone on its side the model stands beside the top row |
| `screens/ideas_screen.dart` | "Looks to try": the outfit collection by occasion, weather and place, and a sheet to turn a look, save it or say "I own this". `LookPicture` shows any look: on the model, or piece by piece when the model can't wear all of it |
| `screens/forecast_screen.dart` | Now, `HourLine`, daily range bars, what-to-wear tips |
| `screens/wardrobe_screen.dart` | A wall for each type, saved looks (also with an empty wardrobe), filter chips with Favorites, cards, sync line; the + (Scan with photos / Add one by hand); `showAddPieceSheet` |
| `screens/scan_screen.dart` | Photograph many clothes, check each piece found, add them together. `openScan`, `scansWaiting` |
| `screens/lost_photo.dart` | `bringBackPhoto`: Android may close the app while the camera is open; the next start goes back to what the photo was for |
| `screens/rail_screen.dart` | Everything of one type on a `Rail` |
| `screens/piece_screen.dart` | One piece to turn round, what goes with it, the one sheet to add or edit (`showPieceSheet`), and `Closet`: the clothes Wardrobe, a rail and a piece share (hearts, delete with rollback + Undo) |
| `screens/looks_screen.dart` | Saved looks: open, turn, delete |
| `screens/profile_screen.dart` | About you, colors and fits, your model, thermal slider, units, validated city + GPS location, morning reminder, privacy policy, licenses, sign in / out, delete account, or for a guest delete everything on this phone |
| `services/database_service.dart`, `sync.dart`, `local_store.dart` | `DatabaseService`: clothes, favorites, `SavedLook`, answers, the model, batched seed. `Sync`: per account, the last copy from the server plus an ordered queue of changes. `LocalStore`: the documents and files under it |
| `services/auth_service.dart`, `weather_service.dart`, `location_service.dart`, `reminder.dart` | `AuthService`; `WeatherService` (throws `WeatherException`, never fake data; offline it gives the last forecast with `savedAt`, which must be shown); `LocationService`; `Reminder` (native code of our own over `clothesly/reminder`, no package) |
| `services/stylist.dart`, `outfit_catalog.dart` | `Stylist` (Ideas and Looks to try: picks from the collection, never from the wardrobe); `OutfitCatalog` (the collection) and `RecentLooks` (looks shown lately, on this phone only, cleared when someone leaves) |
| `services/ai_service.dart` | My clothes: rule-based, the same all day until "Another outfit", honest reasoning. Names the one piece that would complete the most outfits, only when true |
| `services/*_rules.dart`, `color_harmony.dart`, `traditions.dart`, `wear_tips.dart` | `style_rules` (palettes and fits), `about_rules` (what age, job, height and build change), `avoid_rules` (what to skip); dress of the background someone names, then of the region, then the country (`forFolkDays`: there wedding guests see a modern look first); one advice rule for Today and Forecast |
| `services/style_profile.dart`, `body_model.dart`, `photo_analysis.dart` | `AboutYou`, `StyleProfile`; `BodyModel` (whom the 3D model looks like; every screen follows `BodyModel.current`), `Figure`, `Hair`, `Proportions` and `Bend`; `PhotoAnalysis` (face and body photos) |
| `services/garment_reader*.dart`, `garment_kinds.dart` | Clothes in photos: `GarmentReader` (contract), `_phone` (Android), `_find` (`GarmentFinder`, every rule), `_queue` (`ScanQueue`: photos and pieces waiting, on the phone under `scan/`), and the kinds it can tell apart |
| `services/*` (the rest) | `Catalog` (shared clothing types/styles and `Occasion`); `OutfitPhotos` (library photos); `OwnPhotos` (their own); `sample_wardrobe.dart`; `TryOn` (switched off) |
| `../docs/` | The public site (GitHub Pages): privacy policy and account deletion, which both stores link to. `docs/release.md` says how to release, and what only the owner can do |
| `../store/play/`, `../tool/store/` | The Google Play page: texts, answers, data safety form, pictures. `node tool/store/pictures.mjs` makes the pictures again from the real app on sample data; `app.dart` is the app as it photographs it, and `scan/` holds what the Android reader found in five library photos |
| `../tool/catalog/`, `../tool/garments/` | How the outfit collection is written, and how the models that find clothes in photos are built |
| `../tool/showroom/`, `../assets/showroom/` | How the 3D clothes and the room are made, and the packed result |

Clothing `category` is stored as `"<Type> - <Style>"`, split on `' - '` because `T-shirt` has its own hyphen (e.g. `Hoodie - Casual`); use `Catalog` for every list of types/styles.
Temperatures arrive in Celsius; display through `formatTemp(c, useCelsius: profile['temp_unit'] != 'Fahrenheit')`.

## Offline and sync
- Read and write clothes, looks and the profile only through `DatabaseService`. A read gives the phone's copy at once (`fresh: true` waits for the account). A write shows at once, is stored on the phone, then sent in order when online.
- Ids are made on the phone, so a repeated insert can't duplicate. Per field the latest edit wins; deleting wins over editing. Each setting of the 3D model (`profiles.model`) counts as its own field: save through `DatabaseService.saveModel` or `saveStyle`, which tell `Sync` what changed.
- The server gives at most 1,000 rows, so whole tables are read only through `Sync._all`, in pages that start after the last id; a half-read counts as no read. An answer counts only while the same person is signed in (`Sync._stillThem`): without a session the database answers as if there were no rows.
- A guest's copy goes once the account's list on the phone has everything, unless that list was deleted meanwhile (`Sync.isForgotten`).
- `test/two_phones_test.dart` plays 60 random bad days on two phones and two accounts. `SEED=17` plays one and prints it, `SEEDS=1500 FROM=2000` plays more: run a larger batch after any change to `sync.dart`. `test/damaged_files_test.dart` damages every file on the phone.
- `DatabaseService.browse()` remembers that someone chose to browse as a guest.
- `WeatherData.today` is the date and time in that city; never use `DateTime.now()` for a forecast's day.
- A change the account refuses never blocks the queue or disappears: `SyncLine` shows it with Try again and Discard.
- Guests keep a full wardrobe, looks and answers on the phone, and these move into the account on sign-in. Ask for sign-in only where an account is needed.
- Signing out warns about unsent changes and an unfinished scan, then clears that account from the phone. Anything new kept on the phone outside `Sync` must be cleared in `AuthService._forgetTraces` (sign out, account deletion, "Delete everything on this phone"); `test/leaving_test.dart` lists what is. Nothing of one account may be shown to another.
- A saved forecast always says when it is from.
- The app must run on a database without the newest migration. For `model` and `edited_at`, `sync.dart` says how.
- Tests start with an empty phone in memory (`test/flutter_test_config.dart`); `test/fake_account.dart` is the account's side, with the rules of the migrations.

## What people tell us, and photos of people
- Age (kept as a birth year), gender, ethnicity, job, height, weight and body shape are optional, used only to suggest clothes, and can be changed in Profile. Never comment on a number or a body. The outfit logic is rules, so the app never calls it AI.
- Face and body photos are read on the phone, held in memory only, and never uploaded, saved or logged. What is stored is words (`face_shape`, `skin_depth`, `undertone`, `body_shape`, `wears`) and `model`: figure, build, hair, a skin color as `#rrggbb` and three proportions (shoulders, waist, hips next to the plain model's). Save it with `DatabaseService.saveModel`.
- Dart decodes the photo and calls the `clothesly/photo_analysis` channel: `PhotoAnalysis.kt` (ML Kit) and `PhotoPoints.swift` (Apple Vision, called by `PhotoAnalysis.swift`) return points, and Dart turns them into a reading. Keep the rules in Dart so both phones agree.
- On the iPhone simulator Vision's face points are noise and it reads no bodies. `PhotoPoints` looks twice and refuses a face when the looks differ. CI checks the real points by running `PhotoPoints.swift` on a Mac (`.github/scripts/photos`).
- ML Kit sends Google its own usage statistics, never the photo. Say so in the store privacy forms.
- Trying clothes on your own photo is switched off: `kTryOnActive` stays false until the privacy policy says where such a photo goes.
- What to suggest: `wears` in their style, else their gender, else the figure they picked for their model (`AboutYou.wears`). A `wears` that only followed the old gender or figure follows the new one.
- Readings are estimates: always let the person change them, and say only what suits.
- `image_picker` opens the system camera, so Android needs no camera permission. iOS has its usage strings.

## Photos of clothes
- `assets/photos.json` is a hand-picked list of links to free-licence Unsplash photos, each with its photographer and page. Nothing is downloaded into the app, and the credit is shown wherever the photo is.
- A piece is only shown with a photo of that garment in that color (`colour`, a name from `styleColors`); otherwise its card shows the 3D model, or a drawing when there is none. Look at a photo before adding it, and never scrape an image search.
- To change source, implement `OutfitPhotos`.
- People's own photos go through `OwnPhotos`: shrunk to 900 px (roughly 50 to 150 KB, no location or camera details) and kept on the phone first, then uploaded to the private `clothes` storage bucket under `<user id>/`. A guest's stay on the phone. `image_url` holds that path; anything starting with `http` is a library link. Load pictures through `OwnPhotos.source`, because private files need the signed-in person's token.
- Files never change once saved. Replacing a photo saves a new file and deletes the old one; removing a piece deletes its file only once Undo is gone.

## Finding clothes in photos
- `GarmentFinder` decides everything in Dart; `GarmentModels.kt` (channel `clothesly/garments`) only runs the four models in `android/app/src/main/assets/garments`. Android only: on iPhone and web `supported` is false, and people say what each photo shows.
- `tool/garments/build.py` builds the models. The words in `garmentKinds` and then `garmentColours` are built into `kind.tflite` in their order, so rebuild it after changing `looksLike` or adding, removing or moving a line in either. `tool/garments/SOURCES.md` has the sources, licenses and accuracy; measure again after changing a rule.
- `coloursLike` names a color from two opinions: how cloth of each color looks in photos (`garmentColours`, measured with `tool/garments/colors.py`) and the marks of `kind.tflite`. Colors nearly as close come along in `FoundPiece.maybe`; the scan offers them as one tap and counts them toward asking. `tool/garments/colors.json` holds the names people would accept for 521 photos: tune on `tune`, measure `held` only once, at the end.
- A scanned piece gets its lasting id when it is found and keeps it in the wardrobe, so it can't be added twice.
- `.tflite` files must stay uncompressed (`noCompress`).
- `GarmentModels.kt` keeps at most two models loaded (all four take about 190 MB) and closes them 20 seconds after the last photo and when the screen is destroyed.
- `assets/licences/garments.txt` holds the notices of the models and of LiteRT's own parts, shown under Profile, Licenses, with the font's. A new bundled model, font or native library with a license needs its text there or in `main.dart`.
- Under 0.8 sureness the app asks the person to check. Never hide that, and never call it AI.
- Photos are read on the phone. Only the picture of a piece someone adds is saved; when a piece is added by hand (always, on iPhone), that picture is the whole photo, made smaller. Scans waiting on the phone go on sign-out, account deletion and a guest's Delete everything on this phone.

## The outfit collection
- Everything Ideas and Looks to try suggest comes from `tool/catalog` (its README says how to change it). Never edit `assets/catalog.json` or the rows in a migration by hand.
- Once the first catalog migration is applied, leave that file alone: raise `VERSION` and send later data as a new migration.
- Phones ask for `catalog_version` at most once a day, fetch the rest only when it is newer, check it, and use it from the next start. Without the tables or a connection the bundled copy is used.
- `test/taste_test.dart` holds what Ideas, traditional dress and My clothes suggest against the rules in `test/taste.dart`, which are written apart from the app's: don't import the app's rules there. `TASTE=all TASTE_OUT=/some/file flutter test test/taste_test.dart` runs every day, plan and person (about 5 minutes) and writes out each outfit. `test/about_you_test.dart` holds own clothes against the words of `wearTip`: when you change a headline, change what it asks for there and in `AIService` too.
- `near` in `build.py` compares a look only with looks for the same air and leaves big coats out; otherwise frost and heat run out of looks.
- No brands, no scraped data. Describe a tradition accurately and with respect; a new place also needs a line in `traditions.dart`.

## The 3D clothes
- Our own models, made in Blender from `tool/showroom` (`pip install bpy pillow scipy scikit-image`). `garments.py` cuts, sews and hangs each piece and renders 24 steps of a turn in light grey; `worn.py --figure woman|man|neutral` a model (MakeHuman, CC0), its hair and each layer on it; `room.py` the wall and floor. Render with `--out` outside the project; full renders are slow, so try `--only 0 --scale .3` first.
- `python pack.py CLOTHES MODEL ../../assets/showroom` packs those two folders of renders: a `.bin` of WebP pictures per kind (worn: `on_` neutral, `w_` woman, `m_` man) and `showroom.json`, which says where each picture is and goes. It writes that list anew, leaving out any kind without all 24 steps, so keep every render.
- To add or change a kind, name it after the folder (`python pack.py CLOTHES MODEL ../../assets/showroom boot w_boot`): only those are packed and every other file stays as it is.
- A step has `cloth` (dyed by the app in the piece's color), `hard` (hanger, buttons, zips: keeps its color) and `shadow` (hanging pieces and the model). A body's `cloth` is its skin and its `hard` the plain base layer.
- A new kind needs an entry in `PIECES`, a value in `GarmentModel` and words in `GarmentModel.of`; to be worn, also `WORN` and `DressedModel`, rendered for all three figures. A jacket that ends at the hips also needs its hem in `HEMS` (`pack.py`) and its closed part in `DressedModel._closed`, or the top under it sticks out; a coat or blazer needs its cuffs in `LONG` for the same reason. On the rail there is one skirt, plain and flared; `_otherSkirt` in `garment3d.dart` lists the words of skirts that keep their picture. Robes to the ankles (thobe, kaftan, agbada) aren't worn on the model, because the kurta ends at the knee. `of` returns null when no model is like the piece, and its picture hangs on a white card instead. Never show a model of something else.
- Shoes on the model: `sneaker`, `sandal`, `flat` (ballet flats, juttis), `loafer` (all leather shoes), `pump`, `boot` (all ankle boots) and `tallboot` (knee-high, riding, rain); `_shoes` in `garment3d.dart` says which name is which. All seven have a shelf model (`shelf_shoes` in `worn.py`), but `_shelved` is stricter: a shoe that isn't like the model keeps its picture. `trousers` are cut to open over a sneaker; with any other shoe, or none, the app draws `slacks`, which end above it. In a pump `arch` (bent feet, dyed as skin) replaces the body's feet; in boots the body ends inside the shaft. The app lifts the model by `_heel`, which must equal `DROP` in `worn.py` for each kind.
- `shirt.bin`, `polo.bin` and `kurta.bin` were mended after packing (pinholes in the shoulders). Packing them again brings the holes back, so look at their shoulders afterwards.
- `outlines` in `showroom.json` says how wide and deep each figure is at every height. `Bend` makes one curve from it for the body and all its clothes, so never bend a layer by itself.
- Bent pictures are drawn with `drawVertices`, where Impeller ignores a paint's color filter: dye through the vertex colors, and check drawing changes with `flutter test --enable-impeller` too.
- The model's pictures are decoded at a size that fits the screen and drawn with `FilterQuality.low`: mipmaps left thin lines round the clothes on OpenGL. `DressedModel` keeps the last whole outfit until the next one's pictures are loaded.
- The model shows what a piece is and its color, not the exact fit.
- The color of a piece is the one in its name. When its photo is the person's own cut-out and fits that name, `GarmentTint` shades it as in the photo; a name far from the photo wins, because the person may have put it right. The result is never stronger than both the photo and the swatch, or dark jeans turn bright blue.

## Android and iOS
- App ID `io.github.shivanjayb.clothesly` on both, permanent once released. Store signing comes from `android/key.properties`, which is never committed; without it the test key signs.
- The app asks for the approximate location only. Precise location is in the debug manifest, for the emulator's GPS; don't add it to the main one, or Google Play wants a declaration.
- On Android nothing is backed up or moved to a new phone, and only https works. `test/android_test.dart` keeps it so.
- The reminder uses an inexact alarm, never an exact-alarm permission, and its text never mentions the weather, because nothing was fetched. Signing out, deleting the account or deleting everything on the phone turns it off.
- New data collected or a new service called: update `docs/privacy.html`, `ios/Runner/PrivacyInfo.xcprivacy` and `store/play/data-safety.md` in the same change.
- Accounts are deleted by `AuthService.deleteAccount`: photos first, then `delete_my_account()` in the database, which refuses while photos are left.
- One Flutter codebase, native build for each. Flutter 3.50 or newer; Android minSdk 24; iOS 15. Plugins come through Swift Package Manager, so there is no Podfile.
- `.github/workflows/apps.yml` builds both on every pull request, opens the app on an emulator and a simulator (`integration_test/app_test.dart`, sample data in `sample_backend.dart`) and uploads the APK and screenshots. `.github/scripts/check_android.py BUNDLE APK` checks 16 KB pages, the target SDK, the permissions, that the code is under 10 MB, and that shrinking left every class that is found by name.
- Before the device test, `.github/scripts/release_check.py` opens the release APK on the emulator as a guest, from outside, and reads clothes, a face and a body. It finds things by the words a screen reader hears: when you change the words of a tab, a page's heading, the guest link, the sample wardrobe or the reminder, change them there too. `test/release_words_test.dart` walks the app with the same words, so a changed word fails there first. `pictures.py` prints small copies of the screenshots into the log.
- Never run `flutter test`, `analyze` or `pub get` in the project while Gradle builds it: they rewrite `GeneratedPluginRegistrant.java` and the build fails.
- Release builds are shrunk by R8, because Google Play wants less than 10 MB of code (DEX) from February 15, 2027. Nothing is renamed or optimized, and everything found by name (ML Kit's registrars, JNI, WorkManager) is kept whole in `android/app/proguard-rules.pro`. A new plugin or native library needs its package there and in `WHOLE` in `check_android.py`. The device test is a debug build and would not notice a lost class; `release_check.py` would. `isShrinkResources` stays false.
- The device test also runs the native photo reading on two library photos and, on Android, every clothes model and two clothes photos. For iOS the face and body check runs on a Mac.
- Native code called from Dart catches `Throwable`, not `Exception`: too little memory is an Error, and Flutter lets that close the app. `android/app/src/test` runs on a pretend phone: `./gradlew :app:testDebugUnitTest`.
- System bars: use `AppTheme.systemBars`, never `SystemUiOverlayStyle.dark` (it paints Android's navigation bar black).
- The app is always light, also on a phone in dark mode. Launch screens, `@color/canvas`, `web/` and `docs/style.css` match `AppColors.canvas`. `tool/icon.js` draws every icon; change it there and re-run.
- A new permission needs its line in both `AndroidManifest.xml` and `Info.plist` (iOS refuses without a usage string), and in the list in `check_android.py`.
- `android.hardware.location` is marked as not required, or Google Play hides the app from devices without it.
- Pages that replace everything go through `replaceAll` in `main.dart`, with a name, so Android can open the app again where it was. A test that signs in, signs out or browses as a guest needs `onGenerateRoute: namedPage` on its `MaterialApp`.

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
- Never show invented data or report success for a write that didn't happen. Say when something is only on this phone. No prices, sizes or bag: this is a wardrobe, not a shop.
- Words are short and plain, US spelling. Text must keep >= 4.5:1, also over the room picture (`test/showroom_test.dart` checks); new tap targets take touches in 48pt, even when drawn at 44 (only the clothes beside the model on Today are 44; a round button at the edge of a page passes `within:` to `IconCircleButton`, so the 44 drawn stays in line); fixed heights scale with `MediaQuery.textScalerOf`.
- Orange words never go on the room picture: in rain they are under 4.5:1.
- A grid of picture cards is `PictureCards` (`piece_screen.dart`): one to a row with large text. Never put a `SliverLayoutBuilder` around a grid, because it builds every card again with each step of a scroll.
- What moves all the time (wind, rain, a pulse) goes in `WhileSeen`, so it rests while it is off the screen.
- `AppTextField` scrolls clear of the keyboard; `showAppSheet` already stands on the keyboard and removes the view insets below it. The sheet to add or edit a piece asks before something typed is thrown away: a sheet that may refuse to close passes `asks: true`, because Flutter closes a pulled sheet without asking its PopScope.
- In widget tests use `pump`, not `pumpAndSettle`: the rain and wind tiles never settle. Load `OutfitCatalog`, `RecentLooks` and `PhotoLibrary` in `setUpAll`.
- `test/fits_test.dart` opens every tab on small, large and sideways screens. An overlap throws nothing, so check positions as `outfitClearOfHours` does.
- `test/everyone_test.dart` walks every page and sheet for screen readers, 200% text, tap targets and contrast: add a new page or sheet to its `_places`. `test/quick_test.dart` keeps a wardrobe of 300 pieces quick. Both use the sample account in `test/whole_app.dart`.
