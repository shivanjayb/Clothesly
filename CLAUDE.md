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
| `widgets/ui.dart` | **Component kit**: `Glass`, `Pressable` (focus ring, keyboard, semantics), `AppButton`, `IconCircleButton`, `SurfaceCard`, `SectionHeader`, `InsetSection`, `InsetGroup`, `ChoicePill`/`ChoiceRow`, `ListRow`, `IconTile`, `AppSwitch`, `AppSegmented`, `AppTextField` (`error`, `onChanged`, `focusNode`), `FieldError`, `FormMessage`, `ErrorState`, `LargeTitlePage`, `ContentWidth`, `showAppSheet`, `InitialsAvatar`, `EmptyState`, `SkeletonBox`, `navClearance()` |
| `widgets/foggy_window.dart` | `FoggyWindow` (animated fogged pane, finger wipes) and `WindowWeather.show(condition)`, which sets the weather behind every screen |
| `widgets/scene_painter.dart` | The garden scene behind the glass, painted in code once per `SceneKind` (sharp + fogged) |
| `widgets/hour_timeline.dart` | Play button + hour ruler on Today; stops only on real forecast hours |
| `widgets/bottom_nav.dart` | `NavTab` enum + floating glass tab bar |
| `screens/home_screen.dart` | "Today": advice headline, temperature, hour timeline on the window (error + retry), style chips, outfit row + shuffle, next days |
| `screens/forecast_screen.dart` | Current conditions + hourly glass strip, daily range bars, what-to-wear tips |
| `screens/wardrobe_screen.dart` | Filter chips, clothing grid, add-piece sheet (`showAddPieceSheet`), delete with rollback + Undo, guest prompt |
| `screens/profile_screen.dart` | Account, thermal slider, units, validated city + GPS location, sign in / sign out |
| `screens/signin_screen.dart` | Sign in; exports `AuthHero`, `LegalNote` (reused by create account) |
| `screens/create_account_screen.dart` | Sign up |
| `services/*` | `AuthService`; `DatabaseService` (CRUD, batched seed; writes throw `NotSignedInException` for guests); `WeatherService` (throws `WeatherException`, never fake data); `AIService` (deterministic rule-based picks + honest reasoning); `Catalog` (shared clothing types/styles); `wear_tips.dart` (one advice rule for Today and Forecast) |
| `../shaders/foggy_glass.frag` | Fog, ripples, drops, trails, frost. `kMaxLuma` caps brightness so text stays readable |

Clothing `category` is stored as `"<Type> - <Style>"` (e.g. `Hoodie - Casual`); use `Catalog` for every list of types/styles.
Temperatures arrive in Celsius; display through `formatTemp(c, useCelsius: profile['temp_unit'] != 'Fahrenheit')`.

## UI rules (Foggy Glass)
- Every screen sits on a `FoggyWindow`. Tabs share the one in `MainShell`; a pushed full screen brings its own. Screens that load weather call `WindowWeather.show`.
- Headline facts are set straight on the glass; grouped content goes on `Glass` / `SurfaceCard` panels. No opaque page backgrounds.
- Never hardcode colours, sizes or text styles in screens: use `AppColors`, `Space`, `Radii`, `AppText`.
- Every tappable thing goes through `Pressable` (0.97 scale on touch-down, haptic) or `AppButton`.
- `Glass(blur: true)` only where content or photos pass underneath (tab bar, `IconCircleButton(overPhoto: true)`): the window is already fogged, and blur is expensive.
- Scroll pages use `LargeTitlePage` (`header:` replaces the big title); bottom padding comes from `navClearance(context)`.
- Animations use `Motion.of(context, …)` so Reduce Motion is respected; curves `Motion.out` / `Motion.drawer`.
- Destructive actions confirm with a `CupertinoActionSheet`; inline errors sit under their field, not in snackbars.
- Empty states sell the next action (`EmptyState`), no illustrations. Failed loads use `ErrorState` with Try again.
- Never show invented data or report success for a write that didn't happen; guests get a Sign in prompt.
- Text on the window and glass must keep >= 4.5:1; `test/foggy_glass_test.dart` checks the tokens against `kMaxLuma`; new tap targets >= 44pt; fixed heights scale with `MediaQuery.textScalerOf`.
- Dark theme only. In widget tests use `pump`, not `pumpAndSettle`: the window never settles.
