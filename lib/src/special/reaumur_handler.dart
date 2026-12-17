import 'package:ucum/src/internal.dart';

/// [degRe]: 5/4 K, with 0 °Ré at 273.15 K (Ucum-java 1.0.12
/// ReaumurHandler).
class ReaumurHandler extends SpecialUnitHandler {
  @override
  String getCode() => '[degRe]';

  @override
  String getUnits() => 'K';

  @override
  UcumDecimal getValue() =>
      UcumDecimal.fromString('1.250000000000000000000000');

  @override
  UcumDecimal getOffset() => UcumDecimal.fromString('218.52', 24);

  @override
  bool hasOffset() => true;
}
