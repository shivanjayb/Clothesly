# Clothesly — project map

Flutter app (package `shivanjay`) that suggests outfits from the user's wardrobe and local weather.
Backend: Supabase (auth + `profiles`, `clothes` tables). Weather: wttr.in (no key). Geocoding: Nominatim.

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
| `widgets/ui.dart` | **Component kit**: `Glass`, `Pressable` (focus ring, keyboard, semantics), `AppButton` (`ButtonVariant.onLabel` for care labels), `IconCircleButton`, `SurfaceCard`, `SectionHeader`, `InsetSection`, `InsetGroup`, `ChoicePill`/`ChoiceRow`, `ListRow`, `IconTile`, `AppSwitch`, `AppSegmented`, `AppTextField` (`error`, `onChanged`, `focusNode`), `FieldError`, `FormMessage`, `ErrorState`, `LargeTitlePage`, `ContentWidth`, `showAppSheet`, `InitialsAvatar`, `EmptyState`, `SkeletonBox`, `navClearance()` |
| `widgets/clothesline.dart` | **The signature**: `Clothesline` (one card in front, swipe, `lineKey` change re-hangs), `HangingRow` (scrollable line), `HangingWordmark`, and the `Swing` pendulum physics behind them |
| `widgets/garment.dart` | `GarmentCard`, `CareLabel` (cream stitched card), `GarmentTint` (card colour from the photo or the name), `GarmentPicture`, drawings for pieces without a photo |
| `widgets/motion.dart` | `Reveal` (staggered entrance), `RevealWords`, `CountTo` |
| `widgets/weather_tiles.dart` | `WhyTiles` on Today: temperature scale, rain filling a tile, wind |
| `widgets/hour_line.dart` | Forecast's hourly temperatures as a line with the weather hanging from it |
| `widgets/foggy_window.dart` | `FoggyWindow` (animated fogged pane, finger wipes; clears then mists over when the weather changes) and `WindowWeather.show(condition)`, which sets the weather behind every screen |
| `widgets/scene_painter.dart` | The garden scene behind the glass, painted in code once per `SceneKind` (sharp + fogged) |
| `widgets/hour_timeline.dart` | Play button + hour ruler on Today; stops only on real forecast hours |
| `widgets/bottom_nav.dart` | `NavTab` enum + floating glass tab bar |
| `screens/home_screen.dart` | "Today": advice headline, outfit on the clothesline (tap the front card to turn it over), style + "Another outfit", temperature and hour timeline, why this outfit, next days |
| `screens/forecast_screen.dart` | Current conditions, `HourLine`, daily range bars, what-to-wear tips |
| `screens/wardrobe_screen.dart` | One clothesline per type, filter chips, piece sheet (tap a card; remove lives there), add-piece sheet (`showAddPieceSheet`), delete with rollback + Undo, guest prompt |
| `screens/profile_screen.dart` | Account, thermal slider, units, validated city + GPS location, sign in / sign out |
| `screens/signin_screen.dart` | Sign in; exports `AuthHero`, `LegalNote` (reused by create account) |
| `screens/create_account_screen.dart` | Sign up |
| `services/*` | `AuthService`; `DatabaseService` (CRUD, batched seed; writes throw `NotSignedInException` for guests); `WeatherService` (throws `WeatherException`, never fake data); `AIService` (deterministic rule-based picks + honest reasoning); `Catalog` (shared clothing types/styles); `wear_tips.dart` (one advice rule for Today and Forecast) |
| `../shaders/foggy_glass.frag` | Fog, ripples, drops, trails, frost. `kMaxLuma` caps brightness so text stays readable |

Clothing `category` is stored as `"<Type> - <Style>"`, split on `' - '` because `T-shirt` has its own hyphen (e.g. `Hoodie - Casual`); use `Catalog` for every list of types/styles.
Temperatures arrive in Celsius; display through `formatTemp(c, useCelsius: profile['temp_unit'] != 'Fahrenheit')`.

## Android and iOS
- One Flutter codebase, native build for each. Flutter 3.50 or newer; Android minSdk 24; iOS 15. Plugins come through Swift Package Manager, so there is no Podfile.
- `.github/workflows/apps.yml` builds both on every pull request, opens the app on an emulator and a simulator (`integration_test/app_test.dart`, sample data in `sample_backend.dart`) and uploads the APK and screenshots.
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
- Every tappable thing goes through `Pressable` (0.97 scale on touch-down, haptic) or `AppButton`.
- `Glass(blur: true)` only where content or photos pass underneath (tab bar, `IconCircleButton(overPhoto: true)`): the window is already fogged, and blur is expensive.
- Scroll pages use `LargeTitlePage` (`header:` replaces the big title); bottom padding comes from `navClearance(context)`.
- Animations use `Motion.of(context, …)` so Reduce Motion is respected; curves `Motion.out` / `Motion.drawer`.
- Destructive actions confirm with a `CupertinoActionSheet`; inline errors sit under their field, not in snackbars.
- Empty states sell the next action (`EmptyState`, or a `CareLabel` note on Today's line). Failed loads use `ErrorState` with Try again.
- Never show invented data or report success for a write that didn't happen; guests get a Sign in prompt.
- Text on the window and glass must keep >= 4.5:1; `test/foggy_glass_test.dart` checks the tokens against `kMaxLuma`; new tap targets >= 44pt; fixed heights scale with `MediaQuery.textScalerOf`.
- Dark theme only. In widget tests use `pump`, not `pumpAndSettle`: the window never settles.
