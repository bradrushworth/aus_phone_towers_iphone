import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:phonetowers/helpers/elevation_samples.dart';

/// Mirrors ElevationSamplesTest in the Android app.
const LatLng _canberra = LatLng(-35.3081, 149.1244);

/// Every sample, in the map's order, first of equals wins: the answer the fast lookup must give.
double fullWalk(LatLng target, Map<LatLng, double> samples) {
  final double lonScale = math.cos(target.latitude * math.pi / 180);
  double shortestSq = double.maxFinite;
  double elevation = 0;
  samples.forEach((point, value) {
    final double dLat = target.latitude - point.latitude;
    final double dLon = (target.longitude - point.longitude) * lonScale;
    final double distanceSq = dLat * dLat + dLon * dLon;
    if (distanceSq < shortestSq) {
      shortestSq = distanceSq;
      elevation = value;
    }
  });
  return elevation;
}

void main() {
  test('matches the full walk on scattered samples', () {
    final random = math.Random(1);
    final samples = ElevationSamples();
    final all = <LatLng, double>{};
    for (int i = 0; i < 460; i++) {
      final p = LatLng(_canberra.latitude + (random.nextDouble() - 0.5) * 0.3,
          _canberra.longitude + (random.nextDouble() - 0.5) * 0.36);
      samples[p] = i.toDouble();
      all[p] = i.toDouble();
    }
    for (int i = 0; i < 5000; i++) {
      final target = LatLng(_canberra.latitude + (random.nextDouble() - 0.5) * 0.5,
          _canberra.longitude + (random.nextDouble() - 0.5) * 0.5);
      expect(samples.nearest(target), fullWalk(target, all));
    }
  });

  // Exact binary fractions make two samples exactly as near as each other on most lookups. They
  // are added in a shuffled order so "first added" is not the same thing as "furthest south".
  test('picks the same sample as the full walk when several are equally near', () {
    final grid = [
      for (int row = -8; row <= 8; row++)
        for (int column = -8; column <= 8; column++) LatLng(-35 + row / 64, 149 + column / 64)
    ]..shuffle(math.Random(2));
    final samples = ElevationSamples();
    final all = <LatLng, double>{};
    for (int i = 0; i < grid.length; i++) {
      samples[grid[i]] = i.toDouble();
      all[grid[i]] = i.toDouble();
    }
    int ties = 0;
    for (int row = -18; row <= 18; row++) {
      for (int column = -18; column <= 18; column++) {
        final target = LatLng(-35 + row / 128, 149 + column / 128);
        if (row.isOdd || column.isOdd) ties++;
        expect(samples.nearest(target), fullWalk(target, all), reason: 'row $row column $column');
      }
    }
    expect(ties, greaterThan(1000));
  });

  test('scales longitude by cos(latitude), so the nearest in metres wins', () {
    // 1.0 degree of longitude is about 90.8 km here and 0.9 degree of latitude about 100.2 km.
    // Comparing raw degrees (0.9 < 1.0), as this app used to, picks the farther sample.
    final samples = ElevationSamples();
    samples[LatLng(_canberra.latitude, _canberra.longitude + 1.0)] = 111;
    samples[LatLng(_canberra.latitude + 0.9, _canberra.longitude)] = 222;
    expect(samples.nearest(_canberra), 111);
  });

  test('is zero with no samples', () {
    expect(ElevationSamples().nearest(_canberra), 0);
  });

  test('a sample added or replaced after a lookup is used', () {
    final samples = ElevationSamples();
    final near = LatLng(_canberra.latitude + 0.05, _canberra.longitude);
    samples[LatLng(_canberra.latitude + 0.1, _canberra.longitude)] = 1;
    expect(samples.nearest(_canberra), 1);
    samples.addIfAbsent(near, 2);
    expect(samples.nearest(_canberra), 2);
    samples.addIfAbsent(near, 9);
    expect(samples.nearest(_canberra), 2, reason: 'addIfAbsent keeps the first height');
    samples[near] = 3;
    expect(samples.nearest(_canberra), 3);
  });

  test('heights along a bearing are worked out once until a sample changes', () {
    final samples = ElevationSamples();
    samples[_canberra] = 10;
    int asked = 0;
    LatLng north(int k) {
      asked++;
      return LatLng(_canberra.latitude + 0.01 * k, _canberra.longitude);
    }

    expect(samples.along(0, 3, north), [10, 10, 10]);
    expect(samples.along(0, 3, north), [10, 10, 10]);
    expect(asked, 3, reason: "the second transmitter must reuse the first one's heights");

    samples[LatLng(_canberra.latitude + 0.02, _canberra.longitude)] = 20;
    expect(samples.along(0, 3, north), [10, 10, 20]);
  });
}
