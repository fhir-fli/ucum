import 'package:ucum/src/internal.dart';

/// A class for handling Celsius units.
class CelsiusHandler extends SpecialUnitHandler {
  @override
  String getCode() {
    return 'Cel';
  }

  @override
  String getUnits() {
    return 'K'; // Kelvin
  }

  @override
  UcumDecimal getValue() {
    return UcumDecimal.one();
  }

  /// Ucum-java 1.0.12: what is added to a Cel value before it is
  /// multiplied by [getValue] to give kelvin.
  @override
  UcumDecimal getOffset() => UcumDecimal.fromString('273.15', 24);

  @override
  bool hasOffset() {
    return true;
  }
}
