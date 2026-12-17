import 'package:ucum/src/internal.dart';

/// A class for handling Fahrenheit units.
class FahrenheitHandler extends SpecialUnitHandler {
  @override
  String getCode() => '[degF]';

  @override
  String getUnits() => 'K'; // Kelvin

  /// 5/9 (Ucum-java 1.0.12: divide works to the digits it is given, so 5 / 9
  /// alone would be 0.6).
  @override
  UcumDecimal getValue() =>
      UcumDecimal.fromString('5.000000000000000000000000').divideInt(9);

  /// Ucum-java 1.0.12: what is added to a [degF] value before it is
  /// multiplied by [getValue] to give kelvin.
  @override
  UcumDecimal getOffset() => UcumDecimal.fromString('459.67', 24);

  @override
  bool hasOffset() => true;
}
