# AGENTS.md — Australian Phone Towers (aus_phone_towers_iphone)

Guidance for any AI agent or developer working in this repository. These rules apply ONLY to this
iPhone/Flutter repository. The Android project (`aus_phone_towers_java`) has its own separate
`AGENTS.md` and should not share these. The cross-platform UI overhaul roadmap (including this
app's F-track and the web-adaptivity requirements) lives in that repo at
`docs/ui-overhaul-plan.md`; the corresponding beads epic here is `aptios-uh4`.

## F-track parity audit (2026-09-15, bead aptios-uh4)
Commit `876fe42` ported Android's F0-F6 UI overhaul phases to this app in one pass. This note
records a follow-up audit against three Android UI PRs opened the same day this app's remainder
work started (java#98 Settings screen, java#101 search Clear/case-insensitive recents, java#107
touch targets/decorative semantics/reduce motion) and what changed here as a result:
- **java#98 (Settings screen)**: Android moved Settings from a bottom sheet to a real
  `PreferenceFragmentCompat` screen; no preference *label* changed (checked the PR's `strings.xml`
  diff). This app's Settings sheet (`ui/widgets/layers_settings_sheets.dart`) is unaffected —
  it's still a sheet on this platform, deliberately (iOS/web have no `PreferenceFragmentCompat`
  equivalent), and no wording needs to follow.
- **java#101 (search Clear + case-insensitive recents)**: ported. `helpers/recent_searches.dart`
  mirrors Android's `utilities/RecentSearches` (`withQuery`/`cleared`/`excluding`, case-insensitive
  de-dup, 10-entry cap); the search sheet gained a "Clear" link next to "RECENT SEARCHES".
- **java#107 (48dp touch targets, decorative-view semantics, reduce motion)**: ported the parts
  that apply to this platform — 48dp minimum touch targets on the Legend chip, the Filters
  sheet's Advanced expander, and the site sheet's Directions/ACMA buttons; `ExcludeSemantics` on
  every sheet's decorative drag handle and the legend's colour swatches (this app's `Container`
  widgets carry no semantics node by default unless something adds one, so most of these are
  defensive/documenting rather than fixing a live screen-reader regression — unlike Android's
  `View`, which is semantics-visible by default); and a reduce-motion check
  (`helpers/camera_motion.dart`, gated on `MediaQuery.disableAnimations`) on the search-result
  camera move, which now actually animates (`animateCamera`) instead of always jumping
  (`moveCamera`) as it silently did before this audit.
- **Not ported (deliberately out of scope for this bead)**: the Android compass (java#105) and
  Lock Map/Polygon Precision (java#106, a *reverse* port — Android copying a feature this app
  already had) are follow-ups, not F-track parity gaps.
- **Known gap, since closed**: `docs/user-guide.html` never got the F6 "Search that answers"
  bullet that `docs/USER_GUIDE.md` had carried since `876fe42` — the two docs were already out of
  sync before this audit. Resolved 2026-09-20 (beads `aptios-8m1` / `aptios-n9m`): the HTML guide
  was rewritten for the F0-F6 UI in the Android guide's style, became the in-app guide, and the
  Markdown copy was deleted so there is nothing left to drift.

## Project basics
- Flutter app (Dart), targeting iOS (primary) and Android (secondary). Package: `phonetowers`.
- State management: `provider` (`ChangeNotifier` singletons — `SiteHelper`, `PurchaseHelper`,
  `SearchHelper`, `MapHelper`, `PolygonHelper` — wired up via `ChangeNotifierProvider` in
  `lib/main.dart` and read via `Provider.of<T>(context, ...)`), plus plain `StatefulWidget`/
  `setState` for local widget-only state. No Riverpod/Bloc — don't introduce a second
  state-management approach without discussing it first.
- Networking: `dio` for HTTP, REST API at `https://api.bitbot.com.au/api`.
- Maps: `google_maps_flutter`.
- Logging: `logger` package.
- Dependencies in `pubspec.yaml`. Run `flutter pub get` after pulling.

## Build commands
- Install dependencies: `flutter pub get`
- Run app: `flutter run`
- Run unit tests: `flutter test`
- Run a specific test: `flutter test test/pathloss/`
- Static analysis: `flutter analyze`
- Build iOS: `flutter build ios`
- Build Android APK: `flutter build apk`
- Clean: `flutter clean`
- Integration tests: `flutter drive --driver=test_driver/integration_test.dart --target=integration_test/better_test.dart`

## Flutter SDK
- The Flutter SDK is in the user's home folder on both development machines: `C:/Users/Brad/flutter`
  or `C:/Users/micro/flutter` (run `bin/flutter` in it). Dart is bundled under `bin/cache/dart-sdk`.
  On another machine, use wherever the SDK is installed.

## Android toolchain (AGP 9, bead aptios-zmk, 2026-11-13)
- **The versions follow the app template of the Flutter version `codemagic.yaml` pins** (3.50.0):
  AGP 9.3.1 and Kotlin Gradle plugin 2.4.20 in `android/settings.gradle`, Gradle 9.5.0 in
  `android/gradle/wrapper/gradle-wrapper.properties`. `android/build.gradle` holds the SDK levels:
  compileSdk 37 (raised for permission_handler_android 14, since removed; Flutter warns when a
  plugin's compileSdk is above the app's), targetSdk 36, minSdk 24.
- **Why not newer.** Flutter 3.50's `packages/flutter_tools/lib/src/android/gradle_utils.dart`
  names AGP 9.4, Gradle 9.5.0 and Kotlin 2.4.20 as the newest it knows and supports. Its
  `packages/flutter_tools/gradle/src/main/kotlin/DependencyVersionChecker.kt` fails the build
  below Gradle 9.3.1, AGP 9.1.1 or Kotlin 2.4.10, and warns below 9.5.0, 9.3.1 and 2.4.20. The
  native Java app runs AGP 9.5 on Gradle 9.8.2; that is no reason to take this app past what
  Flutter supports. When `codemagic.yaml` moves to a new Flutter, read both files at that tag and
  move `android/` to match in the same change.
- **Do not reintroduce `ext.kotlin_version` in `android/build.gradle`.** Flutter's
  `VersionFetcher.getKGPVersion` reads a `kotlin_version` project property before it looks at the
  applied Kotlin plugin, so a stale value there (it said `2.3.0`) is what the version check sees.
- **AGP built-in Kotlin is on (`android.builtInKotlin=true`, bead aptios-8mo, 2026-11-14);
  `android.newDsl=false` stays** until Flutter's template turns it on. Flutter 3.50's own template
  still writes `builtInKotlin=false`. Nothing applies the Kotlin Gradle plugin: not
  `android/app/build.gradle` (its top-level `kotlin { jvmToolchain(21) }` is the built-in form),
  and not any plugin. `settings.gradle` still declares `org.jetbrains.kotlin.android` 2.4.20
  `apply false`, only so AGP compiles with that Kotlin rather than the older one it depends on.
- **`in_app_review` is vendored** under `packages/in_app_review` (2.0.12, the latest release),
  because upstream still applies `kotlin-android` and `kotlinOptions`, which AGP rejects with
  built-in Kotlin on (britannio/in_app_review#190; PRs #188 and #191 open on 2026-11-14). The
  only change is its `android/build.gradle`; `packages/in_app_review/VENDORED.md` says what and
  how to go back to the hosted package once a fixed release is out. `packages/**` is excluded
  from `flutter analyze`. Every other plugin either checks `android.builtInKotlin` or leaves
  Kotlin to the build; Flutter's KGP warning matches on build-script text, so it may still list
  `firebase_core`, whose `apply plugin: 'kotlin-android'` sits behind that check and never runs.
- **Gradle runs on Java 21.** AGP 9.3's lint calls `List.removeLast()`, a Java 21 method. On
  Codemagic's default Java 17, build 168 (the first 1.16.5) failed in the plugins'
  `lintVitalAnalyzeRelease` tasks with `NoSuchMethodError` (stack frames `Thread.java:840` are
  Java 17's). The local build had passed because Flutter here uses Android Studio's JBR, which is
  21. `codemagic.yaml` sets `java: 21` and runs `flutter config --jdk-dir="$JAVA_HOME"` before the
  bundle. This is the JDK that runs Gradle; the app's `jvmToolchain(21)` only sets the compiler.
- **Reproducing a Codemagic Android build locally.** `C:/Users/Brad/flutter` is a July 2026
  master build, not the pinned stable; use a checkout of the pinned tag. Put it at a short path:
  under the session scratchpad, Windows' 260-character path limit left files out of the checkout
  and broke `flutter analyze`. A release bundle needs `android/key.properties` (git-ignored);
  without it `signReleaseBundle` fails with a bare `NullPointerException`. A throwaway keystore
  is enough to prove the bundle builds.

## Reproducible builds and the web deploy (beads aptios-84p, aptios-rk2, 2026-11-14)
- **Flutter is pinned** in `codemagic.yaml` (see "Android toolchain"). **Xcode is deliberately
  `latest`**: App Store Connect only accepts recent SDKs, and Codemagic moves `latest` to a new
  major Xcode on an announced date. Pin it there only while a new Xcode breaks the build.
- **`ios/Podfile.lock` is not committed yet.** Nobody here has a Mac, so it has to come from a
  Codemagic build: every build now keeps `ios/Podfile.lock` as an artifact. After the next
  release, download it from that build, commit it, and set `cocoapods:` in `codemagic.yaml` to the
  version on its last line. From then on `pod install` uses the committed versions, so a plugin
  upgrade that needs a newer native pod fails the iOS build with "could not find compatible
  versions": delete `ios/Podfile.lock` in that change, let the release build resolve afresh, and
  commit the new lock from its artifacts.
- **Material comes from `package:material_ui`**, not `package:flutter/material.dart` (deprecated
  in Flutter 3.50; aptios-2sh). Import `package:material_ui/material_ui.dart` in new files. It is
  a separate copy of the library: a dependency that renders SDK Material widgets or reads the SDK
  `Theme` would need `MaterialUiCompatibilityBridge` in `MaterialApp.builder`. None does today
  (checked over every hosted dependency on 2026-11-14); re-check when adding a UI package.
- **Website caching.** Nothing Flutter writes to `build/web` is content-hashed (main.dart.js,
  `assets/*`, icons, even `canvaskit/`), and since Flutter 3.50 `flutter_service_worker.js` only
  unregisters itself, so the browser's HTTP cache is the only cache. The Codemagic deploy uploads
  every file with `Cache-Control: no-cache` (revalidate by ETag, a 304 when unchanged). Do not
  bring back a long max-age or `immutable` for any path that keeps its name between builds:
  from 1.14.5 to 1.16.5 `assets/*` went out `immutable` for a year, so a returning visitor could
  pair a new main.dart.js with an old path-loss table or icon font. Browsers that cached assets
  in that window keep them until evicted (bead aptios-pkv).
- **What Cloudflare does with those headers** (measured 2026-11-14). Cloudflare's edge also held 17
  of those files under the old year-long header until the owner purged them on 2026-11-14. It now
  revalidates every file with S3 (`cf-cache-status: REVALIDATED`), so it cannot serve old copies
  again. Browsers get `no-cache` for `.html`, `.js` and `.json`, but `max-age=14400` for images and
  fonts, because the zone's 4-hour Browser Cache TTL overrides the origin for those types (the S3
  objects themselves say `no-cache`). After a release a browser can keep a pin icon or the icon
  font for up to 4 hours. Changing that is a Cloudflare setting, so it is the owner's call.
- **Crashlytics has no web implementation.** Every `FirebaseCrashlytics` call must be skipped on
  web (`kIsWeb`); on web, print with `debugPrint` instead (`logger` is silent in release builds).
  Until 1.16.6, `AnalyticsHelper.log` called it on web. The failure reached the zone handler,
  whose `recordError` then threw a pigeon `channel-error`, and the website's console showed
  only an `Uncaught Error` at every start.

## Path loss module (lib/pathloss/)
**Model v2 (shipped in 1.16.0+161, 2026-09-20; Android 7.9.0 (352) is the same release).** A ring is
the perimeter for one signal bar, drawn at the most likely distance at which a moving phone measures
that level (owner ruling, 2026-09-20; not a reach, not a serving area).
`distance_km = 10 ^ ((P - ring - A_urban(f, h) - offset_c - nrTddOffset) / (k_c * s(h)))`, clamped to
0.01..100 km, where `P` is the licence's total EIRP shared across its subcarriers plus the relative
pattern, `A_urban` and `s` are the existing `hataInterceptDb(URBAN, ...)` and `hataSlopeDb`, and
`k_c`, `offset_c` come per `density|band` from the bundled table.
`lib/restful/get_licenceHRP.dart` (the live `licence_hrp` path)
and `lib/helpers/polygon_helper.dart` (the estimated pattern) draw LTE and NR contours with
`TransmitPower` + `ContourModel`, calibrated against the bundled `assets/pathloss/pathloss_v2.json`
table — see `model-v2-spec.md` in the Android repo (`bradrushworth/aus_phone_towers_java`) for the
full derivation. `licence_hrp.power` is a power density in a per-licence reference bandwidth, never
an absolute level, and is used ONLY as `power - max` (the maximum over every page of one
transmitter's rows). 5G on a TDD beamforming band (n40, n78) carries an extra loss looked up per
carrier mnc (`nr_tdd_offset_db` in the table; `default` for an unknown carrier) — FDD 5G and every
LTE carrier get none. The coefficient table is produced by
`docs/pathloss/calibration/calibrate_v2.py` in the Android repository and committed
byte-identical in both apps — its SHA-256 is pinned in both repositories' test suites
(`ContourCoefficients.bundledTableSha256` here); never hand-edit it. The calibration counts each
PHONE once ("phone-outer"), not each row or each site, so one very active device cannot swing a
class — see `2026-09-20-phone-balance.md` in the Android repo. Every other network type
(GSM/UMTS/CDMA/NB_IOT/OTHER) still uses the legacy model and `licence_hrp.power` as a raw,
self-contained level per row, exactly as before. This app has no signal-based tower matching and no
offline-area loader, so those two are the only drawing paths. The table is loaded once at start-up
(`ContourCoefficients.loadBundled()` in `main.dart`); until it resolves, or if it fails (reported
once to Crashlytics), built-in band values are used. The table is re-issued only by a deliberate
calibration run in the Android repository, never nightly and never in response to one field report;
when it changes, both apps ship it in one release. When a later page of a pattern fails to download,
LTE and NR draw the estimated polygon (before 1.16.0 a partial polygon was drawn).

Everything below this paragraph describes the LEGACY model. Since 1.16.0 it sizes polygons only for
transmitters that are not LTE or NR. It stays because those types still use it and because released
versions up to 1.15.1 read the same REST table and take the model form from its FIRST row, so the
table's shape must not change.

The path loss algorithm estimates the distance a radio signal travels given a measured path-loss in
dB. It is ported from the Java Android app's `au.com.bitbot.phonetowers.pathloss` package.

### Architecture
- **`PathLossModel`** (interface): `calculateDistance(density, levelInDb, freqInMHz, height)` and
  `calculateDistanceWithContext(mnc, networkType, density, levelInDb, freqInMHz, height)`.
- **`AnalyticPathLossModel`**: Okumura-Hata / COST-231-Hata closed-form formulas. The fallback when
  no trained coefficients are available. Exposes `hataInterceptDb` / `hataSlopeDb` for the
  Hata-anchored trained forms.
- **`Nr3gppPathLossModel`**: 3GPP TR 38.901 (5G NR) path-loss anchor. Used as the calibration anchor
  for 5G NR observations and as the runtime model when no learned NR coefficients exist.
- **`LearnedPathLossModel`**: Uses trained coefficients (fetched from REST). Three functional forms:
  - `log-distance` (legacy): `level = b0 + b1·log10(d) + b2·log10(f) + b3·log10(h)`
  - `hata-correction`: `level = hataIntercept + b0 + b1·hataSlope·log10(d)`
  - `hata-calibration` (current): `log10(d) = b0 + b1·log10(hataDistance)`
  Falls back to analytic Hata (or 3GPP 38.901 for NR) when no coefficients are trained.
- **`PathLossCoefficients`**: Container for trained coefficients, keyed by density-only or composite
  (mnc|networkType|band|density) keys. JSON serialisable (`toJson` / `fromJson`).
- **`PathLossKey`**: Builds composite lookup keys and band buckets (LOW/MID/HIGH).
- **`PathLossModelProvider`**: Singleton. On app startup, fetches coefficients from the REST API
  (`/api/towers/pathloss_coefficients/`). Until the fetch completes (or if it fails), falls back to
  the analytic model. The provider is the entry point `GetLicenceHRP` and `PolygonHelper` use for
  transmitters that are not LTE or NR.
- **`TransmitPower`**, **`ContourCoefficients`**, **`ContourModel`** (model v2, above): the
  per-subcarrier transmit power and relative pattern, the bundled table, and the closed-form
  distance. Same names and arithmetic as the Android classes; the shared vectors in
  `test/pathloss/test_vectors.json` hold both apps to the same numbers.
- **`LinearRegression`**: OLS solver (used by tests; the actual training happens server-side in the
  Java app).

### Published propagation semantics
- (Legacy model.) The Android trainer is the only writer, and only when someone runs it with
  `PATHLOSS_PUBLISH=true` after a reviewed dry run (last 2026-09-17); it is not published nightly.
  Since 2026-09-17 it publishes the gain fixed at 1 and fits only the offset. Since 2026-09-12 it
  publishes the **central propagation curve**, not a typical-observer distance and not a p90 outer
  reach. It bins by independently
  mapped true log-distance, takes median true/anchor distance per supported bin, fits the physical
  forward relation with equal bin weights, then converts it to the existing
  `log10(d)=b0+b1*log10(anchorDistance)` form. The Flutter evaluator remains line-for-line
  compatible and consumes the same REST rows as Android.
- Do not reinterpret `hata-calibration` as a percentile envelope. The p90 reach trainer briefly
  published from 2026-09-05 and could draw a signal polygon far beyond a user's measured
  user-to-tower distance; it was superseded by the central fit.

### REST endpoint
- Coefficients are fetched from `https://api.bitbot.com.au/api/towers/pathloss_coefficients/?_view=json&_expand=no&_count=100`,
  paging through RESTify's `nextPage.href` link (same pattern as `GetLicenceHRP`/`GetDevices`)
  until every row has been collected — a stratum published past row 100 is no longer silently
  dropped. A full page is logged, since it is the direct evidence more rows may follow.
- The Java Android app trains the coefficients and writes them to the MySQL `pathloss_coefficients`
  table. This iPhone app only reads them — it does not train. As of 2026-09-15 the Android app's
  own fetch (`GetPathLossCoefficients.java`) still has no equivalent paging — see aptios-4uh.
- REST client: `lib/restful/get_path_loss_coefficients.dart`

### Wiring
- `lib/restful/get_licenceHRP.dart`: `calculateDistance` delegates to `PathLossModelProvider`.
  The context-aware overload `calculateDistanceWithContext` uses composite (mnc+networkType+density)
  lookup, matching the Android app's tower-mapping path.
- `lib/helpers/polygon_helper.dart`: `createBasicPolygon` uses the composite context lookup so
  estimated polygons use the same trained coefficients as the mapping path.
- `lib/main.dart`: `PathLossModelProvider` is initialised fire-and-forget after secrets are loaded.

### Tests
Tests are in `test/pathloss/` and are ported from the Java app's test suite:
- `analytic_path_loss_model_test.dart`: pins exact Hata formula numeric outputs.
- `nr3gpp_path_loss_model_test.dart`: 3GPP 38.901 model behaviour (finite distances, monotonicity,
  b0=0/b1=1 reproduces anchor, NR fallback).
- `learned_path_loss_model_test.dart`: fallback to analytic, coefficient inversion, Hata-anchored
  forms, JSON round-trip, composite overload gap fix.
- `linear_regression_test.dart`: OLS solver correctness (exact fit, noisy fit, singular matrix).

Run with: `flutter test test/pathloss/`

## Follow GPS contour policy
- Outside Follow GPS, the Signal Strength filter chooses the outermost contour drawn.
- While Follow GPS is on, `PolygonHelper.signalStrengthPositionFor` includes every available
  signal contour. Maximum, Strong, Good and Weak remain visible together; the translucent fills
  stack so the inner stronger region is darker. The phone's current dBm never selects or hides a
  contour in this app.
- Follow GPS only recentres the camera at its current zoom. Signal polygons never participate in
  camera fitting. Toggling the mode rebuilds displayed sites so the contour count and opacity
  change immediately; asynchronous HRP calculations finish against the list size they started
  with rather than re-reading mode mid-response.

## Lock Map and the site panel (lib/ui/map_common.dart)
- `MapBodyState.lockMap` lasts for the session only. Everything that moves the camera checks it: the
  gestures, my-location button, zoom buttons, compass and web arrow pad (`GoogleMap` arguments), the first location fix
  (`askForLocationPermission`), Follow GPS, Search and the site panel.
- **Every marker needs `consumeTapEvents: true`.** Otherwise the map plugin centres the map on a tapped
  marker on iPhone and Android, whatever the lock says. `onTap` still fires.
- `_keepSiteVisibleAboveSheet` scrolls the map when the panel would cover the tapped pin; the rule is
  `SheetMarkerFraming`, the same as Android's. The panel is at most 60% of the screen height, so there is
  always map left to show the pin in. `getScreenCoordinate` answers in physical pixels on Android and in
  logical ones on iPhone and web, while `scrollBy` takes logical pixels everywhere.

## Polygon Precision (lib/helpers/polygon_helper.dart, lib/restful/get_licenceHRP.dart)
`PolygonHelper.polygonBearingIncrement` (set from the "Polygon Precision" menu — Low/Medium/High,
`PolygonHelper.kPolygonPrecisionLow/Medium/High`) controls the bearing step used when tracing a
coverage ring, i.e. how many points it has.

- **Read the saved choice through `PolygonHelper.precisionIncrement`**, which takes a missing value as
  Medium. Until 2026-12-29 a fresh install drew at Low, because `SharedPreferencesHelper.getInt`
  returns 0 for "nothing saved" and 0 is Low.
- **Two separate ring-drawing paths exist**, and both must honour this setting:
  - `PolygonHelper.createBasicPolygon` — the circular fallback estimate, used only when a device
    has no `deviceRegistrationIdentifier` or developer mode is on. Loops `bearing +=
    polygonBearingIncrement` directly.
  - `GetLicenceHRP.getLicenceHRPData` — the **primary path**, used for every real tower with
    licence data (the vast majority of sites). This iterates over rows returned by the server
    rather than looping over bearing directly, so it needs `GetLicenceHRP.rowStepForBearingIncrement`
    to translate the precision setting into a row-sampling step. This function was previously
    hardcoded to `i += 2`, silently ignoring the Polygon Precision setting entirely for real towers
    — a real bug (the setting appeared to do nothing, since almost every tower goes through this
    path, not the fallback). Covered by `test/restful/get_licenceHRP_test.dart`.
- **Caching caveat**: `PolygonHelper.queryForSignalPolygon(site, refreshingPolygons,
  cachingPolygons, ...)` — when called with `cachingPolygons == true` (e.g. the terrain-awareness
  toggle in `option_menu.dart`) and the site/device is already cached, it reuses the previously
  computed `PolygonContainer` points verbatim rather than recomputing geometry, so a precision
  change won't retroactively apply until that cache entry is invalidated. The primary marker-tap
  path (`map_common.dart` → `queryForSignalPolygon(site, false, false, ...)`) does **not** use this
  cache, so tapping a tower after changing precision always reflects the new setting.

## Terrain awareness (site_terrain, effective height, coverage intervals, bead 8uq)
Mirrors the Java app's `au.com.bitbot.phonetowers.utilities.ShadowHoles` /
`restful/GetLicenceHRP` / `restful/GetSiteTerrain` / `model/Site` (see that repo's AGENTS.md
"Terrain awareness" section for the shared design). `restful/get_site_terrain.dart` fetches the
nightly `site_terrain` row per site (both modes); `Site.applyTerrain` installs ground/medians
and, with a profile, the 24 x 19 samples into the elevation map. Terrain mode:
`pathloss/terrain_coverage.dart`'s `TerrainCoverage.evaluate` per bearing (outer radius + shadow
bands), `helpers/shadow_holes.dart`'s `ShadowHoles` turns the bands into
`PolygonOptions.addHole` rings via `ShadowHoles.buildAllRungs`; holes live on `DeviceDetails` per
rung and are only cleared/rebuilt in terrain mode.

- **Nearest ground height (bead `aptios-j8w`).** `helpers/elevation_samples.dart` holds a site's
  samples sorted by latitude and shares the heights along a bearing between a tower's transmitters.
  Before that, every question walked all ~460 samples: with terrain on, a tower's 177 transmitters
  took 2.5 s on the development PC and now take 0.36 s (a phone was not measured). It must return
  exactly what a full walk returns, ties included (first added wins);
  `test/helpers/elevation_samples_test.dart` and `basic_polygon_terrain_test.dart` compare the two.
  The longitude gap is scaled by `cos(latitude)`, as on Android; the old Dart walk left that out.
  Write samples through `Site.elevations[...] =` or `Site.addElevation`, which discard the sorted
  copy.
- **Multi-page hole assembly (bead 8uq item 1).** A licence_hrp response wider than one
  `_count=360` page is fetched as several pages, each its own chained
  `GetLicenceHRP.getLicenceHRPData` call. Each page's `bearingsUsed`/`coverageByRung` is appended
  to a `List<ShadowHolesPage> terrainPages` shared by reference across the whole chain (the same
  way the polygon point `list` already accumulates); `PolygonHelper.applyTerrainHoles` is called
  exactly once, on `ShadowHoles.mergePages(terrainPages)`, only when the last page is reached
  (`nextPage == null`). Calling it per page — the previous behaviour — overwrote every earlier
  page's holes with the last page's alone. `mergePages` is pure (order-preserving concatenation
  per rung); see `test/helpers/shadow_holes_test.dart`'s `mergePages` tests for two-page vectors.
- **Nothing waits forever, and cancellation is honoured (bead 8uq items 2–3).** Both bounded
  waits in `GetLicenceHRP.getLicenceHRPData` (≤ 2 s for the terrain row, ≤ 30 s for elevations)
  `await` a `Completer`-backed future — `Site.terrainLoadedFuture` / `Site.elevationsFinishedFuture`,
  completed by `Site.markTerrainLoaded()` / `Site.markElevationsFinished()` — instead of polling
  with `Future.delayed` in a loop, and check `GetLicenceHRP.isCancelledFor` (the Dio `CancelToken`
  OR the stale-generation `requestIsCurrent` check) both immediately before starting to wait and
  again right after waking, so a task the app has already discarded stops right away instead of
  finishing out its deadline. Every place that used to set `terrainLoaded`/
  `finishedDownloadingElevations` directly now goes through one of the two `mark*` methods, so the
  future always tracks the flag. `Completer.complete()` throws if called twice (unlike Java's
  idempotent `CountDownLatch.countDown()`), so both `mark*` methods guard with `isCompleted`.
- **Retry once on a failed site_terrain fetch (bead 8uq item 4).** `GetSiteTerrain.fetch()`
  retries the request once, after `retryBackoffMs` (500 ms), if the first attempt returned no
  data. Unlike the Java app, `Api.getSiteTerrainData` collapses every Dio failure — network
  error, timeout, non-2xx, including a genuine 404 for a row not yet computed — to `null`, so
  this app cannot distinguish an expected miss from a real transport failure the way Java's
  `GetJSON.requestNotFound` can; it retries on any `null` first response rather than adding that
  distinction to `Api`. Without this, a single transport hiccup left `site.terrainRequested` true
  forever — nothing ever re-requests the row for that site — so it drew on the antenna height
  alone for the app's whole lifetime.

## Network type classification (lib/model/device_detail.dart)
`DeviceDetails.getNetworkTypeStatic(emission, frequency, bandwidth, telco, antennaId)` classifies
one ACMA licence row from its own emission designator + frequency + telco — **not** stored, always
derived. `getNetworkTypeForLicence` wraps it with frequency refarming (`applyRefarm`, on by
default) and generation-rank tie-breaking (`generationRank`, newest genuine capability wins).
- **This is a line-for-line port of the Java Android app's `DeviceDetails.networkTypesForEmission`
  / `getNetworkTypeForLicence`.** The two must classify every tower identically — any change to one
  side's frequency table, refarm bands, or generation ranking must be mirrored on the other, or the
  same tower will silently show a different technology on Android vs iPhone. Covered by
  `test/network_type_classification_test.dart` and `test/christmas_island_classification_test.dart`
  (ported from the Java app's `DeviceDetailsTest` licence tests and
  `ChristmasIslandClassificationTest`).
- **No hardcoded antenna-ID override sets.** A prior version of this method (both apps) had
  hardcoded `antenna_id` sets (`antennas3G4G`, `antennas3G4G5G`, `antennas4G5G`, ...) that forced
  `LTE`/`NR` regardless of the real carrier. A live production-DB probe (2026-08) proved these were
  injecting phantom/duplicate 5G — confirmed live on this app (debug build 1.13.6, Pixel 8 Pro): the
  Lyneham Vodafone CMTS site showed both a "4G 873 MHz" and a spurious "5G 873 MHz" row for the same
  carrier, because antenna 13198 was hardcoded into both `antennas4G` and `antennas4G5G`. The sets
  are gone on both apps; classification is unambiguous from frequency alone (5G = n77/n78 3.3–3.8
  GHz or n257/n258 24.25–29.5 GHz mmWave. Below 3 GHz a sector is 4G or decommissioned 3G, unless a
  per-carrier arm in `getNetworkTypeStatic` returns `[LTE, NR]`: Optus, Vodafone and Telstra carriers
  at 700, 850, 900 MHz, 1.8, 2.1, 2.3 and 2.6 GHz, the exact ranges being in those arms).
- **The `switch` dispatches on `emission[6]` — any emission-string equality check must live in the
  matching `case`.** E.g. Telstra's dual 4G/5G `"14M9G7W"` carrier has `'W'` as its own 7th
  character, so the check belongs in `case 'W'`, not `case 'D'` — a 2026-08-20 bug (found while
  porting this method, present in both apps) had it in the wrong arm, making it permanently
  unreachable and silently downgrading those genuine dual-tech carriers to plain UMTS→LTE.

## Tracking prompt, ads start-up and privacy policy (beads aptios-yqa, aptios-rj1, aptios-vfn, 2026-11)
- **One tracking request, one ads initialisation**, both in `MapScreenState.initAppTracingTransparency`
  (`lib/ui/map_common.dart`), started after the first frame. Order: load the cached entitlement,
  ask for tracking permission on iOS (skipped when `kScreenshotMode` or the cached entitlement says
  ad-free), then `AdsHelper().initialize()` (non-web). `main.dart` no longer does either. The
  entitlement is only the local cache at that point (the store loads later), so a paying user on a
  fresh install may still see the prompt once.
- `Info.plist` declares `NSLocationWhenInUseUsageDescription` only: no background location mode,
  so no "Always" strings.
- **Privacy policy row**: `Strings.privacyPolicyUrl` (empty = row hidden) holds the address the App
  Store listing and the Android app's Play listing link to (checked 2026-11-20). The user guide's
  Help row prints the same address as plain text (the guide may not link out). Change all three
  together if the policy moves.
- **Web**: the overflow menu omits Support the App (`OptionsMenu.visibleItems`); Export Data stays
  and downloads the file in the browser;
  `SupportPromptScreen` shows only a sentence on web. The store is never initialised on web.

## Support the App (lib/helpers/support_prompt_helper.dart, lib/ui/widgets/support_prompt_screen.dart)
Ported from the Java app's `SupportPromptActivity` / `MapsActivity.maybeShowSupportPrompt()`.

- **`SupportPromptScreen`**: a full-screen prompt (pushed via `Navigator.push`, not a dialog) with
  the cost-transparency message, the three donation buttons (small/medium/large, the donation SKUs), and — unless `PurchaseHelper().isSubscribed` — the two ad-free purchase buttons
  (the ad-free SKUs), plus a "Maybe later" dismiss button. All purchase taps log a
  `support_prompt_<action>` analytics event (matching Java) before calling
  `PurchaseHelper().initiatePurchase` and popping the route.
- **Reachable two ways**, matching Java exactly:
  1. Manually: the *Support the App* row in the top-level overflow menu (`OptionMenuItem.supportTheApp`
     in `option_menu.dart`, label `Strings.donateSupportPrompt`). There is no Donate submenu.
  2. Automatically, about once a week: `SupportPromptHelper.decide` (pure, unit-tested in
     `test/helpers/support_prompt_helper_test.dart`) is the ported decision logic — first-ever
     launch just seeds a SharedPreferences timestamp without showing, then it shows once ≥7 days
     have elapsed since it was last shown/seeded. Wired into
     `MapBodyState.initState()` → `_maybeShowSupportPrompt()` in `map_common.dart`, deferred via
     `addPostFrameCallback` so a `Navigator` ancestor is guaranteed to exist.
- **Deliberately not ported**: the Java screen's "Watch an ad instead" button (a rewarded ad). This
  app has no rewarded/interstitial ad unit configured — only banner ads (see `AdsHelper`) — and a
  real AdMob rewarded ad unit ID would need to be created first; a test-only ad unit ID was not
  used here to avoid shipping a fake button in production.

## Top-level option menu ordering (lib/ui/widgets/option_menu.dart)
`OptionMenuItem`'s declaration order drives the on-screen order (`OptionMenuItem.values` is mapped
directly in `itemBuilder`, with `exportData` filtered out on web). The six items, in order: Refresh
Data (Reload Everything), Export Data, Settings, User Guide, Report a Problem, Support the App. That
order matches the Android overflow, and `test/ui/widgets/option_menu_test.dart` pins it.
There are no Remove Ads or Donate submenus: purchases are sold only from `SupportPromptScreen`.
Export Data is hidden on web because `dart:io` cannot write files there. `Calculate Terrain` and
`Timing Advance` are Android menu items with no iOS menu equivalent (Calculate Terrain is a toolbar
button in `map_common.dart`; Timing Advance is not implemented on iOS), so they are absent here.
Do not add them to this enum without also building the underlying feature.

## Ads and billing (lib/helpers/ads_helper.dart, lib/helpers/purchase_helper.dart)
Non-subscribed users see an inline adaptive AdMob banner at the bottom of the map; purchasing
`yearly_adfree`/`yearly_adfree_pass` or `permanent_adfree` (via
`in_app_purchase`/`in_app_purchase_storekit`) removes it. See "App Store Connect product types"
below for why there are two yearly ids.

### Ads
- **`AdsHelper`** (singleton): loads the banner via `AdSize.getInlineAdaptiveBannerAdSize`, whose
  `AdSize` **always reports `height == 0`** — that's a placeholder size, not the rendered size. The
  real size is only known after load, via `BannerAd.getPlatformAdSize()`, which `AdsHelper` fetches
  in `onAdLoaded` and caches on `loadedAdSize`. Any UI sizing a banner container **must** use
  `loadedAdSize`, never `bannerAd.size` — using the latter silently collapses the ad to zero height
  even though it loaded successfully (this was a real bug, fixed in `AdsHelper`/`AdBannerContainer`).
- **`AdBannerContainer`** (`lib/ui/widgets/ad_banner_container.dart`): the widget that reserves
  space for the banner and shows the "Advertisement" label, decoupled from `google_mobile_ads`
  types (`Size`/plain `Widget` instead of `AdSize`/`AdWidget`) so its sizing logic can be exercised
  in a plain widget test without a platform channel. Covered by
  `test/ui/widgets/ad_banner_container_test.dart`.
- **`EntitlementGatedAdBanner`** (`lib/ui/widgets/entitlement_gated_ad_banner.dart`): the
  bottom-anchored banner region in `MapBody`, a `Consumer<PurchaseHelper>` around
  `AdBannerContainer`. It **must** stay a live Consumer: it used to be a plain
  `Visibility(visible: !PurchaseHelper().isSubscribed)` read once per build, so when
  `restorePurchases()`/a purchase delivered the ad-free entitlement *after* the ad had already
  rendered (the usual ordering at cold start), the ad strip stayed on screen until some
  unrelated rebuild — i.e. paying users kept seeing ads. `adSize`/`adChild` are getters so a
  purchase-triggered rebuild re-reads the just-torn-down ad state instead of stale captures.
  Covered by `test/ui/widgets/entitlement_gated_ad_banner_test.dart`.

### Billing
- **`PurchaseHelper`** (singleton, `ChangeNotifier`): wraps `in_app_purchase` /
  `in_app_purchase_storekit`. The pure decision logic (donation vs. yearly vs. permanent, yearly
  expiry) lives in `lib/helpers/entitlement_evaluator.dart#evaluateEntitlements`, kept
  side-effect-free so it's unit-testable without StoreKit.
- **iOS StoreKit2 gotcha**: `in_app_purchase_storekit` defaults to StoreKit2
  (`InAppPurchaseStoreKitPlatform._useStoreKit2 = true`). In plugin versions up to 0.4.10.x it
  reported `PurchaseDetails.transactionDate` as a local-time `"yyyy-MM-dd HH:mm:ss"` string —
  Android and StoreKit1 report epoch milliseconds instead, and naive `int.tryParse`-only parsing
  silently failed on iOS, so yearly purchases were never recognised as active. This was fixed
  upstream in 0.4.11+1 (StoreKit2 now reports epoch milliseconds too), which this app picked up via
  `flutter pub upgrade`. `evaluateEntitlements` still parses both formats via
  `_parseTransactionDateMillis` (tries `int.tryParse` first, falls back to `DateTime.parse`) as
  defense-in-depth against older/downgraded plugin versions. Covered by
  `test/purchase_helper_test.dart`.
- **Live pricing, not hardcoded**: menu/screen labels (Remove Ads, Donate, Support the App) show
  the store's own localized price string (`ProductDetails.price`, from `_getProducts()`'s
  `queryProductDetails` call), not a hardcoded `$X.XX` literal — prices vary by storefront/locale
  and can change without an app update. `PriceLabelHelper` (pure, `lib/helpers/price_label_helper.dart`,
  tested in `test/helpers/price_label_helper_test.dart`) builds `"Name ($price)"` from a product
  list; `PurchaseHelper.priceFor` / `priceLabel` are thin instance wrappers over it. The hardcoded
  `Strings.donateSmall` / `remove_ads_year` etc. strings are kept only as the **fallback** shown
  before `_getProducts()` resolves (or if it fails) — don't remove them. `_getProducts()` calls
  `notifyListeners()` once products load so already-open `Consumer<PurchaseHelper>` UI (e.g.
  `SupportPromptScreen`) picks up live pricing without needing an unrelated purchase event to
  trigger a rebuild first.
- **App Store Connect product types (verified 2026-09-05)**: `yearly_adfree` is a **Consumable**,
  `permanent_adfree` a Non-Consumable, the donations Consumables. This is the single most
  important fact about iOS billing here. The App Store sells a consumable again every time (a
  customer paid three times), and StoreKit 2's restore — the plugin walks
  `Transaction.currentEntitlements` — never returns one. Product types cannot be changed after
  creation, so the fix (bead `aptios-589`) is a second product id, `yearly_adfree_pass`, typed as
  a **Non-Renewing Subscription** — restorable, and re-purchasable once its year is up because
  StoreKit (unlike a non-consumable) does not block repurchase of a non-renewing subscription.
  `yearly_adfree` stays wired up (existing owners keep working) but hidden from sale once the
  pass exists.
  - **Both ids are honoured everywhere ad-free is decided.** `evaluateEntitlements`
    (`lib/helpers/entitlement_evaluator.dart`) evaluates `yearly_adfree` and `yearly_adfree_pass`
    independently — each with the same purchase-date + one-year expiry math, since a Non-Renewing
    Subscription has no server-side "current" state of its own and StoreKit hands the transaction
    back like any other owned purchase, leaving expiry entirely to the app — then reports whichever
    is active and expires later as the entitlement (a customer can hold one expired and one active
    at once, e.g. a lapsed old consumable next to a freshly bought pass).
    `PurchaseEntitlement.expiredYearlyProductIds` lists every expired id (not just one), and
    `PurchaseHelper._hasPurchase()` finishes (if still pending) and drops each from `_purchases` so
    it can be sold again. `kAdFreeProductIds` (`lib/billing/transaction_history.dart`) includes
    both ids, so the transaction-history restore scan below and `initiatePurchase`'s
    already-owned guard cover the pass too. `EntitlementCache` itself stays product-id agnostic —
    it only ever records the evaluated decision, not which SKU produced it.
  - **Which id gets sold**: `PurchaseHelper.yearlySku` returns `yearly_adfree_pass` once the store
    has actually returned it in a product query (i.e. the owner created it in App Store Connect
    and it cleared for sale) and falls back to `yearly_adfree` until then, so purchases keep
    working before the owner's App Store Connect step. `SupportPromptScreen`'s yearly button buys
    and prices whatever `yearlySku` currently returns — it never hardcodes an id.
    `yearly_adfree_pass` is only added to the product query set on iOS (`Platform.isIOS`): it will
    never exist on Google Play, so querying for it there would just be permanent "not found" log
    noise for no benefit.
  - `PurchaseHelper.restorePurchases()` follows the plugin's restore with a scan of
    `Transaction.all` (`SK2Transaction.transactions()`), reduced by the pure
    `adFreeRestoresFromHistory` (`lib/billing/transaction_history.dart`, tested in
    `test/billing/transaction_history_test.dart`) to the newest un-revoked transaction per
    ad-free SKU (all three ids) and delivered through the normal restore path.
    `SKIncludeConsumableInAppPurchaseHistory` in `ios/Runner/Info.plist` is what makes finished
    consumables appear there on iOS 18+ — do not remove it (this still matters for `yearly_adfree`
    holdouts; `yearly_adfree_pass`, not being a consumable, is expected to already surface through
    the plugin's normal `Transaction.currentEntitlements`-based restore without needing this
    scan). Below iOS 18 a finished consumable is in no StoreKit list at all, so the history is not
    treated as authoritative and `EntitlementCache` is left alone.
  - When restore *and* history come back empty and authoritative, `_hasPurchase()` runs against
    what the session holds and clears a stale cache (refunds, another Apple ID). A failure on
    either path leaves the cache alone. `restoreBatchTimeout` bounds the wait for the plugin's
    asynchronous restored batch; `initStoreInfo` runs restore and `_getProducts()` concurrently
    so prices never queue behind that wait.
  - **Google Play is not affected by any of this.** The Android build buys ad-free products with
    `buyNonConsumable`, which the code comment there notes means they are "acknowledged but never
    consumed" — Google Play's Billing Library returns every acknowledged, un-consumed managed
    product from `queryPurchasesAsync` regardless of age, so there is no Play-side equivalent of
    "a consumable is invisible to restore". No new Android product id was created or is needed;
    `yearly_adfree` on Android is untouched by this bead.
  - Refunds: StoreKit 2 re-emits a revoked transaction on `Transaction.updates` and the plugin
    forwards it as `purchased`; `StoreKitTransactionJson.isRevoked` on
    `verificationData.localVerificationData` is the only tell. `_listenToPurchaseUpdated`
    withdraws it instead of delivering it.
  - Restores are silent (`deliverProduct` thanks only on `PurchaseStatus.purchased`; analytics
    `purchase_restored` vs `purchase`), `initiatePurchase` refuses an ad-free SKU the user already
    holds (the weekly Support prompt can open before the store has answered), and "Restore
    Purchases" pops the Settings sheet before its snackbar, which is drawn by the Scaffold beneath.
  - Test seams on `PurchaseHelper`: `debugStoreRestore`, `debugTransactionHistory`,
    `restoreBatchTimeout`, `handlePurchaseUpdates` — see
    `test/helpers/purchase_helper_restore_test.dart`, which runs under plain `test()` because it
    exercises real timers.
- **Ad load retry**: `AdsHelper` retries a failed banner load up to three times (15/30/60 s);
  `hideBannerAd()` cancels the retry, which is how a user who goes ad-free mid-wait is never
  served.

## Colour roles and carrier tint (lib/ui/app_theme.dart, lib/helpers/carrier_tint.dart)
The theme is built by `AppTheme.build(brightness)`, never inline in `main.dart`. Its eight
primary/secondary role values are the Android app's `brand_*` colour resources
(`res/values/colors.xml` and `values-night/colors.xml`): light primary #34406B on #FFFFFF,
container #E3E8F3 on #2E3A5C; dark primary #B7C0D8 on #1E2742, container #323C5A on #CBD5F0.
Change them in both apps or neither; `test/ui/app_theme_test.dart` pins them and refuses the
old Material baseline purple (#6750A4), which the app inherited for years by never overriding
its seed. Chrome that belongs to one carrier (today the carrier chip on the site sheet) takes
its colours from `CarrierTint.of(carrierColour, dark: ...)`, a port of the Android
`utilities/CarrierTint.java` with identical mix weights; `test/helpers/carrier_tint_test.dart`
measures every role against WCAG 2 thresholds for every `TelcoHelper.getColor` value. Never
paint chrome in the raw carrier colour or as a solid carrier fill (see the class comment for
why), and leave pins, polygons and the signal ramp alone: they carry meaning.

## App icon (tool/make_app_icon.py is the single source, for BOTH apps)
- The mark is designed as SVG in `tool/make_app_icon.py` (three carrier pins on a contour
  map; colours from `TelcoHelper`) and rendered with ImageMagick 7's librsvg delegate
  (`magick -list format` must list RSVG). `python tool/make_app_icon.py assets` writes the
  vector sources to `tool/appicon/*.svg`, the five 1024 px masters to `assets/appicon*.png`,
  `store/app-store/icon-1024.png` and the web files flutter_launcher_icons does not manage;
  then `dart run flutter_launcher_icons` fans them out to Android, iOS, web and macOS.
- `--android <path to aus_phone_towers_java>` also writes that repo's launcher assets
  (webp mipmaps, Play icon, feature graphic, the two 512 px masters). Never hand-edit a
  mipmap or an `AppIcon.appiconset` file in either repo; change the script and re-run it.
- The two apps carry different variants by decision (2026-09-06): this app keeps the T O V
  initials (`DEFAULT_VARIANT` light:letters:7, glyphs baked into the SVG as outlines via
  fonttools, so no font is needed to re-render), the Java app has hollow centres
  (`DEFAULT_ANDROID_VARIANT` light:hollow:7). Sources: `tool/appicon/flutter/` and
  `tool/appicon/android/`. Since 2026-09-14 both stand on a light ground (cream with
  deep-blue contour lines) instead of the earlier night-blue map; the night-blue ground
  remains available as the `dark:...` variants.
- The adaptive background is a bitmap (the contour map, so launcher parallax moves it under
  the pins) and the foreground is drawn on the full 108 dp canvas, hence
  `adaptive_icon_foreground_inset: 0` in `pubspec.yaml`. Do not put the 16 % inset back
  without shrinking the foreground in the script; the mark is already inside the safe zone.
- macOS gets its own master (`appicon_macos.png`, Big Sur rounded square with margin and
  shadow) because flutter_launcher_icons only resizes; until 2026-09 the macOS icon was still
  Flutter's template logo.
- After a run, revert the two files the tool touches that are not icon assets:
  `ios/Runner.xcodeproj/project.pbxproj` and `macos/Flutter/GeneratedPluginRegistrant.swift`.

## iOS native code (ios/Runner)
- **UIScene life cycle.** `Info.plist` carries `UIApplicationSceneManifest` (scene delegate
  `FlutterSceneDelegate`, storyboard `Main`), and `AppDelegate` conforms to
  `FlutterImplicitEngineDelegate`. Plugins are registered and the screenshot method channel is
  created in `didInitializeImplicitFlutterEngine`, with `engineBridge.applicationRegistrar.messenger()`.
  Never read `window` or `rootViewController` in `didFinishLaunchingWithOptions`: under scenes the
  window does not exist yet and `UIApplicationDelegate.window` stays nil. Look up the presenting
  view controller when needed (`topViewController()`: connected `UIWindowScene`, key window, topmost
  presented controller). Guide: https://docs.flutter.dev/to/uiscene-migration.
- **Report a Problem** (`au.com.bitbot.phonetowers.flutter.provider/screenshot`, `takeScreenshot`,
  arguments `path` = file name, `subject`). Swift looks for the PNG in `NSTemporaryDirectory()` and
  the Caches directory (path_provider's temporary directory on iOS). With Mail set up it attaches
  the PNG to the composer; otherwise it shows a `UIActivityViewController` (popover anchored for iPad).
- **Privacy manifest** `ios/Runner/PrivacyInfo.xcprivacy` is a Runner resource. Its collected data
  types must match the App Privacy answers in App Store Connect; change both together. It was
  written from the public App Store page, which differs from what was first assumed (device ID is
  not tracking there; usage data is). The three tracking domains are Google's ad-serving domains
  (Google publishes no AdMob-specific list; `NSPrivacyTracking` true needs at least one). Do not add
  `google.com`: with tracking denied iOS blocks listed domains, which would break Maps. Required-reason
  APIs: the app's own Swift code uses none; plugins ship their own manifests.
- None of this has been compiled: it was written without a Mac. Check the first Codemagic build.

## Documentation must be kept in sync
Whenever you add, change, or remove a user-facing feature, command, or behaviour in this
project, you MUST also update the relevant documentation before considering the task complete:

- `docs/user-guide.html` — the end-user guide (toolbar, pins, coverage, filters, layers, search,
  site panel, exporting, settings). It is the ONLY copy: the file is bundled as a Flutter asset
  and shown in-app by `UserGuideScreen`, so an edit here ships in the next release. Keep it in the
  style of the Android app's `docs/user-guide.html` (same CSS, numbered sections, tables, `.tip` /
  `.warn` boxes) and self-contained — no scripts, no remote resources, no links other than
  `#anchors`; `test/docs/user_guide_html_test.dart` enforces that. Every colour goes through the
  CSS variables at the top of the file so the dark scheme stays readable.
- `README.md` — the developer/feature overview, including the Android-vs-iOS feature-comparison
  table and the signal-propagation notes.

This applies to new menu items, exported formats, map overlays/labels, settings, and any
behaviour change a user would notice. Do not leave docs stale after a code change.

## Export Data (towers and coverage)
- **The tower export is a contract shared with the Android app** (`aus_phone_towers_java`,
  `ExportHelper.TOWER_CSV_COLUMNS` and `buildTowerFeature`). Search and rescue agencies load it into
  CalTopo / ArcGIS Pro for viewsheds, so names, order, units and number formatting must not drift.
  Change both apps together. Columns (CSV order; the same names are the GeoJSON properties):
  `site_id, name, telco, latitude, longitude, ground_elevation_m, antenna_height_max_m,
  antenna_height_avg_m, antenna_height_min_m, antenna_top_elevation_m, technologies,
  frequencies_mhz, transmitter_count, state, postcode, city_density, active,
  ground_elevation_dem_m, elevation_check, antenna_height_all_max_m`. The last three were added
  to both apps on 2026-11-20.
- Code: pure `lib/helpers/export_feature.dart` (no Flutter/platform imports; tested in
  `test/helpers/export_feature_test.dart`), `ExportHelper` (collects from the map, `formatsFor`),
  and delivery split by conditional import: `export_delivery_io.dart` (writes into `Exports`,
  deletes files over 30 days old, opens `share_plus`) and `export_delivery_web.dart` (Blob
  download, no dart:io).
- Heights are the raw `DeviceDetails.height`, values <= 0 ignored. NEVER use `getTowerHeight()` (it
  floors at 10 m). Stats are over the transmitters passing the filters (`Site.isDeviceVisible`);
  `antenna_height_all_max_m` ignores filters. One feature per site whose marker is visible.
- `elevation_check`: `ok` when the ACMA ground and the terrain-model ground (`Site.terrainGroundM`)
  differ by at most 30 m (`TowerExport.elevationToleranceM`), `differs` above that, `unverified` when
  either is missing. The terrain ground is `Site.terrainGroundM` when the map already loaded it; for
  visible sites without it the export fetches `site_terrain.ground_m` at export time
  (`lib/restful/site_terrain_batch.dart`, mirroring Android's `SiteTerrainBatchFetcher`: 50 ids per
  request, 3 in flight, 12 s per request, 20 s overall; ids must be plain `[A-Za-z0-9_-]+`, a bare 0
  is zero-padded; a failed batch only leaves its sites `unverified`). The fetched value is not
  written back to the site, so map drawing is unchanged.
- Nulls are empty CSV cells and JSON null, never the text `null`. Numbers are locale independent.
- Each menu row writes only its own format (`ExportHelper.formatsFor`). Coverage properties use the
  Android names (`frequency_mhz`, `eirp_w`, `signal_dbm`, ...); there is no `sim` property (one SIM).
- iOS shows `Exports` in the Files app via `UIFileSharingEnabled` and
  `LSSupportsOpeningDocumentsInPlace`; nothing else is written to Documents.

## Push to `main` only for an explicit release
Codemagic builds and publishes on a push to `main` or `dev` that changes `pubspec.yaml`, and each
build costs money, so:

- **Do NOT push to `main` for ordinary / non-release commits.** Keep that work on a branch
  (or simply don't push).
- You **may** push directly to `main` only when the user explicitly asks for a release of a
  new version of the app. An explicit release always includes a version bump (see
  "Only bump version when releasing" below), which is what signals a real release.
- When releasing, bump the version and push to `main`. A separate release branch is not
  required unless the user asks for one.
- If the user asks for a normal commit / branch push (not a release), push the branch only —
  do not push to `main`.

## Only bump version when releasing
The iOS app version lives in `pubspec.yaml` (`version:` — `x.y.z+build`). Bump it as part of
a release. Pure doc-only or non-release commits do not require a version bump and may be
pushed from a non-main branch normally.

## Agentic tooling / context & token discipline

### Context exclusions (do not read or scan — token bloat, never source of truth)
- `.dart_tool/**`
- `.pub-cache/**`
- `build/**` (Flutter build output)
- `ios/.symlinks/**`
- `ios/Pods/**`
- `android/.gradle/**`
- `android/app/build/**`

### Platform channels are real here, not hypothetical
`lib/ui/map_common.dart` (Dart side) talks to
`android/app/src/main/java/au/com/bitbot/phonetowers/flutter/MainActivity.kt` (Kotlin side) via
`MethodChannel`. When changing either side, check the other for a breaking API contract change
(method names, argument shapes, return types). `android/` and `ios/` here are thin embedding/
platform-channel glue for this Flutter app — they are not the native Android Java app in the
`aus_phone_towers_java` sibling repo, and its architecture rules don't apply to this folder.

### Native build/config changes
Never modify `android/app/build.gradle`, `ios/Runner.xcodeproj`, `ios/Podfile`, `pubspec.yaml`
dependency versions, or `codemagic.yaml` without first outputting a precise explanation of the
intended change (what, why, and blast radius).

### Token conservation
- Don't run continuous test/build-fix-retest loops automatically. After a single test or build
  failure, stop and ask before attempting a self-correcting retry loop.
- Use incremental edits — refactor one module or feature at a time rather than broad sweeps.

## Conventions
- Dart style: follow `flutter_lints` (enforced by `flutter analyze`). Fix all warnings before
  committing.
- File naming: `lowercase_with_underscores.dart` for source files.
- Test files: `test/` directory mirroring `lib/` structure, `_test.dart` suffix.
- Prefer targeted edits to existing files over creating new files with different suffixes.
- Business logic lives under `lib/helpers/`, `lib/model/`, `lib/networking/`, `lib/restful/`,
  `lib/utils/`, `lib/billing/`; UI lives under `lib/ui/`. Keep new logic in those layers rather
  than inline in widgets.
- The `log10` function is a top-level function in `lib/helpers/translate_frequencies.dart`, NOT
  `dart:math`. Import it where needed (the path loss module and tests use it extensively).

<!-- BEGIN BEADS INTEGRATION v:1 profile:minimal hash:970c3bf2 -->
## Beads Issue Tracker

This project uses **bd (beads)** for issue tracking. Run `bd prime` to see full workflow context and commands.

### Quick Reference

```bash
bd ready              # Find available work
bd show <id>          # View issue details
bd update <id> --claim  # Claim work
bd close <id>         # Complete work
```

### Rules

- Use `bd` for ALL task tracking — do NOT use TodoWrite, TaskCreate, or markdown TODO lists
- Run `bd prime` for detailed command reference and session close protocol
- Use `bd remember` for persistent knowledge — do NOT use MEMORY.md files

**Architecture in one line:** issues live in a local Dolt DB; sync uses `refs/dolt/data` on your git remote; `.beads/issues.jsonl` is a passive export. See https://github.com/gastownhall/beads/blob/main/docs/SYNC_CONCEPTS.md for details and anti-patterns.

## Agent Context Profiles

The managed Beads block is task-tracking guidance, not permission to override repository, user, or orchestrator instructions.

- **Conservative (default)**: Use `bd` for task tracking. Do not run git commits, git pushes, or Dolt remote sync unless explicitly asked. At handoff, report changed files, validation, and suggested next commands.
- **Minimal**: Keep tool instruction files as pointers to `bd prime`; use the same conservative git policy unless active instructions say otherwise.
- **Team-maintainer**: Only when the repository explicitly opts in, agents may close beads, run quality gates, commit, and push as part of session close. A current "do not commit" or "do not push" instruction still wins.

## Session Completion

This protocol applies when ending a Beads implementation workflow. It is subordinate to explicit user, repository, and orchestrator instructions.

1. **File issues for remaining work** - Create beads for anything that needs follow-up
2. **Run quality gates** (if code changed) - Tests, linters, builds
3. **Update issue status** - Close finished work, update in-progress items
4. **Handle git/sync by active profile**:
   ```bash
   # Conservative/minimal/default: report status and proposed commands; wait for approval.
   git status

   # Team-maintainer opt-in only, unless current instructions forbid it:
   git pull --rebase
   bd dolt push
   git push
   git status
   ```
5. **Hand off** - Summarize changes, validation, issue status, and any blocked sync/commit/push step

**Critical rules:**
- Explicit user or orchestrator instructions override this Beads block.
- Do not commit or push without clear authority from the active profile or the current user request.
- If a required sync or push is blocked, stop and report the exact command and error.
<!-- END BEADS INTEGRATION -->

<!-- BEGIN BEADS CODEX SETUP: generated by bd setup codex -->
## Beads Issue Tracker

Use Beads (`bd`) for durable task tracking in repositories that include it. Use the `beads` skill at `.agents/skills/beads/SKILL.md` (project install) or `~/.agents/skills/beads/SKILL.md` (global install) for Beads workflow guidance, then use the `bd` CLI for issue operations.

### Quick Reference

```bash
bd ready                # Find available work
bd show <id>            # View issue details
bd update <id> --claim  # Claim work
bd close <id>           # Complete work
bd prime                # Refresh Beads context
```

### Rules

- Use `bd` for all task tracking; do not create markdown TODO lists.
- Run `bd prime` when Beads context is missing or stale. Codex 0.129.0+ can load Beads context automatically through native hooks; use `/hooks` to inspect or toggle them.
- Keep persistent project memory in Beads via `bd remember`; do not create ad hoc memory files.

**Architecture in one line:** issues live in a local Dolt DB; sync uses `refs/dolt/data` on your git remote; `.beads/issues.jsonl` is a passive export. See https://github.com/gastownhall/beads/blob/main/docs/SYNC_CONCEPTS.md for details and anti-patterns.
<!-- END BEADS CODEX SETUP -->
