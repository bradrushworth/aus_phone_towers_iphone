/// Keeps a tapped tower's pin in view when the site panel slides up over the map. The same rule as
/// the Android app's `helper/SheetMarkerFraming`; `test/helpers/sheet_marker_framing_test.dart`
/// carries its cases. All values are logical pixels from the map's top-left corner.
class SheetMarkerFraming {
  SheetMarkerFraming._();

  /// Room above a pin's tip for its icon.
  static const double iconMargin = 48;

  /// Gap between a pin's tip and the panel.
  static const double bottomMargin = 16;

  /// The most of the screen the panel may take; a longer one scrolls inside.
  static const double maxSheetFraction = 0.6;

  /// How far to scroll the camera down (`CameraUpdate.scrollBy(0, result)`, negative for up) so the
  /// pin sits between [visibleTop], where the buttons over the map end, and [sheetTop].
  ///
  /// Zero when the pin is already clear of both, when it is beside a panel narrower than the
  /// screen, or when the panel leaves no map to move it to. Otherwise the pin goes to the middle.
  static double scrollY({
    required double markerX,
    required double markerY,
    required double visibleTop,
    required double sheetTop,
    required double sheetLeft,
    required double sheetRight,
  }) {
    if (sheetTop <= visibleTop) return 0;
    if (markerX < sheetLeft || markerX > sheetRight) return 0;
    final double bandTop = visibleTop + iconMargin;
    final double bandBottom = sheetTop - bottomMargin;
    if (bandTop > bandBottom) return markerY - (visibleTop + sheetTop) / 2;
    if (markerY >= bandTop && markerY <= bandBottom) return 0;
    return markerY - (bandTop + bandBottom) / 2;
  }
}
