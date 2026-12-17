import 'package:ucum/src/internal.dart';

/// Abstract class for handling special units in UCUM.
abstract class SpecialUnitHandler {
  /// Used to connect this handler with the case sensitive unit.
  String getCode();

  /// The alternate units to convert to.
  String getUnits();

  /// Get the conversion value.
  UcumDecimal getValue();

  /// Return true if the conversion offset value is not equal to 0.
  bool hasOffset();

  /// The conversion offset: what is added to a value in this unit before it
  /// is multiplied by [getValue] to give it in [getUnits], so
  /// units = (value + offset) * getValue(). For a temperature, the unit's
  /// value at absolute zero, negated: 273.15 for Cel, 459.67 for [degF]
  /// (Ucum-java 1.0.12).
  UcumDecimal getOffset();
}
