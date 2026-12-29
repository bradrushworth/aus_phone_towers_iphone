import 'dart:async';
import 'dart:core';
import 'dart:io';

import 'package:after_layout/after_layout.dart';
import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'package:auto_size_text/auto_size_text.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:geohash/geohash.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:location/location.dart';
import 'package:logger/logger.dart';
import 'package:path/path.dart' as onlyPath;
import 'package:phonetowers/helpers/export_feature.dart';
import 'package:phonetowers/helpers/carrier_tint.dart';
import 'package:phonetowers/helpers/ads_helper.dart';
import 'package:phonetowers/helpers/analytics_helper.dart';
import 'package:phonetowers/helpers/camera_motion.dart';
import 'package:phonetowers/helpers/camera_restore_helper.dart';
import 'package:phonetowers/helpers/frequency_range_helper.dart';
import 'package:phonetowers/restful/rest_filter.dart';
import 'package:phonetowers/restful/get_devices.dart';
import 'package:phonetowers/restful/get_licenceHRP.dart';
import 'package:phonetowers/helpers/let_type_helper.dart';
import 'package:phonetowers/helpers/map_helper.dart';
import 'package:phonetowers/helpers/marker_viewport.dart';
import 'package:phonetowers/helpers/network_type_helper.dart';
import 'package:phonetowers/helpers/polygon_helper.dart';
import 'package:phonetowers/helpers/problem_report_helper.dart';
import 'package:phonetowers/helpers/purchase_helper.dart';
import 'package:phonetowers/helpers/screenshot_controller.dart';
import 'package:phonetowers/helpers/search_helper.dart';
import 'package:phonetowers/helpers/sheet_marker_framing.dart';
import 'package:phonetowers/helpers/site_helper.dart';
import 'package:phonetowers/helpers/support_prompt_helper.dart';
import 'package:phonetowers/helpers/telco_helper.dart';
import 'package:phonetowers/helpers/translate_frequencies.dart';
import 'package:phonetowers/model/device_detail.dart';
import 'package:phonetowers/model/overlay.dart';
import 'package:phonetowers/model/site.dart';
import 'package:phonetowers/networking/api.dart';
import 'package:phonetowers/restful/get_geohash_density.dart';
import 'package:phonetowers/networking/response/site_response.dart';
import 'package:phonetowers/ui/map_platform.dart'
    if (dart.library.js) 'package:phonetowers/ui/map_web.dart';
import 'package:phonetowers/ui/widgets/entitlement_gated_ad_banner.dart';
import 'package:phonetowers/ui/widgets/navigation_menu.dart';
import 'package:phonetowers/ui/widgets/option_menu.dart';
import 'package:phonetowers/ui/widgets/filter_sheet.dart';
import 'package:phonetowers/ui/widgets/search_back_scope.dart';
import 'package:phonetowers/ui/widgets/layers_settings_sheets.dart';
import 'package:phonetowers/ui/widgets/legend_sheet.dart';
import 'package:phonetowers/ui/widgets/support_prompt_screen.dart';
import 'package:phonetowers/utils/geo_hash.dart';
import 'package:phonetowers/utils/hex_color.dart';
import 'package:phonetowers/utils/shared_pref_helper.dart';
import 'package:phonetowers/utils/strings.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/app_constants.dart';
import '../utils/screenshot_mode.dart';

/// The three Rotating Map modes, mirroring Android's mutually-exclusive `rotatingMapGroup`
/// radio group (res/menu/popup_menu.xml) and
/// `RotationVectorSensorEventListener.ROTATING_MAP_TYPE`. Requested in #28.
enum RotatingMapMode {
  /// Bearing = GPS course-over-ground (Android's "Travel Direction", the default-checked item).
  travelDirection,

  /// Bearing = device magnetometer/fused-orientation heading (Android's "Phone Orientation"),
  /// works while the phone is stationary.
  phoneOrientation,

  /// No forced bearing changes; the camera keeps whatever bearing it currently has
  /// (Android's "Disable Rotation").
  disableRotation;

  /// The mode for a persisted enum index; a missing or out-of-range value gives the default
  /// (Travel direction).
  static RotatingMapMode fromIndex(int? index) {
    if (index == null || index < 0 || index >= RotatingMapMode.values.length) {
      return RotatingMapMode.travelDirection;
    }
    return RotatingMapMode.values[index];
  }
}

class MapScreen extends StatefulWidget {
  @override
  MapScreenState createState() => MapScreenState();
}

class MapScreenState extends State<MapScreen> with AfterLayoutMixin<MapScreen> {
  double screenWidth = 0.0;
  double screenHeight = 0.0;
  late Logger logger;

  //Create an instance of ScreenshotController
  ScreenshotController screenshotController = ScreenshotController();

  //media_query class : enum orientation { portrait,landscape}
  Orientation screenOrientation = Orientation.portrait;

  late SharedPreferences prefs;

  late TrackingStatus _iOSTrackingStatus;

  // Guards configureAds() so we only request an ad once (and not on every rebuild).
  bool _adsConfigured = false;

  @override
  void initState() {
    super.initState();
    logger = Logger();
    WidgetsFlutterBinding.ensureInitialized().addPostFrameCallback((_) => initAppTracingTransparency());
  }

  /// The one tracking request and the one ads-SDK initialisation. Order matters: the iOS prompt
  /// comes first so the ads SDK starts knowing the answer. Users already known to be ad-free
  /// (from the cached entitlement, which the store round-trip later confirms or overturns) are
  /// not asked, since no ad will be requested for them. Never prompts during the screenshot run
  /// (see [kScreenshotMode]); web has neither prompt nor ads.
  Future<void> initAppTracingTransparency() async {
    if (kIsWeb) return;
    await PurchaseHelper().loadCachedEntitlement();
    try {
      if (Platform.isIOS && !kScreenshotMode && !PurchaseHelper().isSubscribed) {
        await _requestTrackingAuthorization();
      }
    } finally {
      AdsHelper().initialize();
    }
  }

  Future<void> _requestTrackingAuthorization() async {
    if (!kIsWeb && Platform.isIOS) {
      // Show tracking authorization dialog and ask for permission
      final TrackingStatus status = await AppTrackingTransparency.trackingAuthorizationStatus;
      setState(() => _iOSTrackingStatus = status);

      // If the system can show an authorization request dialog
      if (status == TrackingStatus.notDetermined) {
        // Wait for dialog popping animation
        await Future.delayed(const Duration(milliseconds: 1000));
        // Request system's tracking authorization dialog
        final newStatus = await AppTrackingTransparency.requestTrackingAuthorization();
        setState(() => _iOSTrackingStatus = newStatus);

        // Check every 1s if the user has made a decision - previous await returns notDetermined instantly for some reason?
        if (newStatus == TrackingStatus.notDetermined) {
          Timer.periodic(const Duration(seconds: 1), (timer) async {
            final newStatus = await AppTrackingTransparency.trackingAuthorizationStatus;
            if (newStatus != _iOSTrackingStatus) {
              setState(() => _iOSTrackingStatus = newStatus);
              timer.cancel();
            }
          });
        }
      }
    }
  }

  /*
  * It uses after_layout(https://pub.dev/packages/after_layout) dependency
  *
  * */
  @override
  void afterFirstLayout(BuildContext context) async {
    // The "This is a preview! / still under development" launch dialog that used to fire here on
    // web has been removed — the site is live, and greeting every visitor with a modal they must
    // dismiss reads as an unfinished product. This still initialises prefs, which the toolbar
    // toggles and the saved navigation state write through.
    prefs = await SharedPreferences.getInstance();
  }

  @override
  Widget build(BuildContext context) {
    screenWidth = MediaQuery.of(context).size.width;
    screenHeight = MediaQuery.of(context).size.height;

    // This Container sits OUTSIDE the SafeArea, so it is what paints the strip behind the iPhone
    // status bar and the home indicator. Hardcoded white left a bright band across the top of an
    // otherwise dark screen in dark mode (reported on iOS 1.14.4) — it has to follow the theme.
    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: Column(
          children: <Widget>[
            Consumer<SiteHelper>(
              builder: (context, siteHelper, child) => Expanded(
                child: Screenshot(
                  key: Key('screenshotKey'),
                  controller: screenshotController,
                  // F4 (UI overhaul port): the filter drawer is retired — the funnel's filter
                  // chip sheet replaces it, matching the Java app (which locks its drawer shut).
                  // NavigationMenu's static filter state stays load-bearing; only the edge-swipe
                  // drawer UI is unwired.
                  child: Scaffold(body: MapBody(screenshotController)),
                ),
              ),
            ),
            Consumer<PurchaseHelper>(
              builder: (context, purchaseHelper, child) {
                // React to subscription changes: configure once when not
                // subscribed, and tear the ad down when the user is ad free.
                if (purchaseHelper.isSubscribed) {
                  _adsConfigured = false;
                  AdsHelper().hideBannerAd();
                } else {
                  _configureAdsOnce();
                }
                return Visibility(
                  visible: !purchaseHelper.isSubscribed,
                  child: Column(
                    children: <Widget>[
                      OrientationBuilder(
                        builder: (context, orientation) {
                          screenOrientation = MediaQuery.of(context).orientation;
                          return Container();
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  //Ad Integration in the widget
  void _configureAdsOnce() {
    if (_adsConfigured) return;
    _adsConfigured = true;
    configureAds();
  }

  Future<void> configureAds() async {
    // Never load ads during the store-screenshot run. flutter drive builds DEBUG, so the
    // branch below deliberately picks Google's TEST ad unit — which paints "You've loaded a
    // test ad from AdMob. Way to go!" behind a "Test mode" badge across the bottom of every
    // captured frame. That is not something to publish on a store listing, and no automated
    // check in this pipeline would ever have objected: the PNG is the right size, the map is
    // real, the towers are real. Only looking at the image catches it.
    if (kScreenshotMode) return;
    if (!kIsWeb) {
      if (!PurchaseHelper().isSubscribed) {
        // Show ads only if user has not subscribed to any of remove ads menu item
        // Get an AnchoredAdaptiveBannerAdSize before loading the ad.
        final AdSize bannerAdSize = AdSize.getInlineAdaptiveBannerAdSize(
          MediaQuery.sizeOf(context).width.truncate(),
          100,
        );

        String adUnitId = '';
        if (kDebugMode) {
          adUnitId = Platform.isAndroid
              ? "ca-app-pub-3940256099942544/9214589741"
              : "ca-app-pub-3940256099942544/2435281174";
          // adUnitId = Platform.isAndroid
          //     ? AdsHelper.androidPortraitAdUnitId
          //     : AdsHelper.iOSPortraitAdUnitId;
        } else {
          adUnitId = Platform.isAndroid
              ? AdsHelper.androidPortraitAdUnitId
              : AdsHelper.iOSPortraitAdUnitId;
        }

        //AdsHelper().hideBannerAd();
        AdsHelper().showBannerAd(bannerAdSize, adUnitId,
            onAdLoaded: () => setState(() {}));
      } else {
        AdsHelper().hideBannerAd();
      }
    }
  }
}

class MapBody extends StatefulWidget {
  final ScreenshotController screenshotController;

  MapBody(this.screenshotController);

  @override
  MapBodyState createState() => MapBodyState();
}

class MapBodyState extends AbstractMapBodyState with WidgetsBindingObserver {
  /// ******************** State variables ************************************
  late GoogleMapController mapController;

  /// True once [onMapCreated] has assigned [mapController].
  ///
  /// Reading the `late` field before then throws a LateInitializationError, and on web the map is
  /// never created at all when the Google Maps JavaScript API rejects the key
  /// (RefererNotAllowedMapError) — which took the whole search feature down with it, because the
  /// submit handler passed [mapController] before anything could use it. Callers that can cope
  /// without a camera should use [mapControllerOrNull] instead.
  bool mapControllerReady = false;

  GoogleMapController? get mapControllerOrNull => mapControllerReady ? mapController : null;

  Location _locationService = new Location();

  // Follow GPS (drive mode): keeps the map centred on the device's location. Mirrors the
  // Android app's "Follow GPS" toolbar action. The bool itself lives on MapHelper (see #23).
  // Lock Map: freezes pan/zoom/rotate/tilt/my-location/search camera moves so the map can be
  // screenshotted. Requested in #27.
  static bool lockMap = false;

  static const double _legendChipTop = 88, _legendChipHeight = 48;
  static StreamSubscription<LocationData>? _followGpsSubscription;

  // Rotating Map: 3-way mutually-exclusive mode selection matching Android's "Rotating Map"
  // submenu. Default is Travel Direction, matching Android's default-checked "Travel Direction"
  // item (RotationVectorSensorEventListener.rotatingMapType = ROTATING_MAP_TYPE.TRAVEL).
  // Requested in #28.
  static RotatingMapMode rotatingMapMode = RotatingMapMode.travelDirection;

  // Cached bearing sources. Like Android's CameraHelper.animateFollowGpsCamera(), which is only
  // ever invoked from CustomLocationListener on a Follow-GPS location update, the camera's
  // bearing here is only ever applied on a Follow-GPS location tick (see toggleFollowGPS below) -
  // these fields just cache the latest reading so it's ready at the next tick.

  // Travel Direction: GPS course-over-ground, gated on speed like Android's
  // CustomLocationListener (only updates the "direction of travel" while actually moving, so the
  // bearing doesn't jitter to 0/garbage while stationary or from GPS noise).
  static double? _lastTravelBearing;

  // Phone Orientation: latest device heading from the magnetometer/fused-orientation sensor,
  // kept continuously updated by _compassSubscription (mirrors Android's
  // RotationVectorSensorEventListener, which updates a field on every sensor event that's only
  // read back at the next location tick - i.e. it does NOT rotate a stationary phone outside of
  // a Follow-GPS tick).
  static double? _lastCompassHeading;
  static StreamSubscription<CompassEvent>? _compassSubscription;
  static Timer? _compassAvailabilityTimer;

  static MapBodyState? currentInstance;

  /// Rebuilds the map so a changed [lockMap] reaches the GoogleMap gesture flags. The Layers
  /// sheet calls this; it may not call this State's protected setState itself.
  static void applyLockMap() {
    final MapBodyState? state = currentInstance;
    if (state == null || !state.mounted) return;
    state.setState(() {});
  }
  late SharedPreferences prefs;
  bool _prefsLoaded = false;
  final TextEditingController _searchTextFilter = new TextEditingController();
  bool isShowCancelSearch = false;

  /// F0: the night map style JSON, loaded once in initState.
  String? _darkMapStyle;

  /*
  * Method channel for taking screenshots
  * */
  static const androidMethodChannel = const MethodChannel(
    'au.com.bitbot.phonetowers.flutter.provider/screenshot',
  );

  /// ******************** Overrided methods **********************************
  @override
  void initState() {
    super.initState();
    currentInstance = this;
    WidgetsBinding.instance.addObserver(this);

    if (!kIsWeb) {
      // Seed the ad-free entitlement from the local cache immediately so a
      // paying user doesn't see ads while the store is still being queried,
      // then kick off the real store round-trip (which always overwrites the
      // seed once it responds).
      PurchaseHelper().loadCachedEntitlement();
      PurchaseHelper().initStoreInfo(showSnackBar: showSnackbar);
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowSupportPrompt());
    }

    _loadNavigationSavedState();
    logger = Logger();
    api = Api.initialize();

    // F0 (UI overhaul port): the dark map style (ported from the Android app's
    // map_style_night.json). Applied only in dark mode and only to the NORMAL map type —
    // Google Maps ignores styles for terrain/satellite/hybrid, same as on Android.
    rootBundle.loadString('assets/json/map_style_night.json').then((style) {
      if (mounted) setState(() => _darkMapStyle = style);
    }).catchError((Object e) {
      logger.e('Failed to load dark map style: $e');
    });

    //Search text controller listener
    _searchTextFilter.addListener(() {
      setState(() {
        isShowCancelSearch = _searchTextFilter.text.isNotEmpty;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return SearchBackScope(child: _buildMapStack(context));
  }

  Widget _buildMapStack(BuildContext context) {
    return Stack(
      children: <Widget>[
        Stack(
          alignment: AlignmentDirectional.bottomCenter,
          children: <Widget>[
            Consumer3<PolygonHelper, SiteHelper, MapHelper>(
              builder: (context, polygonHelper, siteHelper, mapHelper, child) => GoogleMap(
                padding: EdgeInsets.only(bottom: AdsHelper().bannerAd == null ? 80 : 120, top: 80),
                myLocationEnabled: true,
                mapType: mapHelper.getMapType(),
                buildingsEnabled: false,
                compassEnabled: !kIsWeb && !MapBodyState.lockMap,
                myLocationButtonEnabled: !MapBodyState.lockMap,
                scrollGesturesEnabled: !MapBodyState.lockMap,
                trafficEnabled: false,
                rotateGesturesEnabled: !MapBodyState.lockMap,
                tiltGesturesEnabled: !MapBodyState.lockMap,
                indoorViewEnabled: false,
                mapToolbarEnabled: true,
                zoomControlsEnabled: !MapBodyState.lockMap,
                webCameraControlEnabled: !MapBodyState.lockMap,
                zoomGesturesEnabled: !MapBodyState.lockMap,
                initialCameraPosition: CameraPosition(target: kLagLongBathurst, zoom: kDefaultZoom),
                style: Theme.of(context).brightness == Brightness.dark &&
                        mapHelper.getMapType() == MapType.normal
                    ? _darkMapStyle
                    : null,
                markers: _buildMarkerSet(),
                polygons: PolygonHelper.globalListPolygons.isNotEmpty
                    ? PolygonHelper.globalListPolygons.map((data) => data.polygon!).toSet()
                    : Set(),
                onMapCreated: onMapCreated,
                onCameraMove: onCameraMove,
              ),
            ),
            Container(
              decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.5)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  //                  Container(
                  //                    height: 60,
                  //                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  //                    child: Center(
                  //                      child: Text(
                  //                        'Current Tower: 505-02-52200-123456789-1231 \n LTE band 28 | 763 MHz | -99 dBm | 41 ASU',
                  //                        style: TextStyle(color: Colors.grey, fontSize: 15),
                  //                      ),
                  //                    ),
                  //                  ),
                ],
              ),
            ),
          ],
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Consumer<SearchHelper>(
            builder: (context, searchHelper, child) => AppBar(
              leading: SearchHelper.calculatingSearchResults
                  ? IconButton(
                      icon: Icon(Icons.arrow_back),
                      onPressed: () {
                        Provider.of<SearchHelper>(context, listen: false).setSearchStatus(false);
                      },
                    )
                  : null,
              title: !SearchHelper.calculatingSearchResults
                  // AutoSizeText alone was not enough: with no maxLines it will wrap to a second
                  // line inside the AppBar rather than shrink, and with no minFontSize it stops
                  // shrinking at the 12sp default and then clips. On a narrow screen, where the
                  // title competes with the leading icon and the action buttons, that is exactly
                  // where "Aus Phone Towers" ran out of room.
                  ? AutoSizeText(Strings.app_title,
                      maxLines: 1,
                      minFontSize: 9,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.grey))
                  : TextField(
                      cursorColor: Colors.grey[600],
                      controller: _searchTextFilter,
                      decoration: InputDecoration(
                        prefixIcon: Icon(Icons.search, color: Colors.grey[600]),
                        suffixIcon: isShowCancelSearch
                            ? IconButton(
                                icon: Icon(Icons.clear, color: Colors.grey[600]),
                                onPressed: () {
                                  setState(() {
                                    _searchTextFilter.text = '';
                                  });
                                },
                              )
                            : null,
                      ),
                      textInputAction: TextInputAction.search,
                      onSubmitted: (query) {
                        logger.d('search query is $query');
                        // mapControllerOrNull, never the late field: searching must still work
                        // when the map failed to initialise (e.g. a rejected Maps JS API key).
                        handleSearchQuery(mapControllerOrNull, query);
                      },
                    ),
              actions: <Widget>[
                //                Padding(
                //                  padding: const EdgeInsets.symmetric(horizontal: 8),
                //                  child: IconButton(
                //                    icon: Icon(Icons.gps_fixed),
                //                    onPressed: () {},
                //                  ),
                //                ),
                // F4 (UI overhaul port): the filter funnel with an active-filter badge — the
                // filters finally have a visible entry point (the drawer previously had no
                // hamburger and could only be opened by an edge swipe).
                IconButton(
                  icon: Badge.count(
                    count: FilterSheet.activeFilterCount(),
                    isLabelVisible: FilterSheet.activeFilterCount() > 0,
                    child: Icon(Icons.filter_list),
                  ),
                  tooltip: 'Filters',
                  onPressed: () {
                    FilterSheet.show(context).then((_) {
                      if (mounted) setState(() {});
                    });
                  },
                ),
                // F5 (UI overhaul port): Follow GPS is a real toolbar toggle (previously buried
                // in the overflow); Layers opens the map-surface sheet (Calculate Terrain moved
                // there); Search gets a visible entry point in the bar.
                //
                // DELIBERATE DIVERGENCE FROM THE JAVA APP, decided 2026-08-26. The Android app
                // has no Follow GPS button any more: DrivingModeDetector turns Driving Mode on
                // after sustained travel and off after a sustained stop. This app KEEPS the
                // button on purpose.
                //
                // Auto-start needs a permanently running location subscription, and this app has
                // none - _followGpsSubscription exists only WHILE Follow GPS is on, and
                // everything else uses one-shot getLocation() calls, whereas Android's
                // CustomLocationListener receives fixes continuously. Adding an always-on GPS
                // watch here would cost battery whenever the app is open, force the location
                // permission up front, need iOS continuous-location usage strings (and the App
                // Store review attention that draws), and do all of it for iOS and web users who
                // are mostly not driving.
                //
                // So the asymmetry IS the decision, not a gap. Do not re-unify without retaking
                // it.
                IconButton(
                  icon: Icon(MapHelper.followGPS ? Icons.gps_fixed : Icons.gps_off,
                      color: MapHelper.followGPS
                          ? Theme.of(context).colorScheme.primary
                          : null),
                  tooltip: 'Follow GPS',
                  onPressed: () async {
                    await MapBodyState.toggleFollowGPS();
                    if (mounted) setState(() {});
                  },
                ),
                IconButton(
                  icon: Icon(Icons.layers_outlined),
                  tooltip: 'Map Layers',
                  onPressed: () {
                    LayersSheet.show(context, prefs: prefs, showSnackBar: showSnackbar)
                        .then((_) {
                      if (mounted) setState(() {});
                    });
                  },
                ),
                IconButton(
                  icon: Icon(Icons.search),
                  tooltip: 'Search Sites',
                  onPressed: () {
                    Provider.of<SearchHelper>(context, listen: false).setSearchStatus(true);
                  },
                ),
                OptionsMenu(
                  showSnackBar: showSnackbar,
                  onCameraMoveFromLastLocation: onCameraMoveFromLastLocation,
                  takeScreenshot: takeScreenshot,
                ),
              ],
            ),
          ),
        ),
        // F3 (UI overhaul port): the persistent Legend chip.
        Positioned(
          top: _legendChipTop,
          left: 10,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => LegendSheet.show(context),
              child: Container(
                // F7 (accessibility parity port, Android PR java#107): 48dp minimum touch
                // target on the persistent Legend chip.
                constraints: const BoxConstraints(minWidth: 48, minHeight: _legendChipHeight),
                alignment: Alignment.center,
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text('ⓘ Legend',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSecondaryContainer)),
              ),
            ),
          ),
        ),
        // F5 (UI overhaul port): the Driving chip — Follow-GPS state stays visible without
        // mutating the app title.
        if (MapHelper.followGPS)
          Positioned(
            top: 88,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text('⦿ Driving · following GPS',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSecondaryContainer)),
              ),
            ),
          ),
        EntitlementGatedAdBanner(
          adSize: () => AdsHelper().loadedAdSize == null
              ? null
              : Size(
                  AdsHelper().loadedAdSize!.width.toDouble(),
                  AdsHelper().loadedAdSize!.height.toDouble(),
                ),
          adChild: () => AdsHelper().bannerAd == null
              ? null
              : AdWidget(ad: AdsHelper().bannerAd!),
        ),
      ],
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    //Free some memory
    //PurchaseHelper().subscription.cancel();
    // Phone Orientation's heading subscription is only cancelled when the user switches to a
    // different Rotating Map mode; if the widget is torn down while it's still active, cancel it
    // here too so it doesn't leak.
    _compassSubscription?.cancel();
    _compassSubscription = null;
    _compassAvailabilityTimer?.cancel();
    _compassAvailabilityTimer = null;
    if (!kIsWeb) AdsHelper().hideBannerAd();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      // Persist camera position as a single JSON blob (one atomic write) so we
      // can restore it if the OS reclaims memory and cold-restarts the app
      // while backgrounded.
      if (lastCameraPosition != null && _prefsLoaded) {
        SharedPreferencesHelper.setString(
          SharedPreferencesHelper.kCameraPosition,
          encodeCameraPosition(lastCameraPosition!),
          prefs,
        );
      }
    }
    // No camera restore on `resumed`: iOS sends inactive -> resumed WITHOUT paused for Notification
    // Centre, purchase sheets and permission dialogs, so a restore here threw the map back to the
    // last real backgrounding. The cold-restart case is handled in onMapCreated.
  }

  /// Restores the last-saved camera position (persisted above when the app is
  /// paused), used for a cold OS restart (via [onMapCreated]); no longer on resume. Skips restoring when Follow GPS is active, since
  /// live GPS tracking should win over a stale pre-background position.
  ///
  /// Returns the restored position (or null if nothing was restored) so
  /// callers -- notably [askForLocationPermission] -- can tell whether they
  /// need to avoid clobbering it with their own GPS-centering camera move.
  CameraPosition? _restoreCameraIfAvailable() {
    // `prefs` is a late field; it may not be assigned yet on a very early call.
    if (!_prefsLoaded) return null;
    final String storedJson = SharedPreferencesHelper.getString(
        SharedPreferencesHelper.kCameraPosition, prefs);
    final CameraPosition? restored = resolveRestoredCameraPosition(
      storedJson: storedJson.isEmpty ? null : storedJson,
      followGPSActive: MapHelper.followGPS,
    );
    if (restored == null) return null;

    lastCameraPosition = restored;
    mapController.animateCamera(
        CameraUpdate.newLatLngZoom(restored.target, restored.zoom));
    return restored;
  }

  ///********************** Helper methods *************************************

  // Weekly "Support the App" prompt, ported from the Java app's
  // MapsActivity.maybeShowSupportPrompt(). Decision logic lives in SupportPromptHelper
  // (pure, unit-tested); this just wires it to SharedPreferences + navigation.
  Future<void> _maybeShowSupportPrompt() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final int? lastShown = prefs.containsKey(SharedPreferencesHelper.kSupportPromptLastShown)
        ? SharedPreferencesHelper.getInt(
            key: SharedPreferencesHelper.kSupportPromptLastShown, prefs: prefs)
        : null;
    final SupportPromptDecision decision = SupportPromptHelper.decide(
      lastShownMillis: lastShown,
      nowMillis: DateTime.now().millisecondsSinceEpoch,
    );
    if (decision.newLastShownMillis != null) {
      await SharedPreferencesHelper.setInt(
        key: SharedPreferencesHelper.kSupportPromptLastShown,
        value: decision.newLastShownMillis!,
        prefs: prefs,
      );
    }
    if (decision.shouldShow && mounted) {
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const SupportPromptScreen()));
    }
  }

  void _loadNavigationSavedState() async {
    prefs = await SharedPreferences.getInstance();
    _prefsLoaded = true;

    // Saved only; the compass for Phone orientation starts when Follow GPS is turned on, so
    // launch never asks for anything.
    MapBodyState.rotatingMapMode =
        RotatingMapMode.fromIndex(prefs.getInt(SharedPreferencesHelper.krotatingMapMode));

    //Licences
    NavigationMenu.isTelstraVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisTelstraVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleTelcoMarkers(Telco.Telstra, NavigationMenu.isTelstraVisible);
    NavigationMenu.isOptusVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisOptusVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleTelcoMarkers(Telco.Optus, NavigationMenu.isOptusVisible);
    NavigationMenu.isVodafoneVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisVodafoneVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleTelcoMarkers(Telco.Vodafone, NavigationMenu.isVodafoneVisible);
    NavigationMenu.isDenseAirVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisDenseAirVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleTelcoMarkers(Telco.Dense_Air, NavigationMenu.isDenseAirVisible);
    NavigationMenu.isNBNVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisNBNVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleTelcoMarkers(Telco.NBN, NavigationMenu.isNBNVisible);
    NavigationMenu.isOtherVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisOtherVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleTelcoMarkers(Telco.Other, NavigationMenu.isOtherVisible);

    //2G/4G/5G. There is no 3G chip any more: a saved 'is3GVisible' from an older version is
    //ignored, so UMTS is never hidden (see FilterSheet).
    NavigationMenu.is2GVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kis2GVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleTelcoNetwork(NetworkType.GSM, NavigationMenu.is2GVisible);
    NavigationMenu.is4GVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kis4GVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleTelcoNetwork(NetworkType.LTE, NavigationMenu.is4GVisible);
    NavigationMenu.is5GVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kis5GVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleTelcoNetwork(NetworkType.NR, NavigationMenu.is5GVisible);

    //Multiplex type
    NavigationMenu.isNOTLTEVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisNOTLTEVisible,
      prefs: prefs,
    );
    PolygonHelper.displayNotLteMultiplex = NavigationMenu.isNOTLTEVisible;
    NavigationMenu.isFDLTEVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisFDLTEVisible,
      prefs: prefs,
    );
    PolygonHelper.displayFdMultiplex = NavigationMenu.isFDLTEVisible;
    NavigationMenu.isTDLTEVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisTDLTEVisible,
      prefs: prefs,
    );
    PolygonHelper.displayTdMultiplex = NavigationMenu.isTDLTEVisible;
    SiteHelper().refreshSites();

    //Frequencies
    NavigationMenu.isLess700Visible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisLess700Visible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(context, listen: false).toggleFrequencyRange(
      NavigationMenu.isLess700Visible,
      FrequencyRangesHelper.getValue(FrequencyRanges.VERY_LOW),
    );
    NavigationMenu.isBet700_100Visible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisBet700_100Visible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(context, listen: false).toggleFrequencyRange(
      NavigationMenu.isBet700_100Visible,
      FrequencyRangesHelper.getValue(FrequencyRanges.LOW),
    );
    NavigationMenu.isBet1_2Visible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisBet1_2Visible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(context, listen: false).toggleFrequencyRange(
      NavigationMenu.isBet1_2Visible,
      FrequencyRangesHelper.getValue(FrequencyRanges.MEDIUM),
    );
    NavigationMenu.isBet2_3Visible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisBet2_3Visible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(context, listen: false).toggleFrequencyRange(
      NavigationMenu.isBet2_3Visible,
      FrequencyRangesHelper.getValue(FrequencyRanges.HIGH),
    );
    NavigationMenu.isGreater3Visible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisGreater3Visible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(context, listen: false).toggleFrequencyRange(
      NavigationMenu.isGreater3Visible,
      FrequencyRangesHelper.getValue(FrequencyRanges.VERY_HIGH),
    );

    //CityDensities
    NavigationMenu.isMetroVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisMetroVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleCityDensity(NavigationMenu.isMetroVisible, CityDensity.METRO);
    NavigationMenu.isUrbanVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisUrbanVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleCityDensity(NavigationMenu.isUrbanVisible, CityDensity.URBAN);
    NavigationMenu.isSuburbanVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisSuburbanVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleCityDensity(NavigationMenu.isSuburbanVisible, CityDensity.SUBURBAN);
    NavigationMenu.isOpenVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisOpenVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleCityDensity(NavigationMenu.isOpenVisible, CityDensity.OPEN);

    NavigationMenu.signalStrengthSelection = SharedPreferencesHelper.getSignalStrength(
      key: SharedPreferencesHelper.ksignalStrengthSelection,
      prefs: prefs,
    );
    switch (NavigationMenu.signalStrengthSelection) {
      case 0:
        {
          PolygonHelper.polygonSignalStrengthPos = kMaximumSignalStrength;
          break;
        }
      case 1:
        {
          PolygonHelper.polygonSignalStrengthPos = kStrongSignalStrength;
          break;
        }
      case 2:
        {
          PolygonHelper.polygonSignalStrengthPos = kGoodSignalStrength;
          break;
        }
      case 3:
        {
          PolygonHelper.polygonSignalStrengthPos = kWeakSignalStrength;
          break;
        }
    }

    NavigationMenu.isTelcoVisible = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kisTelcoVisible,
      prefs: prefs,
    );
    if (NavigationMenu.isTelcoVisible) {
      NavigationMenu.isTelstraVisible = NavigationMenu.isTelstraVisible;
      NavigationMenu.isOptusVisible = NavigationMenu.isOptusVisible;
      NavigationMenu.isVodafoneVisible = NavigationMenu.isVodafoneVisible;
      NavigationMenu.isDenseAirVisible = NavigationMenu.isDenseAirVisible;
      NavigationMenu.isNBNVisible = NavigationMenu.isNBNVisible;
      NavigationMenu.isOtherVisible = NavigationMenu.isOtherVisible;
      SiteHelper().enableTelcoInUse(true);
    } else {
      NavigationMenu.isTelstraVisible = false;
      NavigationMenu.isOptusVisible = false;
      NavigationMenu.isVodafoneVisible = false;
      NavigationMenu.isDenseAirVisible = false;
      NavigationMenu.isNBNVisible = false;
      NavigationMenu.isOtherVisible = false;
      SiteHelper().disableTelcos();
    }

    NavigationMenu.isRadioVisible = SharedPreferencesHelper.getMenuStatusOtherThanTelco(
      key: SharedPreferencesHelper.kisRadioVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleTelcoMarkers(Telco.Radio, NavigationMenu.isRadioVisible);

    NavigationMenu.isTVVisible = SharedPreferencesHelper.getMenuStatusOtherThanTelco(
      key: SharedPreferencesHelper.kisTVVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleTelcoMarkers(Telco.TV, NavigationMenu.isTVVisible);

    NavigationMenu.isCivilVisible = SharedPreferencesHelper.getMenuStatusOtherThanTelco(
      key: SharedPreferencesHelper.kisCivilVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleTelcoMarkers(Telco.Civil, NavigationMenu.isCivilVisible);

    NavigationMenu.isPagerVisible = SharedPreferencesHelper.getMenuStatusOtherThanTelco(
      key: SharedPreferencesHelper.kisPagerVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleTelcoMarkers(Telco.Pager, NavigationMenu.isPagerVisible);

    NavigationMenu.isCBRSVisible = SharedPreferencesHelper.getMenuStatusOtherThanTelco(
      key: SharedPreferencesHelper.kisCBRSVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleTelcoMarkers(Telco.CBRS, NavigationMenu.isCBRSVisible);

    NavigationMenu.isAviationVisible = SharedPreferencesHelper.getMenuStatusOtherThanTelco(
      key: SharedPreferencesHelper.kisAviationVisible,
      prefs: prefs,
    );
    Provider.of<SiteHelper>(
      context,
      listen: false,
    ).toggleTelcoMarkers(Telco.Aviation, NavigationMenu.isAviationVisible);

    //Options menu
    PolygonHelper.showPolygonBorders = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kshowPolygonBorders,
      prefs: prefs,
    );

    MapHelper().mapMode = SharedPreferencesHelper.getMapMode(
      key: SharedPreferencesHelper.kMapMode,
      prefs: prefs,
    );

    PolygonHelper.drawPolygonsOnClick = SharedPreferencesHelper.getMenuStatus(
      key: SharedPreferencesHelper.kdrawPolygonsOnClick,
      prefs: prefs,
    );

    PolygonHelper.calculateTerrain = SharedPreferencesHelper.getMenuStatusOtherThanTelco(
      key: SharedPreferencesHelper.kcalculateTerrain,
      prefs: prefs,
    );

    setState(() {});
  }

  void onMapCreated(dynamic controllerParam) {
    setState(() {
      mapController = controllerParam;
      mapControllerReady = true;
    });

    // If the app was cold-restarted by the OS while backgrounded, restore the
    // last saved camera position once the map is ready -- BEFORE requesting
    // location permission, so askForLocationPermission() (below) knows to
    // skip its own GPS-centering camera move rather than silently clobbering
    // the just-restored position once its async permission/location lookup
    // resolves.
    final CameraPosition? restored = _restoreCameraIfAvailable();

    askForLocationPermission(skipCameraRecenter: restored != null);
    //    Future.delayed(Duration(seconds: 2),(){
    //      logger.d('after 2 second delay');
    //      askForLocationPermission();
    //    });
  }

  /// Toggle Follow GPS (drive mode). When enabled, the camera is recentred on the device's
  /// location as it moves. Mirrors the Android app's "Follow GPS" toolbar action.
  ///
  /// Each location tick also supplies the map's bearing, folded into the same camera-position
  /// update (target + zoom + bearing together, one call) - this exactly mirrors Android's
  /// CameraHelper.animateFollowGpsCamera(), which is only ever invoked from
  /// CustomLocationListener on a Follow-GPS location update. This means Rotating Map only
  /// actually moves the camera on a Follow-GPS tick; it never rotates the map on its own while
  /// Follow GPS is off.
  static Future<void> toggleFollowGPS() async {
    final MapBodyState? state = currentInstance;
    if (state == null) return;
    MapHelper.followGPS = !MapHelper.followGPS;
    if (MapHelper.followGPS) {
      PermissionStatus permission = await state._locationService.requestPermission();
      if (permission != PermissionStatus.granted) {
        MapHelper.followGPS = false;
        state.showSnackbar(
            message: 'Cannot activate Follow GPS because location permission was not granted!',
            isDismissible: true);
        return;
      }
      if (!await state._locationService.serviceEnabled()) {
        await state._locationService.requestService();
      }
      // A saved Phone orientation mode has no compass listener yet (nothing is started at launch).
      if (rotatingMapMode == RotatingMapMode.phoneOrientation && _compassSubscription == null) {
        _startCompassListening(state, announce: false);
      }
      _followGpsSubscription = state._locationService.onLocationChanged.listen((LocationData location) {
        if (!MapHelper.followGPS) return;
        if (lockMap) return;

        // Cache the GPS course-over-ground for Travel Direction mode. Mirrors Android's
        // CustomLocationListener, which only updates the "direction of travel" bearing while the
        // device is actually moving (speed >= 2 m/s), so it doesn't jitter to 0/garbage while
        // stationary or from GPS noise; otherwise the previous cached bearing is kept.
        if (location.heading != null && (location.speed ?? 0) >= 2) {
          _lastTravelBearing = location.heading;
        }

        final CameraPosition? last = state.lastCameraPosition;
        state.mapController.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(
              target: LatLng(location.latitude, location.longitude),
              zoom: last?.zoom ?? kDefaultZoom,
              tilt: last?.tilt ?? 0,
              bearing: _rotatingMapBearing(fallback: last?.bearing ?? 0),
            ),
          ),
        );
      });
      state.showSnackbar(
          message:
              'GPS is now ON. This mode uses battery faster and keeps the screen centred on your location while you move!');
    } else {
      await _followGpsSubscription?.cancel();
      _followGpsSubscription = null;
      state.showSnackbar(
          message:
              'GPS is now OFF. This will save battery and stop the screen from recentring on your location!');
    }
    // Follow GPS changes the contour display policy and fill opacity. Rebuild every currently
    // displayed site, but the camera remains controlled solely by location updates above.
    PolygonHelper().refreshPolygons(false);
    state.setState(() {});
  }

  /// The bearing to apply on the next Follow-GPS camera update, chosen per the current Rotating
  /// Map mode. Mirrors Android's RotationVectorSensorEventListener.getRotation():
  /// Travel Direction -> cached GPS course, Phone Orientation -> cached compass heading,
  /// Disable Rotation -> [fallback] (i.e. leave the bearing as it currently is).
  static double _rotatingMapBearing({required double fallback}) {
    switch (rotatingMapMode) {
      case RotatingMapMode.travelDirection:
        return _lastTravelBearing ?? fallback;
      case RotatingMapMode.phoneOrientation:
        return _lastCompassHeading ?? fallback;
      case RotatingMapMode.disableRotation:
        return fallback;
    }
  }

  /// Start caching the compass heading for Phone Orientation. Location permission has already been
  /// granted by the caller. [announce] shows the mode snackbar (when the user just chose the mode).
  static void _startCompassListening(MapBodyState state, {required bool announce}) {
    final Stream<CompassEvent>? events = FlutterCompass.events;
    if (events == null) {
      // Mirrors Android's RotationVectorSensorEventListener check for
      // Sensor.TYPE_ROTATION_VECTOR / "Unfortunately, your device has no compass!".
      state.showSnackbar(
          message: 'Unfortunately, your device has no compass!', isDismissible: true);
    } else {
      _lastCompassHeading = null;
      _compassSubscription = events.listen((CompassEvent event) {
        if (rotatingMapMode != RotatingMapMode.phoneOrientation) return;
        if (event.heading != null) _lastCompassHeading = event.heading;
      });
      // flutter_compass has no synchronous "has compass" check (unlike Android's
      // SensorManager.getDefaultSensor() == null), so detect it the way Android's message is
      // surfaced to the user: if no heading has arrived shortly after subscribing, assume
      // there's no usable compass sensor on this device.
      _compassAvailabilityTimer = Timer(const Duration(seconds: 3), () {
        if (rotatingMapMode == RotatingMapMode.phoneOrientation && _lastCompassHeading == null) {
          state.showSnackbar(
              message: 'Unfortunately, your device has no compass!', isDismissible: true);
        }
      });
      state.showSnackbar(
          message: 'Rotating Map: Phone Orientation. While Follow GPS is on, the map will '
              'face where you point the phone.');
    }
  }

  /// Select a Rotating Map mode (Travel Direction / Phone Orientation / Disable Rotation).
  /// Mirrors Android's mutually-exclusive "Rotating Map" submenu
  /// (MapsActivity#onOptionsItemSelected, R.id.travelRotatingMapMenu /
  /// orientationRotatingMapMenu / disableRotatingMapMenu). Requested in #28.
  ///
  /// Selecting a mode does not by itself move the camera - the new bearing is only applied at the
  /// next Follow-GPS location tick (see toggleFollowGPS above), exactly like Android.
  static Future<void> setRotatingMapMode(RotatingMapMode mode) async {
    final MapBodyState? state = currentInstance;
    if (state == null) return;

    // Leaving Phone Orientation: stop listening to the compass, nothing left to cache.
    if (rotatingMapMode == RotatingMapMode.phoneOrientation &&
        mode != RotatingMapMode.phoneOrientation) {
      await _compassSubscription?.cancel();
      _compassSubscription = null;
      _compassAvailabilityTimer?.cancel();
      _compassAvailabilityTimer = null;
      _lastCompassHeading = null;
    }

    rotatingMapMode = mode;

    switch (mode) {
      case RotatingMapMode.travelDirection:
        state.showSnackbar(
            message:
                'Rotating Map: Travel Direction. While Follow GPS is on, the map will face the '
                'direction you are travelling.');
        break;
      case RotatingMapMode.disableRotation:
        state.showSnackbar(
            message: 'Rotating Map: Disabled. The map bearing will no longer be changed '
                'automatically.');
        break;
      case RotatingMapMode.phoneOrientation:
        // flutter_compass relies on CoreLocation on iOS (for true-heading/declination
        // correction), so it still needs location permission even though it isn't reading GPS
        // fixes for the heading itself.
        PermissionStatus permission = await state._locationService.requestPermission();
        if (permission != PermissionStatus.granted) {
          rotatingMapMode = RotatingMapMode.travelDirection;
          state.showSnackbar(
              message:
                  'Cannot use Phone Orientation because location permission was not granted!',
              isDismissible: true);
          state.setState(() {});
          return;
        }
        if (!await state._locationService.serviceEnabled()) {
          await state._locationService.requestService();
        }

        _startCompassListening(state, announce: true);
        break;
    }
    state.setState(() {});
  }

  /// [skipCameraRecenter] is set when a saved camera position was just
  /// restored from SharedPreferences (see [_restoreCameraIfAvailable]) --
  /// in that case we must NOT move the camera to the device's live GPS
  /// location (or the hardcoded default) here, or we'd silently overwrite
  /// the just-restored position.
  Future askForLocationPermission({bool skipCameraRecenter = false}) async {
    //create default Geohash for bathurst
    double lat = kLagLongBathurst.latitude;
    double long = kLagLongBathurst.longitude;
    String geoHash = Geohash.encode(lat, long, codeLength: 5);

    try {
      bool _permission = await _locationService.requestPermission() == PermissionStatus.granted;
      //print("Permission: $_permission");
      if (_permission) {
        bool serviceStatus = await _locationService.serviceEnabled();
        //print("Service status: $serviceStatus");
        if (serviceStatus) {
          //Permission given
          //get actual lat long from actual user's location and download towers for the area
          LocationData location = await _locationService.getLocation();
          //create GeoHash for Actual location
          lat = location.latitude;
          long = location.longitude;
          logger.d("lat $lat and long is $long");
          geoHash = Geohash.encode(lat, long, codeLength: 5);
        } else {
          bool serviceStatusResult = await _locationService.requestService();
          //print("Service status activated after request: $serviceStatusResult");
          if (serviceStatusResult) {
            askForLocationPermission(skipCameraRecenter: skipCameraRecenter);
          }
        }
      } else {
        logger.w('Location permissions were denied by the user!');
        showSnackbar(message: 'Location permissions were denied by the user!', isDismissible: true);
        AnalyticsHelper().log('Location permissions were denied by the user!');
      }
    } on PlatformException catch (e) {
      print(e);
      if (e.code == 'PERMISSION_DENIED') {
        logger.d(e.message);
      } else if (e.code == 'SERVICE_STATUS_ERROR') {
        logger.d(e.message);
      }
    }

    // Lock Map may have been switched on while the location was being found.
    final bool recenter = !skipCameraRecenter && !lockMap;
    if (mounted) {
      setState(() {
        // create marker for location
        Marker marker = Marker(
          markerId: MarkerId("My Location"),
          position: LatLng(lat, long),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
          rotation: 0,
          alpha: 0.50,
          visible: false,
        );

        // add to map overlay
        MapOverlay mapOverlay = MapOverlay(marker: marker);

        // add map overlay to list
        SiteHelper.globalListMapOverlay.add(mapOverlay);

        if (recenter) {
          // move camera to location
          logger.i('moveCamera: $lat, $long');
          mapController.moveCamera(
            CameraUpdate.newCameraPosition(
              CameraPosition(target: LatLng(lat, long), zoom: kDefaultZoom),
            ),
          );
        }
      });
    }

    downloadTowers(geoHash, true);

    if (!skipCameraRecenter) {
      // Saving first camera position as last so that reload everything option menu works.
      if (recenter) {
        lastCameraPosition = CameraPosition(target: LatLng(lat, long), zoom: kDefaultZoom);
      } else {
        lastCameraPosition ??= CameraPosition(target: kLagLongBathurst, zoom: kDefaultZoom);
      }

      // Start loading the first markers
      onCameraMove(lastCameraPosition!);
    }
    // When skipCameraRecenter is true, _restoreCameraIfAvailable() already set
    // lastCameraPosition and kicked off marker loading for the restored
    // position via mapController.animateCamera()'s onCameraMove callback, so
    // there's nothing further to do here.
  }

  ///Download towers information for either bathurst or user's location
  void downloadTowers(String geoHash, bool expandGeohash) {
    //parse json and get all sites
    Telco.values.forEach((telco) {
      // Only get the currently selected ones!
      // TODO Remove Dense Air once ready to go
      if (!SiteHelper.hideTelco.contains(telco) && telco != Telco.Dense_Air) {
        int expansionAmount = 0;
        int recursionDepth = 0;

        // Don't download the same area more than once for a given telco
        if (SiteHelper.downloadedGeohashAlready(geoHash, telco)) {
          // See if any neighbour sites need downloading and fetch them if required also
          fetchNeighbourSites(geoHash: geoHash, telco: telco, expandGeohash: expandGeohash);
        } else {
          //logger.d('mygeoHash doest not exist');
          downloadTowersForSingleTelco(
            telco,
            geoHash,
            requestedGeohashes: [geoHash],
            expansionAmount: expansionAmount,
            recursionDepth: recursionDepth,
            expandGeohash: expandGeohash,
          );
        }
      }
    });
  }

  Future downloadTowersForSingleTelco(
    Telco telco,
    String geoHash, {
    String? nextPageURL,
    List<String> requestedGeohashes = const [],
    required int expansionAmount,
    required int recursionDepth,
    required bool expandGeohash,
  }) async {
    List<MapOverlay> listOfTowersForSingleTeclo = [];

    // RESTify faults an empty _filter VALUE (geohash==) with HTTP 412 ERROR #120,
    // so a blank geohash must skip the request rather than send it.
    if (nextPageURL == null && !RestFilter.isUsableValue(geoHash)) {
      logger.w('downloadTowersForSingleTelco: skipping request — blank geohash for $telco');
      return;
    }

    // logger.d(
    //   'GetSites: ${nextPageURL != null ? nextPageURL : '/towers/${TelcoHelper.getNameForApi(telco)}/?_view=json&_expand=yes&_count=50&_filter=geohash%3D%3D$geoHash'}',
    // );

    //showSnackbar(message: "Downloading ${TelcoHelper.getName(telco)} towers...");

    SiteResponse? rawResponse = await api.getMarkerData(
      nextPageURL != null
          ? nextPageURL
          : '/towers/${TelcoHelper.getNameForApi(telco)}/?_view=json&_expand=yes&_count=50&_filter=geohash%3D%3D$geoHash',
    );

    if (rawResponse == null) {
      // The request failed (timeout, no coverage, bad status). Forget the areas so the next
      // scroll or refresh asks again, instead of leaving them blank for the session.
      SiteHelper.forgetGeohashes(requestedGeohashes, telco);
      final DateTime now = DateTime.now();
      if (_lastServerUnreachableSnackbar == null ||
          now.difference(_lastServerUnreachableSnackbar!) >= const Duration(seconds: 30)) {
        _lastServerUnreachableSnackbar = now;
        if (mounted) showSnackbar(message: 'Server is unreachable!');
      }
      return;
    }

    int totalLatLong = rawResponse.restify?.rows?.length ?? 0;

    //If no data found for this telco then don't do anything
    if (totalLatLong == 0) {
      return;
    }

    // Make sure the authoritative density cells for this region are on their way. One request per
    // level-4 region per session; the table is static. Not awaited: sites must draw immediately,
    // and Site.getCityDensity() prefers DensityLookup the moment it has anything.
    unawaited(GetGeohashDensity.loadFor(geoHash));

    // Fallback only, for the window before geohash_density arrives. This per-telco count is what
    // handed the same street corner a different environment depending on which carrier was being
    // drawn, and a different one again as the user panned.
    CityDensity cityDensity = Site.getCityDensityStatic(totalLatLong);

    //1) Start displaying markers
    for (int i = 0; i <= totalLatLong - 1; i++) {
      //Get the row
      Values? values = rawResponse.restify?.rows?[i].values;

      //Create site from row
      Site site = Site(
        telco: telco,
        cityDensity: cityDensity,
        siteId: values!.siteId!.value,
        name: values.name!.value,
        licensingAreaId: values.licensingAreaId != null
            ? int.parse(values.licensingAreaId!.value)
            : 0,
        latitude: double.parse(values.latitude!.value),
        longitude: double.parse(values.longitude!.value),
        state: values.state!.value,
        postcode: values.postcode!.value,
        elevation: values.elevation!.value,
      );

      Marker marker = Marker(
        markerId: MarkerId(
          "marker_${TelcoHelper.getName(site.telco)}_${site.siteId}_${site.latitude}_${site.longitude}",
        ),
        // title: site.name,
        position: LatLng(site.latitude!, site.longitude!),
        // The per-telco lean is baked into the bitmap (rotated about the pin tip, cropped
        // to the pin's tight bounding box) because google_maps_flutter_web ignores
        // Marker.rotation — co-located telco pins were hiding each other on the web build.
        // The tight crop keeps each pin's TAP TARGET (the whole bitmap rectangle) mostly
        // disjoint from its co-located neighbours; the anchor is wherever the tip sits in
        // the cropped box. rotation stays 0 or mobile would rotate twice.
        icon: BitmapDescriptor.bytes(
          await TelcoHelper.getRotatedIcon(site.telco),
          width: 20 * TelcoHelper.rotatedIconWidthFactor(site.telco),
        ),
        anchor: TelcoHelper.rotatedIconAnchor(site.telco),
        rotation: 0,
        alpha: site.alpha,
        visible: site.shouldBeVisible(),
        // Otherwise the map centres on the pin, Lock Map or not. The panel moves it if it must.
        consumeTapEvents: true,
        onTap: () {
          showCustomInfoWindowAsBottomSheet(context, site);
        },
      );

      //add to map overlay
      MapOverlay mapOverlay = MapOverlay(marker: marker, site: site);

      //add mapoverlay to list
      listOfTowersForSingleTeclo.add(mapOverlay);
    }

    setState(() {
      SiteHelper.globalListMapOverlay.addAll(listOfTowersForSingleTeclo);
    });

    //    Future.delayed(Duration(seconds: 3), () {
    //      logger.d(
    //          "total towers downloaded are ${SiteHelper.globalListMapOverlay.length} and displaying on map are ${SiteHelper.globalListMapOverlay.map((data) => data.marker).toSet().length}");
    //    });

    //Add expansion amount
    expansionAmount = expansionAmount + totalLatLong;

    //2) Download next page towers if exist
    NextPage? nextPage = rawResponse.restify!.nextPage;
    if (nextPage != null) {
      //logger.d("next page exist");
      downloadTowersForSingleTelco(
        telco,
        geoHash,
        requestedGeohashes: requestedGeohashes,
        nextPageURL: nextPage.href,
        expansionAmount: expansionAmount,
        recursionDepth: recursionDepth,
        expandGeohash: expandGeohash,
      );
    } else {
      // Draw the developer mode squares, as required
      if (MapHelper().developerMode) {
        MapHelper().removeDeveloperShapes();
        MapHelper().drawDeveloperShapes();
      }
    }

    //3) Prepare to query for the devices at the site
    String site_ids = "";
    //int siteCounter = 0;
    listOfTowersForSingleTeclo.forEach((MapOverlay mapOverlay) {
      if (mapOverlay.site != null) {
        site_ids = site_ids + 'site_id%3D%3D${mapOverlay.site!.siteId}||';
        //siteCounter++;
      }
    });
    if (site_ids.length > 2) {
      // Trim the last two "||" characters
      site_ids = site_ids.substring(0, site_ids.length - 2);

      // Reduce bandwidth by only downloading required fields
      String fields =
          "sdd_id%2Cdevice_registration_identifier%2Csite_id%2Cfrequency%2Cemission%2Cbandwidth%2Cpolarisation%2Cheight%2Ceirp%2Cantenna_id%2Ccall_sign%2Cazimuth";

      String url = '';

      if (TelcoHelper.isTelecommunications(telco)) {
        fields += "%2Cactive";
        url =
            '/towers/device_details_mobile_${TelcoHelper.getNameForApi(telco)}/?_view=json&_expand=yes&_count=150&_sort=site_id+asc&_fields=$fields&_filter=$site_ids';
      } else {
        url =
            '/towers/device_details_${TelcoHelper.getNameForApi(telco)}/?_view=json&_expand=yes&_count=150&_sort=site_id+asc&_fields=$fields&_filter=$site_ids';
      }

      //logger.d('get device url for site count $siteCounter');
      GetDevices(
        url: url,
        telco: telco,
        listOfTowersForSingleTelco: listOfTowersForSingleTeclo,
        showSnackBar: showSnackbar,
        onTowerInfoChanged: refreshUI,
      ).getDevicesData();
    }

    //4) See if any neighbour sites need downloading and fetch them if required also
    fetchNeighbourSites(
      expansionAmount: expansionAmount,
      recursionDepth: recursionDepth,
      geoHash: geoHash,
      telco: telco,
      expandGeohash: expandGeohash,
    );
  }

  void fetchNeighbourSites({
    int expansionAmount = 0,
    int recursionDepth = 0,
    required String geoHash,
    required Telco telco,
    required bool expandGeohash,
  }) {
    // See if any neighbour sites need downloading and fetch them if required also
    if (expandGeohash &&
        expansionAmount < SiteHelper.EXPANSION_LIMIT &&
        recursionDepth < SiteHelper.RECURSION_LIMIT) {
      final ring = getNeighbourRing(recursionDepth + 1, geoHash, telco);
      String filter = ring.filter.toString();
      if (filter.length > 2) {
        // Trim the last two "||" characters
        filter = filter.substring(0, filter.length - 2);
        // logger.d('neighbour ring is $filter for telco ${TelcoHelper.getName(telco)}');
        // logger.d(
        //   "fetchNeighbourSites: recursionDepth=$recursionDepth + telco= ${TelcoHelper.getName(telco)} +  filter= $filter",
        // );
        String neightbourURL =
            '/towers/${TelcoHelper.getNameForApi(telco)}/?_view=json&_expand=yes&_count=50&_filter=$filter';

        downloadTowersForSingleTelco(
          telco,
          geoHash,
          requestedGeohashes: ring.geohashes,
          nextPageURL: neightbourURL,
          expansionAmount: expansionAmount,
          recursionDepth: recursionDepth + 1,
          expandGeohash: expandGeohash,
        );
      }
    }
  }

  /// Time of the last "Server is unreachable!" snackbar, so a burst of failed downloads (one per
  /// carrier and page) shows it at most once every 30 seconds.
  DateTime? _lastServerUnreachableSnackbar;

  ({StringBuffer filter, List<String> geohashes}) getNeighbourRing(
    int ringNumber,
    String geohash,
    Telco telco,
  ) {
    StringBuffer filter = new StringBuffer();
    final List<String> geohashes = [];

    // Move to the starting position
    for (int i = 0; i < ringNumber; i++) {
      geohash = GeoHashUtil().neighbor(geohash, [1, -1]);
    }

    //logger.d('final geo hash is $geohash for telco is ${telco.name}');

    // Record all the neighbours in a ring shape around the starting geohash
    final int moves = ringNumber * 2;
    final List<List<int>> directions = [
      [0, 1], //Right
      [-1, 0], //Bottom
      [0, -1], //Let
      [1, 0], //Top
    ];
    directions.forEach((List<int> direction) {
      for (int i = 0; i < moves; i++) {
        if (!SiteHelper.downloadedGeohashAlready(geohash, telco)) {
          //Log.d("GetSites", "getNeighbourRing: geohash="+geohash);
          filter.write("geohash%3D%3D" + geohash + "||");
          geohashes.add(geohash);
        }
        geohash = GeoHashUtil().neighbor(geohash, direction);
      }
    });

    return (filter: filter, geohashes: geohashes);
  }

  void showSnackbar({
    required String message,
    Duration duration = const Duration(seconds: 1),
    bool isDismissible = false,
  }) {
    // A blank message renders as a bare blue bar with nothing in it, which reads as a glitch
    // rather than as feedback. Whatever the caller meant to say, saying nothing is better done by
    // not showing the bar at all. (Seen after cancelling a purchase — see PurchaseHelper's
    // PurchaseStatus.canceled branch, which is the specific case that produced it.)
    if (message.trim().isEmpty) {
      return;
    }

    final SnackBar snackBar = SnackBar(
      content: Text(message),
      duration: duration,
      backgroundColor: HexColor('3F51B5').withValues(alpha: 0.8),
      action: isDismissible
          ? SnackBarAction(
              label: Strings.dismiss,
              textColor: Colors.white,
              onPressed: () {
                ScaffoldMessenger.of(
                  context,
                ).hideCurrentSnackBar(reason: SnackBarClosedReason.hide);
              },
            )
          : null,
    );
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(snackBar);
  }

  void showCustomInfoWindowAsBottomSheet(BuildContext context, Site site) {
    // Capture whether this site's coverage is already registered *before* anything below
    // clears it, so a second tap on the same tower toggles its coverage off instead of
    // immediately redrawing it. clearSitePatterns()/queryForSignalPolygon() below unregister
    // the site from PolygonHelper.sitesPolygons as part of clearing it, so checking after
    // clearing would always see "not shown" and redraw unconditionally on every tap.
    final bool siteAlreadyShown = PolygonHelper.sitesPolygons.containsKey(site);

    setState(() {
      //Remove any existing polygons first (unless multi-tower coverage is on, in which
      //case previously-shown polygons should remain rendered alongside the new one)
      //PolygonHelper().globalListPolygons.clear();
      if (!PolygonHelper.multiTowerCoverage) {
        PolygonHelper.globalListPolygons.removeWhere((mapOverlay) {
          return !mapOverlay.polygon!.polygonId.value.contains('developer');
        });
      }
      // Drop this site's labels as well so they don't remain after the polygons are cleared.
      PolygonHelper.labelOverlays.removeWhere((mapOverlay) => mapOverlay.site == site);
    });

    //disableFollowGPS(); //TODO

    // Reset the downloads since last click
    SiteHelper.siteDownloadSinceLastClick.clear();

    // Not switching betten terrain awareness and back
    PolygonHelper.switchingBetweenTerrainAwareness = false;

    // Get site details
    //String name = site.getNameFormatted();

    // Clear existing polygons on clicking the next one (unless multi-tower coverage is on)
    if (!PolygonHelper.multiTowerCoverage) {
      PolygonHelper().clearSitePatterns(false);
    } else if (siteAlreadyShown) {
      // Multi-tower coverage leaves other sites alone, but this site's own coverage still
      // needs to be unregistered/removed so the toggle-off below actually takes effect.
      PolygonHelper().queryForSignalPolygon(site, false, false);
    }

    _settingModalBottomSheet(context, site);

    // Only (re)draw this site's coverage if it wasn't already on screen — tapping an
    // already-shown site's marker toggles its coverage off instead of redrawing it,
    // matching the Android app's behaviour.
    if (PolygonHelper.drawPolygonsOnClick && !siteAlreadyShown) {
      // Draw the signal polygon for this site
      Provider.of<PolygonHelper>(
        context,
        listen: false,
      ).queryForSignalPolygon(site, false, false, showSnackBar: showSnackbar);
    }
  }

  /// Moves the map so [site]'s pin is not left under the panel or the buttons over the map. Not
  /// with Lock Map on, nor with Follow GPS, whose next fix would move it back.
  Future<void> _keepSiteVisibleAboveSheet(Site site, GlobalKey sheetKey) async {
    final GoogleMapController? controller = mapControllerOrNull;
    if (controller == null || lockMap || MapHelper.followGPS) return;
    final ScreenCoordinate pin =
        await controller.getScreenCoordinate(LatLng(site.latitude!, site.longitude!));
    if (!mounted) return;
    final RenderObject? map = context.findRenderObject();
    final RenderObject? sheet = sheetKey.currentContext?.findRenderObject();
    if (map is! RenderBox || sheet is! RenderBox || !sheet.hasSize) return;
    // Only the Android plugin answers in physical pixels.
    final double scale = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? MediaQuery.devicePixelRatioOf(context)
        : 1;
    // The panel is still sliding up, so work out where it will stop.
    final Size screen = MediaQuery.sizeOf(context);
    final Offset mapOrigin = map.localToGlobal(Offset.zero);
    final double sheetLeft = (screen.width - sheet.size.width) / 2 - mapOrigin.dx;
    final double scrollY = SheetMarkerFraming.scrollY(
      markerX: pin.x / scale,
      markerY: pin.y / scale,
      visibleTop: _legendChipTop + _legendChipHeight,
      sheetTop: screen.height - sheet.size.height - mapOrigin.dy,
      sheetLeft: sheetLeft,
      sheetRight: sheetLeft + sheet.size.width,
    );
    if (scrollY == 0) return;
    final CameraUpdate update = CameraUpdate.scrollBy(0, scrollY);
    if (CameraMotion.shouldSkipAnimation(
        disableAnimations: MediaQuery.disableAnimationsOf(context))) {
      await controller.moveCamera(update);
    } else {
      await controller.animateCamera(update);
    }
  }

  /// F1 (UI overhaul port): the site details are a Material bottom sheet (rounded top, drag
  /// handle, capped at 600 px on wide screens per the web-adaptivity contract) instead of a
  /// centre-screen dialog — converging on the Android Phase 1 site sheet.
  void _settingModalBottomSheet(BuildContext context, Site site) {
    AutoSizeGroup sizeGroup = AutoSizeGroup();
    final GlobalKey sheetKey = GlobalKey();
    final Color telcoColor = TelcoHelper.getColor(site.getTelco(), 255);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: BoxConstraints(
          maxWidth: 600,
          maxHeight: MediaQuery.sizeOf(context).height * SheetMarkerFraming.maxSheetFraction),
      builder: (BuildContext bc) {
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _keepSiteVisibleAboveSheet(site, sheetKey));
        // The carrier chip is a tonal wash of the carrier's colour (dark text on the light
        // sheet, light text on the dark one), matching the Android connection card; the raw
        // colour on a 13% wash put Telstra blue at 3:1 on the dark sheet.
        final CarrierTint tint =
            CarrierTint.of(telcoColor, dark: Theme.of(bc).brightness == Brightness.dark);
        return Container(
          key: sheetKey,
          decoration: BoxDecoration(
            color: Theme.of(bc).colorScheme.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: EdgeInsets.fromLTRB(18, 8, 18, 18),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // drag handle — F7 (accessibility parity port, Android PR java#107): purely
                // decorative, excluded from the semantics tree so screen readers don't stop on
                // an unlabelled shape.
                ExcludeSemantics(
                  child: Container(
                    width: 40,
                    height: 5,
                    margin: EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: Theme.of(bc).colorScheme.outline,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                // header: name + telco chip
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        site.getNameFormatted(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(bc).colorScheme.onSurface),
                      ),
                    ),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: tint.chipBg,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        TelcoHelper.getName(site.getTelco()),
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.bold, color: tint.chipFg),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 2),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    '${site.state} ${site.postcode}  ·  Site ${site.siteId}',
                    style: TextStyle(
                        fontSize: 13, color: Theme.of(bc).colorScheme.onSurfaceVariant),
                  ),
                ),
                SizedBox(height: 8.0),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    SitePropertiesTableWidget(
                      data: {
                        'Latitude:': '${site.latitude}',
                        'Longitude:': '${site.longitude}',
                        if (site.elevation!.isNotEmpty) 'Elevation:': '${site.elevation} metres',
                        if (TowerExport.describeHeightRange(
                                site.getDeviceDetailsMobile().map((DeviceDetails d) => d.height)) !=
                            null)
                          'Antenna height:': TowerExport.describeHeightRange(
                              site.getDeviceDetailsMobile().map((DeviceDetails d) => d.height))!,
                        if (site.getDeviceDetailsMobile().isNotEmpty)
                          'City Density:': '${Site.getCityDensityName(site.getCityDensity())}',
                      },
                    ),
                    // Text(
                    //   'Site ID: ${site.siteId}',
                    //   style: Theme.of(context).textTheme.bodySmall,
                    // ),
                    // Text(
                    //   'Latitude: ${site.latitude}',
                    //   style: Theme.of(context).textTheme.bodySmall,
                    // ),
                    // Text(
                    //   'Longitude: ${site.longitude}',
                    //   style: Theme.of(context).textTheme.bodySmall,
                    // ),
                    // if (site.elevation.length > 0) ...[
                    //   Text(
                    //     'Elevation: ${site.elevation}  metres',
                    //     style: Theme.of(context).textTheme.bodySmall,
                    //   ),
                    // ],
                    // if (site.getDeviceDetailsMobile().length > 0) ...[
                    //   Text(
                    //     'Tower Height:  ${getTowerHeightFromDeviceDetails(site.getDeviceDetailsMobile())}  metres',
                    //     style: Theme.of(context).textTheme.bodySmall,
                    //   ),
                    // ],
                    SizedBox(height: 8.0),
                    if (site.getDeviceDetailsMobile().length == 0) ...[
                      AutoSizeText(
                        ' Device data still downloading...',
                        group: sizeGroup,
                        maxLines: 1,
                        minFontSize: 8,
                        maxFontSize: 16,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ] else if (!TelcoHelper.isTelecommunications(site.getTelco())) ...[
                      AutoSizeText(
                        '${TelcoHelper.getName(site.getTelco())} Services',
                        group: sizeGroup,
                        maxLines: 1,
                        minFontSize: 8,
                        maxFontSize: 16,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Table(
                        columnWidths: const {
                          0: FlexColumnWidth(1.0),
                          1: FlexColumnWidth(1.0),
                          2: FlexColumnWidth(1.0),
                          3: FlexColumnWidth(1.0),
                        },
                        children: [
                          TableRow(
                            children: [
                              Align(
                                alignment: AlignmentDirectional.topEnd,
                                child: AutoSizeText(
                                  'Frequency',
                                  group: sizeGroup,
                                  maxLines: 1,
                                  minFontSize: 8,
                                  maxFontSize: 16,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                              Align(
                                alignment: AlignmentDirectional.topEnd,
                                child: AutoSizeText(
                                  'Emission',
                                  group: sizeGroup,
                                  maxLines: 1,
                                  minFontSize: 8,
                                  maxFontSize: 16,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                              Align(
                                alignment: AlignmentDirectional.topEnd,
                                child: AutoSizeText(
                                  'CallSign',
                                  group: sizeGroup,
                                  maxLines: 1,
                                  minFontSize: 8,
                                  maxFontSize: 16,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                              Align(
                                alignment: AlignmentDirectional.topEnd,
                                child: AutoSizeText(
                                  'Capacity',
                                  group: sizeGroup,
                                  maxLines: 1,
                                  minFontSize: 8,
                                  maxFontSize: 16,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                          ...getMoreTableRowsForNonTelco(site),
                        ],
                      ),
                    ] else ...[
                      AutoSizeText(
                        '${TelcoHelper.getName(site.getTelco())} Services',
                        group: sizeGroup,
                        maxLines: 1,
                        minFontSize: 8,
                        maxFontSize: 16,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      SizedBox(height: 8),
                      Table(
                        //border: TableBorder.all(),
                        // Proportional, not fixed pixels. At 60px the frequency column could not
                        // fit "1858 MHz", so the value wrapped onto a second line and the row grew
                        // to two lines tall — and the headings had to be abbreviated to "Freqncy"
                        // and "Bandwth" to fit the same squeeze. Flex widths share whatever the
                        // sheet actually has, so the table works on a small phone and a wide
                        // tablet without a hardcoded number that is wrong on both.
                        columnWidths: const {
                          0: FlexColumnWidth(0.6), // Gen
                          1: FlexColumnWidth(1.4), // Frequency
                          2: FlexColumnWidth(1.3), // Bandwidth
                          3: FlexColumnWidth(0.6), // MIMO
                          4: FlexColumnWidth(0.5), // LTE
                          5: FlexColumnWidth(1.4), // Capacity
                        },
                        children: [
                          TableRow(
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 8.0),
                                child: Align(
                                  alignment: AlignmentDirectional.topStart,
                                  child: AutoSizeText(
                                    'Gen',
                                    group: sizeGroup,
                                    maxLines: 1,
                                    minFontSize: 8,
                                    maxFontSize: 16,
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(right: 8.0),
                                child: Align(
                                  alignment: AlignmentDirectional.topEnd,
                                  child: AutoSizeText(
                                    'Frequency',
                                    group: sizeGroup,
                                    maxLines: 1,
                                    minFontSize: 8,
                                    maxFontSize: 16,
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(right: 8.0),
                                child: Align(
                                  alignment: AlignmentDirectional.topEnd,
                                  child: AutoSizeText(
                                    'Bandwidth',
                                    group: sizeGroup,
                                    maxLines: 1,
                                    minFontSize: 8,
                                    maxFontSize: 16,
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(right: 8.0),
                                child: Align(
                                  alignment: AlignmentDirectional.topEnd,
                                  child: AutoSizeText(
                                    'MIMO',
                                    group: sizeGroup,
                                    maxLines: 1,
                                    minFontSize: 8,
                                    maxFontSize: 16,
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(right: 8.0),
                                child: Align(
                                  alignment: AlignmentDirectional.topEnd,
                                  child: AutoSizeText(
                                    'LTE',
                                    group: sizeGroup,
                                    maxLines: 1,
                                    minFontSize: 8,
                                    maxFontSize: 16,
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                              ),
                              Align(
                                alignment: AlignmentDirectional.topEnd,
                                child: AutoSizeText(
                                  'Capacity',
                                  group: sizeGroup,
                                  maxLines: 1,
                                  minFontSize: 8,
                                  maxFontSize: 16,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                          ...getMoreTableRows(site),
                        ],
                      ),
                    ],
                  ],
                ),
                SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonal(
                        // F7 (accessibility parity port, Android PR java#107): 48dp minimum
                        // touch target on the sheet's action buttons.
                        style: FilledButton.styleFrom(minimumSize: Size(0, 48)),
                        onPressed: () => launchDirections(site),
                        child: AutoSizeText('Directions', maxLines: 1),
                      ),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(minimumSize: Size(0, 48)),
                        onPressed: () => launchURL(site.siteId!),
                        child: AutoSizeText('ACMA ↗', maxLines: 1),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<TableRow> getMoreTableRows(Site site) {
    Map<String, MapEntry<DeviceDetails, bool>> freqToDeviceMapping = site
        .getDeviceDetailsMobileBands();

    AutoSizeGroup sizeGroup = AutoSizeGroup();
    List<TableRow> listOfTableRows = <TableRow>[];

    for (String bandEmission in freqToDeviceMapping.keys) {
      DeviceDetails d = freqToDeviceMapping[bandEmission]!.key;
      //Boolean active = freqToDeviceMapping.get(bandEmission).second;
      NetworkType networkType = d.getNetworkType();
      int mimoCount = site.countNumberAntennaPaths(d);

      TableRow singleTableRow = TableRow(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: AutoSizeText(
                '${NetworkTypeHelper.resolveNetworkToName(networkType)}',
                group: sizeGroup,
                maxLines: 1,
                minFontSize: 8,
                maxFontSize: 16,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: AutoSizeText(
                '${TranslateFrequencies.formatFrequency(d.frequency!, false)}',
                group: sizeGroup,
                maxLines: 1,
                minFontSize: 8,
                maxFontSize: 16,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: AutoSizeText(
                '${TranslateFrequencies.formatBandwidth(d.bandwidth!, false)}',
                group: sizeGroup,
                maxLines: 1,
                minFontSize: 8,
                maxFontSize: 16,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: AutoSizeText(
                '${mimoCount}x',
                group: sizeGroup,
                maxLines: 1,
                minFontSize: 8,
                maxFontSize: 16,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: AutoSizeText(
                '${LteTypeHelper.getFirstTwoChars(d.getLteType())}',
                group: sizeGroup,
                maxLines: 1,
                minFontSize: 8,
                maxFontSize: 16,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: AutoSizeText(
              '${DeviceDetails.formatNetworkSpeed(site.getNetworkCapacity(d))}',
              group: sizeGroup,
              maxLines: 1,
              minFontSize: 8,
              maxFontSize: 16,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      );
      listOfTableRows.add(singleTableRow);
    }

    return listOfTableRows;
  }

  List<TableRow> getMoreTableRowsForNonTelco(Site site) {
    Map<String, MapEntry<DeviceDetails, bool>> freqToDeviceMapping = site
        .getDeviceDetailsMobileBands();

    AutoSizeGroup sizeGroup = AutoSizeGroup();
    List<TableRow> listOfTableRows = <TableRow>[];

    for (String bandEmission in freqToDeviceMapping.keys) {
      DeviceDetails d = freqToDeviceMapping[bandEmission]!.key;
      //Boolean active = freqToDeviceMapping.get(bandEmission).second;
      TableRow singleTableRow = TableRow(
        children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: AutoSizeText(
              '${TranslateFrequencies.formatFrequency(d.frequency!, true)}',
              group: sizeGroup,
              maxLines: 1,
              minFontSize: 8,
              maxFontSize: 16,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: AutoSizeText(
              '${d.emission}',
              group: sizeGroup,
              maxLines: 1,
              minFontSize: 8,
              maxFontSize: 16,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: AutoSizeText(
              '${d.callSign}',
              group: sizeGroup,
              maxLines: 1,
              minFontSize: 8,
              maxFontSize: 16,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: AutoSizeText(
              '${DeviceDetails.formatNetworkSpeed(site.getNetworkCapacity(d))}',
              group: sizeGroup,
              maxLines: 1,
              minFontSize: 8,
              maxFontSize: 16,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      );
      listOfTableRows.add(singleTableRow);
    }

    return listOfTableRows;
  }

  launchURL(String siteId) async {
    final uri = Uri.parse(
        'https://www.acma.gov.au/register-radiocommunication-licences-rrl#/sites/$siteId');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else {
      //throw 'Could not launch $url';
      logger.w('Could not launch url');
    }
  }

  /// F1: opens the platform maps app (or Google Maps on web) pointed at the site.
  launchDirections(Site site) async {
    final uri = Uri.parse('https://maps.google.com/?q=${site.latitude},${site.longitude}');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else {
      logger.w('Could not launch directions url');
    }
  }

  List<Widget> prepareSiteTitleForInfoWindow(String text) {
    AutoSizeGroup sizeGroup = AutoSizeGroup();
    List<Widget> siteTitleDetails = <Widget>[];
    for (String line in text.split(RegExp("\n"))) {
      siteTitleDetails.add(
        AutoSizeText(
          '$line',
          group: sizeGroup,
          maxLines: 1,
          minFontSize: 8,
          maxFontSize: 16,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }
    return siteTitleDetails;
  }

  /// Combine the tower markers with the frequency / technology labels drawn along the outer
  /// signal rings (PolygonHelper.labelOverlays), then bound the result to what's near the
  /// current viewport.
  ///
  /// `SiteHelper.globalListMapOverlay` accumulates every site ever downloaded and is never
  /// pruned, so without a cap this set would grow unboundedly while panning around. On iOS
  /// that eventually exhausts the Google Maps SDK's marker texture atlas and corrupts pin
  /// icons (issue #58, flutter/flutter#172909) — see [selectMarkersForViewport] for the
  /// full rationale.
  Set<Marker> _buildMarkerSet() {
    final List<Marker?> allMarkers = <Marker?>[
      for (final MapOverlay overlay in SiteHelper.globalListMapOverlay) overlay.marker,
      for (final MapOverlay overlay in PolygonHelper.labelOverlays) overlay.marker,
    ];
    return selectMarkersForViewport(
      allMarkers,
      center: lastCameraPosition?.target,
      zoom: lastCameraPosition?.zoom ?? kDefaultZoom,
    );
  }

  void takeScreenshot() {
    widget.screenshotController
        .capture(pixelRatio: 1)
        .then((File image) async {
          logger.d("File Saved to Gallery ${image.path}");
          final String subject = await _buildProblemReportSubject();
          androidMethodChannel.invokeMethod('takeScreenshot', <String, String>{
            'path': onlyPath.basename(image.path),
            'subject': subject,
          });
        })
        .catchError((onError) {
          print(onError);
        });
  }

  /// Gathers the same device/installation identifier and app version this build ships (via
  /// package_info_plus / device_info_plus) and builds the "Report a Problem" email subject with
  /// [ProblemReportHelper.buildSubject] — matching the Java Android app's
  /// `Screenshot.sendMail` subject shape, so a report can be correlated back to its device.
  Future<String> _buildProblemReportSubject() async {
    String? model;
    String? deviceId;
    String? version;
    String? buildNumber;

    try {
      final PackageInfo packageInfo = await PackageInfo.fromPlatform();
      version = packageInfo.version;
      buildNumber = packageInfo.buildNumber;
    } catch (e) {
      logger.e('Failed to read PackageInfo for problem report subject: $e');
    }

    try {
      final DeviceInfoPlugin deviceInfoPlugin = DeviceInfoPlugin();
      if (!kIsWeb && Platform.isAndroid) {
        final AndroidDeviceInfo androidInfo = await deviceInfoPlugin.androidInfo;
        model = androidInfo.model;
        deviceId = androidInfo.id;
      } else if (!kIsWeb && Platform.isIOS) {
        final IosDeviceInfo iosInfo = await deviceInfoPlugin.iosInfo;
        model = iosInfo.utsname.machine;
        deviceId = iosInfo.identifierForVendor;
      }
    } catch (e) {
      logger.e('Failed to read DeviceInfo for problem report subject: $e');
    }

    return ProblemReportHelper.buildSubject(
      model: model,
      deviceId: deviceId,
      version: version,
      buildNumber: buildNumber,
    );
  }
}

class SitePropertiesTableWidget extends StatelessWidget {
  final Map<String, String> data;

  const SitePropertiesTableWidget({Key? key, required this.data}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    AutoSizeGroup sizeGroup = AutoSizeGroup();
    return Table(
      // The label column was a fixed 90px, which is narrower than "City Density:" and
      // "Tower Height:" — both wrapped onto two lines and made the block twice as tall as it
      // needed to be. Proportional widths let the labels have the room they need on any screen.
      columnWidths: const {
        0: FlexColumnWidth(1.0), // label
        1: FlexColumnWidth(1.4), // value
      },
      children: data.entries.map((item) {
        return TableRow(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8.0),
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: AutoSizeText(
                  '${item.key}',
                  group: sizeGroup,
                  maxLines: 1,
                  minFontSize: 8,
                  maxFontSize: 16,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 0),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: AutoSizeText(
                  '${item.value}',
                  group: sizeGroup,
                  maxLines: 1,
                  minFontSize: 8,
                  maxFontSize: 16,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }
}
