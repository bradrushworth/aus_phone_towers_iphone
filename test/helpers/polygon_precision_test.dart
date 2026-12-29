import 'package:flutter_test/flutter_test.dart';
import 'package:phonetowers/helpers/polygon_helper.dart';

void main() {
  test('nothing saved draws at Medium, not Low', () {
    expect(PolygonHelper.precisionIncrement(null), PolygonHelper.kPolygonPrecisionMedium);
  });

  test('each saved choice gets its own step', () {
    expect(PolygonHelper.precisionIncrement(0), PolygonHelper.kPolygonPrecisionLow);
    expect(PolygonHelper.precisionIncrement(1), PolygonHelper.kPolygonPrecisionMedium);
    expect(PolygonHelper.precisionIncrement(2), PolygonHelper.kPolygonPrecisionHigh);
  });
}
