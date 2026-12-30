import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';
import 'package:phonetowers/helpers/let_type_helper.dart';
import 'package:phonetowers/helpers/network_type_helper.dart';
import 'package:phonetowers/helpers/polygon_helper.dart';
import 'package:phonetowers/helpers/site_helper.dart';
import 'package:phonetowers/helpers/telco_helper.dart';
import 'package:phonetowers/helpers/translate_frequencies.dart';
import 'package:phonetowers/model/device_detail.dart';
import 'package:phonetowers/restful/get_elevation.dart';
import 'package:phonetowers/helpers/density_lookup.dart';
import 'package:phonetowers/helpers/elevation_samples.dart';
import 'package:phonetowers/restful/get_licenceHRP.dart';

import '../pathloss/terrain_height.dart';
import 'height_distance_pair.dart';

class Site {
  String? siteId, name;
  int licensingAreaId = 0;
  double? latitude, longitude;
  String? state, postcode, elevation;
  CityDensity? cityDensity;

  bool startedDownloadingElevations = false;
  bool finishedDownloadingElevations = false;

  /// site_terrain.ground_m, once the terrain row has loaded; null until then / when absent.
  int? terrainGroundM;
  /// site_terrain.bearing_median_m parsed (24 bearings at 15 degrees); null until loaded / when
  /// absent.
  List<int>? terrainMedians;
  bool terrainRequested = false;
  bool terrainLoaded = false;

  /// I3 (bead 8uq): completers released by [markTerrainLoaded] / [markElevationsFinished], so
  /// GetLicenceHRP's terrain waits can `await` a future with a timeout instead of polling with
  /// `Future.delayed` in a loop. A site is normally only ever settled once, but
  /// `Completer.complete` throws if called a second time (unlike Java's idempotent
  /// `CountDownLatch.countDown()`), so both mark* methods below guard with `isCompleted` first.
  final Completer<void> _terrainCompleter = Completer<void>();
  final Completer<void> _elevationCompleter = Completer<void>();

  /// Completes once the site_terrain row (or its absence/failure) is settled.
  Future<void> get terrainLoadedFuture => _terrainCompleter.future;

  /// Completes once elevation data (downloaded, absent, or failed) is settled.
  Future<void> get elevationsFinishedFuture => _elevationCompleter.future;

  /// Marks the site_terrain row as settled and releases [terrainLoadedFuture] waiters.
  void markTerrainLoaded() {
    terrainLoaded = true;
    if (!_terrainCompleter.isCompleted) _terrainCompleter.complete();
  }

  /// Marks elevation data as settled and releases [elevationsFinishedFuture] waiters.
  void markElevationsFinished() {
    finishedDownloadingElevations = true;
    if (!_elevationCompleter.isCompleted) _elevationCompleter.complete();
  }

  /// The height the path-loss model is given toward this bearing; see [TerrainHeight].
  double effectiveHeightM(double antennaHeightM, double bearing) =>
      TerrainHeight.effectiveHeightM(antennaHeightM, terrainGroundM, terrainMedians, bearing);

  /// Installs a `site_terrain` row (see `GetSiteTerrain`). With a full 24-group profile the
  /// 24 x 19 samples are fed into [elevations] at the exact points the app would otherwise have
  /// asked Google for, so terrain mode needs no Elevation API call for this site and
  /// GetLicenceHRP's elevation wait is released immediately. Elevations are written directly
  /// (`elevations[latLng] = value`), NOT via [addElevation]'s `addIfAbsent`, so a fresh row
  /// always overwrites whatever a previous Google download (or an earlier row) left behind.
  /// Always sets [terrainLoaded], even with no usable profile (or no row at all — see
  /// GetSiteTerrain.fetch's finally block).
  void applyTerrain(int groundM, List<int> bearingMedianM, List<List<int>>? profileM) {
    terrainGroundM = groundM;
    terrainMedians = bearingMedianM;
    if (profileM != null && profileM.length == TerrainHeight.bearings) {
      final LatLng here = getLatLng();
      elevations[here] = groundM.toDouble();
      for (int b = 0; b < TerrainHeight.bearings; b++) {
        final double bearing = b * TerrainHeight.bearingStepDegrees;
        final List<int> samples = profileM[b];
        for (int k = 0;
            k < GetElevation.SAMPLE_DISTANCES.length && k < samples.length;
            k++) {
          final LatLng point =
              GetLicenceHRP.travel(here, bearing, GetElevation.SAMPLE_DISTANCES[k]);
          elevations[point] = samples[k].toDouble();
        }
      }
      startedDownloadingElevations = true;
      markElevationsFinished();
    }
    markTerrainLoaded();
  }

  // We split sites per telco
  Telco telco;

  // This is all the mobile transmitters on the site per telco. We need it to support concurrency.
  //List<DeviceDetails> deviceDetailsMobile = new CopyOnWriteArrayList<>();
  // This is the elevations of various points
  final ElevationSamples elevations = ElevationSamples();

  // Does this site have an active transmitter?
  bool active = false;

  //double colour;
  late double rotation, alpha;
  late List<DeviceDetails> deviceDetailsMobile;

  Site(
      {required this.telco,
      required this.cityDensity,
      this.siteId,
      this.name,
      this.licensingAreaId = 0,
      this.latitude,
      this.longitude,
      this.state,
      this.postcode,
      this.elevation,
      this.startedDownloadingElevations = false,
      this.finishedDownloadingElevations = false,
      this.active = false}) {
    //this.colour = TelcoHelper.getColour(this.telco);
    this.rotation = TelcoHelper.getRotation(this.telco);
    this.alpha = TelcoHelper.getAlpha(this.telco);
    this.deviceDetailsMobile = [];
  }

  // double getColour() {
  //   return TelcoHelper.getColour(telco);
  // }

  double getRotation() {
    return rotation;
  }

  double getAlpha() {
    return alpha;
  }

  String getIconFullName() {
    return TelcoHelper.getIconFullName(telco);
  }

  String getIconName() {
    return TelcoHelper.getIconName(telco);
  }

  Future<Uint8List> getIcon() {
    return TelcoHelper.getIcon(telco);
  }

  List<DeviceDetails> getDeviceDetailsMobile() {
    return deviceDetailsMobile;
  }

  void appendActive(bool active) {
    if (active) {
      this.active = true;
    }
  }

  // bool hasTechnology(int networkType) {
  //   NetworkType networkGen = CellIdentity.getNetworkGeneration(networkType);
  //   return hasTechnology(networkGen);
  // }

  bool shouldBeVisible() {
    // Keep hidden telcos hidden
    if (SiteHelper.hideTelco.contains(this.getTelco())) {
      return false;
    }

    // Return true for sites where we don't know about the devices
    if (getDeviceDetailsMobile().isEmpty) {
      return false;
    }

    for (DeviceDetails d in getDeviceDetailsMobile()) {
      if (isDeviceVisible(d)) {
        // This site has at least one transmitter we are interested in
        return true;
      }
    }

    // This site has zero transmitters we are interested in
    //Log.i("Site", "shouldBeVisible(): false for site=" + this);
    return false;
  }

  /// True when this transmitter passes the current filters (density, network type, multiplex
  /// and frequency band). Telco hiding is a site-level check in [shouldBeVisible].
  ///
  /// Network type and multiplex describe mobile networks, so they apply to mobile carriers only.
  /// A broadcast, aviation or CB licence classifies as GSM just because its emission's
  /// information type is 'E' (FM 200KF8EHF, AM 18K0A3E), so hiding 2G used to hide every radio
  /// station even with Radio on (user report, 2026-11-25; Android #168). The transmitter-type
  /// switches show or hide those; density and frequency still apply to every transmitter.
  bool isDeviceVisible(DeviceDetails d) {
    if (SiteHelper.hideDensity.contains(d.getRadiationModel())) return false;
    if (TelcoHelper.isTelecommunications(telco)) {
      if (SiteHelper.hideNetworkType.contains(d.getNetworkType())) return false;
      LteType lteType = d.getLteType();
      if (lteType == LteType.NOT_LTE && !PolygonHelper.displayNotLteMultiplex) return false;
      if (lteType == LteType.TD_LTE && !PolygonHelper.displayTdMultiplex) return false;
      if (lteType == LteType.FD_LTE && !PolygonHelper.displayFdMultiplex) return false;
    }
    int frequency = d.frequency! / 1000 ~/ 1000;
    for (List<int> range in SiteHelper.hideFrequency) {
      if (frequency >= range[0] && frequency <= range[1]) return false;
    }
    return true;
  }

  Telco getTelco() {
    return telco;
  }

  String getNameFormatted() {
    String name = "";
    bool newLineNumber = false;
    int tokensSinceSplit = 0;
    List<String> tokens = HtmlEscape().convert(this.name!).split(" ");
    for (int i = 0; i < tokens.length; i++) {
      final numbers = RegExp(r'^[0-9-]+$');
      if (i > 1 && tokensSinceSplit > 1 && !newLineNumber && numbers.hasMatch(tokens[i]) ||
          tokens[i].toLowerCase() == "lot") {
        name += "\n";
        newLineNumber = true;
        tokensSinceSplit = 0;
      } else if (i > 1 && tokensSinceSplit > 1 && tokens[i].toUpperCase() == tokens[i]) {
        name += "\n";
        tokensSinceSplit = 0;
      } else if (i > 0 &&
          (tokens[i - 1].toLowerCase() == "site" || tokens[i - 1].toLowerCase() == "exchange")) {
        name += "\n";
        tokensSinceSplit = 0;
      } else if (tokensSinceSplit >= 4) {
        name += "\n";
        tokensSinceSplit = 0;
      }
      name += tokens[i] + " ";
      tokensSinceSplit++;
    }
    return name.trim();
  }

  static String centerEachLine(String text) {
    final int INFO_WINDOW_TEXT_WIDTH = 38;
    StringBuffer buffer = new StringBuffer();
    List<String> lines = new LineSplitter().convert(text);
    for (String line in lines) {
      String buffedLine = '$line';
      while (buffedLine.length < INFO_WINDOW_TEXT_WIDTH) {
        buffedLine = ' $buffedLine ';
      }
      if (buffedLine.length > INFO_WINDOW_TEXT_WIDTH && buffedLine.startsWith(' ')) {
        buffedLine = buffedLine.substring(1);
      }
      buffer.write(buffedLine);
      buffer.write('\n');
    }
    return buffer.toString();
  }

  LatLng getLatLng() {
    return LatLng(latitude!, longitude!);
  }

  SplayTreeMap<String, MapEntry<DeviceDetails, bool>> getDeviceDetailsMobileBands() {
    SplayTreeMap<String, MapEntry<DeviceDetails, bool>> bands =
        SplayTreeMap<String, MapEntry<DeviceDetails, bool>>();
    for (DeviceDetails d in deviceDetailsMobile) {
      int frequency = d.frequency!;
      //if (rounded) frequency = TranslateFrequencies.roundMobileFrequency(frequency);
      String emission = d.emission!;
      NetworkType networkType = d.getNetworkType();
      // Ensure the key is padded to enable sorting to work correctly
      String key = "" +
          NetworkTypeHelper.resolveNetworkToName(networkType) +
          "_" +
          '$frequency'.padLeft(12, '0') +
          "_" +
          emission;

      // Roll-up multiple transmitters so that if any are active, the frequency is active
      bool active = false;
      if (bands.containsKey(key)) {
        active = bands[key]!.value;
      }
      if (d.isActive()) {
        active = true;
      }

      bands[key] = MapEntry(d, active);
    }
    return bands;
  }

  int countNumberAntennaPaths(DeviceDetails d) {
    int count = countNumberAntennas(d);

    // In the absence of lookup tables on antenna specs, slant transmission indicates
    // two input ports. Important because it indicates twice the bandwidth per antenna
    // (45 deg and -45 deg orientation).
    if (d.isMIMO()) count *= 2;

    // We only care about powers of 2
    count = log2(count).toInt();
    count = math.pow(2, count).toInt();

    return count;
  }

  int countNumberAntennas(DeviceDetails referenceDevice) {
    int targetFreq = referenceDevice.frequency!;
    String targetEmission = referenceDevice.emission!;
    int count = 0;
    for (DeviceDetails d in deviceDetailsMobile) {
      if (d.frequency == targetFreq && d.emission == targetEmission) {
        count++;
      }
    }
    return count;
  }

  int getNetworkCapacity(DeviceDetails d) {
    int count = 1;

    if (d.getNetworkType() != NetworkType.GSM) {
      // Count the number of antennas operating on this frequency at this site
      count = countNumberAntennaPaths(d);
    }
    //Log.d("site", "getNetworkCapacity: count=" + count);

    // MIMO doubles the bandwidth every time you double the antennas
    return d.getAntennaCapacity() * count;
  }

  // How populated is the containing geohash with sites?
  // Geohash length of SiteHelper.GEOHASH_LENGTH is currently 5.
  /// Density from a per-telco site count.
  ///
  /// Retained ONLY as the startup fallback for [getCityDensity] until `geohash_density` loads.
  /// Telstra operates far more sites than Vodafone everywhere, so this handed the same street
  /// corner a different environment depending on which carrier was drawn — the defect the density
  /// table exists to fix.
  @Deprecated('Use DensityLookup.forPoint; this is the pre-load fallback only')
  static CityDensity getCityDensityStatic(int numSitesInGeohash) {
    // Calibrated against real Australian CBD site counts (per-telco per geohash-5 cell):
    // Sydney/Melbourne CBDs reach 150+; Perth/Adelaide/Brisbane/Canberra 25-149;
    // residential/outer-suburban 4-24; rural 0-3. Matches the Android app's thresholds.
    if (numSitesInGeohash >= 150) return CityDensity.METRO;
    if (numSitesInGeohash >= 25) return CityDensity.URBAN;
    if (numSitesInGeohash >=  4) return CityDensity.SUBURBAN;
    return CityDensity.OPEN;
  }

  /// This site's propagation environment.
  ///
  /// Resolved from the authoritative `geohash_density` table by the site's OWN position, so every
  /// carrier gets the same answer for the same place. The value passed to the constructor is only a
  /// fallback for the window before that table has loaded — without it the first sites drawn would
  /// all read OPEN and their coverage would be drawn far too large.
  CityDensity? getCityDensity() {
    if (DensityLookup.size > 0 && latitude != null && longitude != null) {
      return DensityLookup.forPoint(latitude!, longitude!);
    }
    return cityDensity;
  }

  void setCityDensity(int numSitesInGeohash) {
    cityDensity = getCityDensityStatic(numSitesInGeohash);
  }

  static String getCityDensityName(CityDensity? density) {
    switch (density) {
      case CityDensity.METRO:
        return 'Metro';
      case CityDensity.URBAN:
        return 'Urban';
      case CityDensity.MEDIUM:
        return 'Medium';
      case CityDensity.SUBURBAN:
        return 'Suburban';
      case CityDensity.OPEN:
        return 'Open';
      default:
        return 'Unknown';
    }
  }

  void addElevation(LatLng latLng, double elevation) {
    elevations.addIfAbsent(latLng, elevation);
  }

  Set<HeightDistancePair> getHeightsAlongBearing(double bearing) {
    return getHeightsAlongBearingWithDistanceAndBearing(
      GetElevation.SAMPLE_DISTANCES[GetElevation.SAMPLE_DISTANCES.length - 1],
      bearing,
    );
  }

  Set<HeightDistancePair> getHeightsAlongBearingWithDistanceAndBearing(
      double distanceKm, final double bearing) {
    final Set<HeightDistancePair> heightToDistance = {};
    final List<double> heights = _sampleHeights(bearing);
    for (int i = 0;
        i < GetElevation.SAMPLE_DISTANCES.length && GetElevation.SAMPLE_DISTANCES[i] <= distanceKm;
        i++) {
      double distance = GetElevation.SAMPLE_DISTANCES[i];
      final double sampleHeight = heights[i];

      heightToDistance.add(new HeightDistancePair(height: sampleHeight, distance: distance));
      //Log.d("Site", "getHeightsAlongBearing(): sampleHeight="+sampleHeight+" distance="+distance);
    }
    return heightToDistance;
  }

  double getElevation(LatLng latLng) => elevations.nearest(latLng);

  /// Elevation [distanceKm] away along [bearing]: what [getElevation] gives for that point, but
  /// shared between transmitters when the distance is one of the sampled ones.
  double getElevationAlongBearing(double bearing, double distanceKm) {
    final int k = GetElevation.SAMPLE_DISTANCES.indexOf(distanceKm);
    return k >= 0
        ? _sampleHeights(bearing)[k]
        : getElevation(GetLicenceHRP.travel(getLatLng(), bearing, distanceKm));
  }

  /// Elevation at each of [GetElevation.SAMPLE_DISTANCES] along [bearing].
  List<double> _sampleHeights(double bearing) => elevations.along(
      bearing,
      GetElevation.SAMPLE_DISTANCES.length,
      (k) => GetLicenceHRP.travel(getLatLng(), bearing, GetElevation.SAMPLE_DISTANCES[k]));

  @override
  // Define that two persons are equal if their SSNs are equal
  bool operator ==(site) {
    return ((site as Site).siteId == siteId && site.getTelco() == this.getTelco());
  }

  @override
  int get hashCode => toString().hashCode;

  @override
  String toString() {
    return '$siteId($telco)';
  }
}
