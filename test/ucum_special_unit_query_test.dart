import 'package:test/test.dart';
import 'package:ucum/ucum.dart';

/// UcumService.isSpecialUnit: UCUM §21 ■1 special units (non-ratio scales,
/// marked in the tables), used by the FHIRPath and CQL engines to refuse
/// arithmetic on them.
void main() {
  final ucum = UcumService();

  test('special units and expressions using them', () {
    for (final u in [
      'Cel',
      '[degF]',
      '[degRe]',
      '[pH]',
      'B',
      'dB',
      'Np',
      'mCel',
      'Cel/h',
      "[p'diop]",
      'bit_s',
      '10.Cel',
      '(Cel)',
    ]) {
      expect(ucum.isSpecialUnit(u), isTrue, reason: u);
    }
  });

  test('proper units are not special', () {
    for (final u in [
      '',
      '1',
      'K',
      'mK',
      'm',
      'cm',
      'mg',
      'mg/dL',
      '/min',
      '[in_i]',
      '%',
      'mm[Hg]',
      '[iU]/L',
      '{tablets}',
      'kg/m2',
      '[degR]',
      'a',
      'mo',
    ]) {
      expect(ucum.isSpecialUnit(u), isFalse, reason: u);
    }
  });

  test('every table unit answers, and the table-marked ones are special', () {
    var special = 0;
    final unparsed = <String>[];
    for (final d in ucum.model.definedUnits) {
      final bool s;
      try {
        s = ucum.isSpecialUnit(d.code);
      } on UcumException {
        unparsed.add(d.code);
        continue;
      }
      if (d.isSpecial ?? false) {
        expect(s, isTrue, reason: d.code);
        special++;
      }
    }
    expect(
      special,
      ucum.model.definedUnits
          .where((d) => (d.isSpecial ?? false) && !unparsed.contains(d.code))
          .length,
    );
    expect(special, greaterThan(10));
    // The one table unit the parser rejects, as Ucum-java 1.0.12 does
    // ("The unit '[m' is unknown"): a '/' inside brackets.
    expect(unparsed, ['[m/s2/Hz^(1/2)]']);
  });

  test('a unit that does not parse throws', () {
    expect(() => ucum.isSpecialUnit('m/'), throwsA(isA<UcumException>()));
  });
}
