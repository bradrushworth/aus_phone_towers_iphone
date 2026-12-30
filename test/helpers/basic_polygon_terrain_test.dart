import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:logger/logger.dart';
import 'package:phonetowers/helpers/network_type_helper.dart';
import 'package:phonetowers/helpers/polygon_helper.dart';
import 'package:phonetowers/helpers/telco_helper.dart';
import 'package:phonetowers/model/device_detail.dart';
import 'package:phonetowers/model/height_distance_pair.dart';
import 'package:phonetowers/model/site.dart';
import 'package:phonetowers/pathloss/terrain_height.dart';
import 'package:phonetowers/restful/get_elevation.dart';
import 'package:phonetowers/restful/get_licenceHRP.dart';

import 'elevation_samples_test.dart' show fullWalk;

/// Estimated coverage in terrain mode must come out exactly as it does when every elevation lookup
/// walks the whole sample map: the faster lookup may change nothing drawn. Mirrors
/// BasicPolygonTerrainTest in the Android app.
class _FullWalkSite extends Site {
  final Map<LatLng, double> all = {};

  _FullWalkSite()
      : super(
            telco: Telco.Optus,
            cityDensity: CityDensity.OPEN,
            siteId: '1',
            latitude: -35.28,
            longitude: 149.13);

  @override
  double getElevation(LatLng latLng) => fullWalk(latLng, all);

  @override
  double getElevationAlongBearing(double bearing, double distanceKm) =>
      getElevation(GetLicenceHRP.travel(getLatLng(), bearing, distanceKm));

  @override
  Set<HeightDistancePair> getHeightsAlongBearingWithDistanceAndBearing(
          double distanceKm, double bearing) =>
      {
        for (final d in GetElevation.SAMPLE_DISTANCES)
          if (d <= distanceKm)
            HeightDistancePair(height: getElevationAlongBearing(bearing, d), distance: d)
      };
}

int _hills(LatLng p) => (500 +
        160 * math.sin(p.latitude * 90) * math.cos(p.longitude * 70) +
        90 * math.sin(p.longitude * 230 + p.latitude * 170))
    .toInt();

/// Gives [site] ground heights at the points a `site_terrain` row covers.
void _addHills(Site site) {
  final LatLng here = site.getLatLng();
  LatLng at(int b, double km) =>
      GetLicenceHRP.travel(here, b * TerrainHeight.bearingStepDegrees, km);
  final profile = [
    for (int b = 0; b < TerrainHeight.bearings; b++)
      [for (final km in GetElevation.SAMPLE_DISTANCES) _hills(at(b, km))]
  ];
  site.applyTerrain(_hills(here), [for (final row in profile) row[9]], profile);
  if (site is _FullWalkSite) {
    site.all[here] = _hills(here).toDouble();
    for (int b = 0; b < TerrainHeight.bearings; b++) {
      for (final km in GetElevation.SAMPLE_DISTANCES) {
        site.all[at(b, km)] = _hills(at(b, km)).toDouble();
      }
    }
  }
}

/// Every ring and shadow hole worked out for one transmitter.
List<(String, double, double)> _coverage(Site site, NetworkType type, int hertz, int azimuth) {
  final device = DeviceDetails(
      networkType: type,
      emission: '20M0W7D',
      frequency: hertz,
      bandwidth: 20000000,
      height: 30,
      azimuth: azimuth,
      eirp: 6760,
      active: '1',
      site: site);
  final rings = List.generate(
      PolygonHelper.getPolygonSignalStrengthPosition() + 1, (_) => <LatLng>[]);
  PolygonHelper.calculateBasicPolygon(device, site, rings);
  return [
    for (int rung = 0; rung < rings.length; rung++) ...[
      for (final p in rings[rung]) ('ring $rung', p.latitude, p.longitude),
      for (final hole in device.terrainHoles(rung))
        for (final p in hole) ('hole $rung', p.latitude, p.longitude),
    ]
  ];
}

void main() {
  final bool terrainBefore = PolygonHelper.calculateTerrain;
  final double incrementBefore = PolygonHelper.polygonBearingIncrement;
  final Level levelBefore = Logger.level;

  setUp(() {
    PolygonHelper.calculateTerrain = true;
    Logger.level = Level.off;
  });
  tearDown(() {
    PolygonHelper.calculateTerrain = terrainBefore;
    PolygonHelper.polygonBearingIncrement = incrementBefore;
    Logger.level = levelBefore;
  });

  test('coverage is the same as with a walk of every sample', () {
    final site = Site(
        telco: Telco.Optus,
        cityDensity: CityDensity.OPEN,
        siteId: '1',
        latitude: -35.28,
        longitude: 149.13);
    final reference = _FullWalkSite();
    _addHills(site);
    _addHills(reference);
    int holePoints = 0;
    for (final increment in [5.0, 2.5, 1.0]) {
      PolygonHelper.polygonBearingIncrement = increment;
      for (int azimuth = 0; azimuth < 360; azimuth += 120) {
        // Several transmitters on ONE site, so the shared heights are exercised too.
        for (final (type, hertz) in [
          (NetworkType.LTE, 778000000),
          (NetworkType.NR, 3550000000),
          (NetworkType.UMTS, 850000000),
        ]) {
          final expected = _coverage(reference, type, hertz, azimuth);
          expect(_coverage(site, type, hertz, azimuth), expected);
          holePoints += expected.where((p) => p.$1.startsWith('hole')).length;
        }
      }
    }
    expect(holePoints, greaterThan(1000),
        reason: 'the hills must cast shadows, or this proves nothing');
  });
}
