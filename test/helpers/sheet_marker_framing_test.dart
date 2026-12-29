import 'package:flutter_test/flutter_test.dart';
import 'package:phonetowers/helpers/sheet_marker_framing.dart';

/// The cases of the Android app's SheetMarkerFramingTest. The buttons end at 100 and the panel
/// starts at 500, so a pin may sit from 148 to 484, with its middle at 316.
void main() {
  double scroll(double x, double y,
          {double sheetTop = 500, double left = 0, double right = 400}) =>
      SheetMarkerFraming.scrollY(
          markerX: x,
          markerY: y,
          visibleTop: 100,
          sheetTop: sheetTop,
          sheetLeft: left,
          sheetRight: right);

  test('a pin already in view stays put', () {
    expect(scroll(200, 300), 0);
    expect(scroll(200, 148), 0);
    expect(scroll(200, 484), 0);
  });

  test('a pin under the panel or the buttons goes to the middle of the map left', () {
    expect(scroll(200, 700), 700 - 316);
    expect(scroll(200, 485), 485 - 316);
    expect(scroll(200, 120), 120 - 316);
  });

  test('a pin beside a panel narrower than the screen is not covered', () {
    expect(scroll(100, 700, left: 150, right: 250), 0);
    expect(scroll(200, 700, left: 150, right: 250), 700 - 316);
  });

  test('a strip too thin for the margins still gets the pin in its middle', () {
    expect(scroll(200, 700, sheetTop: 140), 700 - 120);
  });

  test('nothing moves when the panel leaves no map', () {
    expect(scroll(200, 700, sheetTop: 100), 0);
  });
}
