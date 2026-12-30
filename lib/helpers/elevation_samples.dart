import 'dart:math' as math;

import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';

/// One site's ground elevation samples, and the nearest sample to any point.
///
/// Terrain-aware coverage asks for the nearest sample thousands of times per transmitter (every
/// bearing, every sample distance), on the main isolate. Each question used to walk the whole
/// map, about 460 entries. The samples are now kept sorted by latitude, so a lookup starts beside
/// the target and stops as soon as the latitude gap alone is wider than the best sample found.
///
/// The answer is exactly what a walk of every sample gives, including which of two equally near
/// samples wins (the first one added). `test/helpers/elevation_samples_test.dart` compares the two.
///
/// Every transmitter on a tower looks along the same bearings at the same distances, so those
/// heights are worked out once per bearing ([along]) and kept until a sample changes.
///
/// Ported from the Java `au.com.bitbot.phonetowers.utilities.ElevationSamples`. Java also counts
/// changes because downloads add samples on other threads; one isolate needs only the reset.
class ElevationSamples {
  final Map<LatLng, double> _samples = {};

  /// Null whenever a sample has changed since the last lookup.
  _Sorted? _sorted;

  int get length => _samples.length;
  bool get isEmpty => _samples.isEmpty;

  double? operator [](LatLng point) => _samples[point];

  void operator []=(LatLng point, double elevationM) {
    _samples[point] = elevationM;
    _sorted = null;
  }

  void addIfAbsent(LatLng point, double elevationM) {
    if (!_samples.containsKey(point)) this[point] = elevationM;
  }

  /// Elevation of the sample nearest to [target], or 0 when there are no samples.
  ///
  /// A degree of longitude covers less ground than a degree of latitude away from the equator (by
  /// `cos(latitude)`), so the longitude gap is scaled before the two are compared: at Canberra
  /// (cos ~0.816) a sample 1 degree of longitude away is nearer in metres than one 0.9 degree of
  /// latitude away. The common Earth-radius factor cancels out and is left off.
  double nearest(LatLng target) => _current.nearest(target);

  /// Elevations nearest to [count] points along [bearing], remembered per bearing. [pointAt] and
  /// [count] must be the same for a bearing on every call. The list is shared: do not write to it.
  List<double> along(double bearing, int count, LatLng Function(int k) pointAt) {
    final _Sorted current = _current;
    return current.byBearing.putIfAbsent(
        bearing, () => [for (int k = 0; k < count; k++) current.nearest(pointAt(k))]);
  }

  _Sorted get _current => _sorted ??= _Sorted(_samples);
}

/// An unchanging copy of the samples in latitude order.
class _Sorted {
  final List<double> _latitudes = [];
  final List<double> _longitudes = [];
  final List<double> _elevations = [];

  /// Each sample's position in the map's order, which settles equal distances.
  final List<int> _order;

  /// Lives and dies with this copy, so a changed sample discards it too.
  final Map<double, List<double>> byBearing = {};

  _Sorted(Map<LatLng, double> samples)
      : _order = List<int>.generate(samples.length, (i) => i) {
    final List<MapEntry<LatLng, double>> entries = samples.entries.toList();
    _order.sort((a, b) => entries[a].key.latitude.compareTo(entries[b].key.latitude));
    for (final int i in _order) {
      _latitudes.add(entries[i].key.latitude);
      _longitudes.add(entries[i].key.longitude);
      _elevations.add(entries[i].value);
    }
  }

  double nearest(LatLng target) {
    final double lonScale = math.cos(target.latitude * math.pi / 180);
    // The first sample at or north of the target.
    int start = 0;
    int end = _latitudes.length;
    while (start < end) {
      final int middle = (start + end) >> 1;
      if (_latitudes[middle] < target.latitude) {
        start = middle + 1;
      } else {
        end = middle;
      }
    }

    double bestSq = double.maxFinite;
    int best = -1;
    // North from the target's latitude, then south. The latitude gap only grows in each direction
    // and is never more than the whole distance, so once it alone is beyond the best sample nothing
    // further that way can win. Equal is not beyond: a tie counts.
    for (int step = 1; step >= -1; step -= 2) {
      for (int i = step > 0 ? start : start - 1; i >= 0 && i < _latitudes.length; i += step) {
        final double dLat = target.latitude - _latitudes[i];
        final double latSq = dLat * dLat;
        if (latSq > bestSq) break;
        final double dLon = (target.longitude - _longitudes[i]) * lonScale;
        final double distanceSq = latSq + dLon * dLon;
        if (distanceSq < bestSq ||
            (distanceSq == bestSq && best >= 0 && _order[i] < _order[best])) {
          bestSq = distanceSq;
          best = i;
        }
      }
    }
    return best < 0 ? 0 : _elevations[best];
  }
}
