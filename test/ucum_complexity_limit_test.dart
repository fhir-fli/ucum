// Ucum-java 1.0.11 UcumComplexityLimitTests and the UcumDecimalTests it
// added, ported. Java's testRegexSearchTimesOut is not here: Dart's RegExp
// can't be interrupted, so one runaway evaluation can't be stopped (the
// search checks its deadline between evaluations only).
@Timeout(Duration(seconds: 60))
library;

import 'package:test/test.dart';
import 'package:ucum/ucum.dart';

String _repeat(String unit, int count, [String sep = '']) {
  final b = StringBuffer(unit);
  for (var i = 1; i < count; i++) {
    b
      ..write(sep)
      ..write(unit);
  }
  return b.toString();
}

void main() {
  final ucumService = UcumService();

  void expectRejected(String unit) {
    expect(
      () => ucumService.getCanonicalUnits(unit),
      throwsA(isA<UcumException>()),
    );
    expect(ucumService.validate(unit), isNotNull);
  }

  void expectShort(String? msg) {
    expect(msg, isNotNull);
    expect(msg!.length, lessThan(1000), reason: 'message is ${msg.length}');
  }

  String messageOf(void Function() f) {
    try {
      f();
    } on UcumException catch (e) {
      return e.message;
    } on Object catch (e) {
      // Java's IllegalArgumentException is an ArgumentError here.
      expect(e, isA<ArgumentError>());
      return (e as ArgumentError).message.toString();
    }
    fail('expected an exception');
  }

  group('UcumComplexityLimitTests', () {
    test('large exponents', () {
      expectRejected('km2000000000');
      expectRejected('km100000');
      expectRejected('km400');
      expectRejected('km31');
      expectRejected('km-31');
      expectRejected('km99999999999'); // doesn't fit in an int
    });

    test('too many components', () {
      expectRejected(_repeat('Ym', 21, '.'));
      expectRejected(_repeat('2', 21, '.'));
    });

    test('total exponent too large', () {
      expectRejected(_repeat('Ym24', 10, '.'));
      expectRejected('Ym30.Ym30.Ym');
      expectRejected(_repeat('Ym3', 21, '/'));
    });

    test('nesting too deep', () {
      expectRejected('(((((((((((m)))))))))))');
    });

    test('realistic units still work', () {
      expect(ucumService.validate('10*23'), isNull);
      expect(ucumService.validate('10*-24'), isNull);
      expect(ucumService.validate('10*12/L'), isNull);
      expect(ucumService.getCanonicalUnits('km30'), 'm30');
      expect(ucumService.getCanonicalUnits('km-30'), 'm-30');
      expect(ucumService.getCanonicalUnits(_repeat('Ym', 20, '.')), 'm20');
      expect(ucumService.getCanonicalUnits('Ym30.Ym30'), 'm60');
      expect(ucumService.getCanonicalUnits('((((((((((m))))))))))'), 'm');
    });

    test('too many terms', () {
      // Each annotation or stray '/' is a level of recursion in the parser.
      expectRejected(_repeat('{a}', 100000));
      expectRejected('m${_repeat('{a}', 100000)}');
      expectRejected('m${_repeat('/', 100000)}m');
      expectRejected(_repeat('{a}', 51));
    });

    test('long tokens are cheap', () {
      for (var i = 0; i < 10; i++) {
        expect(ucumService.validate(_repeat('a', 200000)), isNotNull);
        expect(ucumService.validate('[${_repeat('a', 200000)}]'), isNotNull);
        expect(ucumService.validate(_repeat('1', 200000)), isNotNull);
        expect(ucumService.validate('+${_repeat('1', 200000)}'), isNotNull);
      }
      expect(ucumService.validate('{${_repeat('a', 1000000)}}'), isNull);
    });

    test('validate edge cases', () {
      expect(ucumService.validate(null), isNotNull);
      expect(ucumService.validate('{abc'), contains('unterminated annotation'));
      expect(ucumService.validate('{aé}'), contains('non-ascii'));
      expect(ucumService.validate('{a}'), isNull);
      expect(ucumService.validate('m{a}'), isNull);
    });

    test('huge values', () {
      expect(
        () => ucumService.convert(
          UcumDecimal.fromString('1e300000000'),
          'm',
          'km',
        ),
        throwsA(isA<UcumException>()),
      );
      expect(
        ucumService
            .convert(UcumDecimal.fromString('1e1000'), 'm', 'km')
            .comparesTo(UcumDecimal.fromString('1e997')),
        0,
      );
      final p = ucumService.divideBy(
        Pair(
          value: UcumDecimal.fromString('1.${_repeat('1', 200000)}'),
          unit: 'm',
        ),
        Pair(value: UcumDecimal.fromString('3'), unit: 's'),
      );
      // The dividend is rounded to 40 1s first.
      expect(
        p.value.asScientific(),
        '3.703703703703703703703703703703703703703e-1',
      );
      expect(p.unit, 'm.s-1');
    });

    test('regex search', () {
      expect(ucumService.search(null, 'meter', true), hasLength(1));
      expect(ucumService.search(null, '.*meter.*', true), hasLength(5));
      expect(
        messageOf(() => ucumService.search(null, '[', true)),
        contains('is not valid'),
      );
    });

    test('error messages are truncated', () {
      final big = _repeat('a', 200000);
      expectShort(ucumService.validate(big));
      expectShort(ucumService.validate('m.$big'));
      expectShort(ucumService.validate('{$big'));
      expectShort(ucumService.validate('m/${_repeat('{a}', 100000)}'));
      expectShort(ucumService.validateInProperty('m', big));
      expectShort(ucumService.validateCanonicalUnits('m', big));
      expectShort(messageOf(() => ucumService.getCanonicalUnits(big)));
      expectShort(
        messageOf(
          () => ucumService.convert(
            UcumDecimal.fromInt(1),
            'm',
            's.${_repeat('s', 200000)}',
          ),
        ),
      );
      expectShort(
        messageOf(() => UcumDecimal.fromString('${_repeat('1', 200000)}x')),
      );
      expectShort(messageOf(() => ucumService.search(null, '[$big', true)));
    });
  });

  group('a unit that starts with a solidus, inside a product or quotient', () {
    // UCUM §7 ■3: a leading '/' is a unary inverse, allowed only at the
    // start of the whole expression. Found by the CQL suite's
    // Quantity_mul_q_q_diff: 2 'm' * 10 '/d'.
    test('multiply', () {
      final p = ucumService.multiply(
        Pair(value: UcumDecimal.fromInt(2), unit: 'm'),
        Pair(value: UcumDecimal.fromInt(10), unit: '/d'),
      );
      expect(p.unit, 'm.s-1');
      expect(
        p.value.roundedTo(8).asUcumDecimal(),
        '0.00023148148',
      );
    });

    test('divide', () {
      final p = ucumService.divideBy(
        Pair(value: UcumDecimal.fromInt(2), unit: 'm'),
        Pair(value: UcumDecimal.fromInt(10), unit: '/d'),
      );
      expect(p.unit, 'm.s');
      // Ucum-java 1.0.12 gives this for 2 'm' / 10 '1/d' (the inverse of
      // a day is rounded to 31 digits on the way).
      expect(p.value.asUcumDecimal(), '17280.000000000000000000000000006');
    });

    test('the joined unit is still refused when written by hand', () {
      expect(ucumService.validate('m./d'), isNotNull);
      expect(ucumService.validate('/d'), isNull);
    });
  });

  test('ValidatedQuantity reads a leading + (CQL ToQuantity format)', () {
    final q = ValidatedQuantity.fromString("+10 'A'");
    expect(q.value.asUcumDecimal(), '10');
    expect(q.unit, 'A');
    expect(
      () => UcumDecimal.fromString('+10'),
      throwsA(isA<UcumException>()),
    );
  });

  group('review findings', () {
    UcumDecimal d(String s) => UcumDecimal.fromString(s);

    test('a pattern cannot escape the whole-name match', () {
      for (final pattern in ['a)|(b', 'm)|(.*']) {
        expect(
          () => ucumService.search(null, pattern, true),
          throwsArgumentError,
        );
      }
    });

    test('leading zeros from addition are not counted as digits', () {
      expect(d('0e50').add(d('1.5')).multiply(d('2')).asUcumDecimal(), '3');
      expect(
        d('0e45').add(d('123.456')).multiply(d('2')).asUcumDecimal(),
        '246.912',
      );
      expect(d('999').subtract(d('-0e23')).asUcumDecimal(), '999');
      expect(d('0e3').add(d('0')).asUcumDecimal(), '0');
      expect(d('0.0').add(d('0.00')).asUcumDecimal(), '0.00');
    });

    test('divide by zero names the number', () {
      expect(
        () => d('7.0').divide(d('0')),
        throwsA(
          isA<UcumException>().having(
            (e) => e.message,
            'message',
            contains('Attempt to divide 7.0 by zero'),
          ),
        ),
      );
    });
  });

  group('addition and subtraction of small numbers', () {
    // Not from Ucum-java: subtraction threw "Unhandled" when the decimal
    // point sat left of the first digit (0.05 - 0.0025), and Ucum-java
    // 1.0.12's addition throws on 0.001 + 0.001. Checked against exact
    // arithmetic on 3,900 pairs when this was fixed.
    String sub(String a, String b) => UcumDecimal.fromString(a)
        .subtract(UcumDecimal.fromString(b))
        .asUcumDecimal();
    String add(String a, String b) => UcumDecimal.fromString(a)
        .add(UcumDecimal.fromString(b))
        .asUcumDecimal();

    test('subtract', () {
      expect(sub('0.05', '0.0025'), '0.0475');
      expect(sub('0.001', '0.001'), '0.000');
      expect(sub('0.0025', '0.05'), '-0.0475');
      expect(sub('1.5e-3', '2e-4'), '0.0013');
      expect(sub('100', '0.001'), '99.999');
    });

    test('add', () {
      expect(add('0.001', '0.001'), '0.002');
      expect(add('-0.05', '0.0025'), '-0.0475');
      expect(add('0.05', '-0.0025'), '0.0475');
    });
  });

  group('UcumDecimalTests (Ucum-java 1.0.11)', () {
    test('multiply precision limit', () {
      final saved = UcumDecimal.multiplyPrecisionLimit;
      try {
        expect(saved, UcumDecimal.defaultPrecisionLimit);
        // Magnitude costs nothing, and the digits are capped at the limit.
        var v = UcumDecimal.fromString('1.000000000000000000000000000000');
        final avogadro = UcumDecimal.fromString('6.0221367e23');
        for (var i = 0; i < 30; i++) {
          v = v.multiply(avogadro);
        }
        expect(
          v.asScientific(),
          '2.468984069618747601428495970122185171141e713',
        );

        UcumDecimal.multiplyPrecisionLimit = 5;
        expect(
          UcumDecimal.fromString('99999')
              .multiply(UcumDecimal.fromString('99999'))
              .asScientific(),
          '9.9998e9',
        );
        // 299997 carries into a new digit.
        expect(
          UcumDecimal.fromString('99999')
              .multiply(UcumDecimal.fromString('3'))
              .asUcumDecimal(),
          '300000',
        );
        expect(
          UcumDecimal.fromString('1.23456')
              .multiply(UcumDecimal.fromString('10.0000'))
              .asUcumDecimal(),
          '12.346',
        );
        expect(
          UcumDecimal.fromString('2')
              .multiply(UcumDecimal.fromString('3'))
              .asUcumDecimal(),
          '6',
        );
        expect(
          () => UcumDecimal.multiplyPrecisionLimit = 0,
          throwsArgumentError,
        );
      } finally {
        UcumDecimal.multiplyPrecisionLimit = saved;
      }
    });

    test('divide precision limit', () {
      final saved = UcumDecimal.dividePrecisionLimit;
      try {
        expect(saved, UcumDecimal.defaultPrecisionLimit);
        // The limit is the digits calculated beyond the length of the
        // operands; the result is then rounded to the operands' precision.
        expect(
          UcumDecimal.fromString('1.0', 60)
              .divide(UcumDecimal.fromString('3.0', 60))
              .asUcumDecimal(),
          '0.3333333333333333333333333333333333333333333',
        );
        UcumDecimal.dividePrecisionLimit = 5;
        expect(
          UcumDecimal.fromString('1.0', 60)
              .divide(UcumDecimal.fromString('3.0', 60))
              .asUcumDecimal(),
          '0.33333333',
        );
        // Operands (7 digits) are rounded to 5 first.
        expect(
          UcumDecimal.fromString('1.000000')
              .divide(UcumDecimal.fromString('3.000000'))
              .asUcumDecimal(),
          '0.33333',
        );
        // Limited by operand precision.
        expect(
          UcumDecimal.fromString('1.000')
              .divide(UcumDecimal.fromString('3.000'))
              .asUcumDecimal(),
          '0.3333',
        );
        expect(
          UcumDecimal.fromString('1')
              .divide(UcumDecimal.fromString('4'))
              .asUcumDecimal(),
          '0.25',
        );
        expect(
          () => UcumDecimal.dividePrecisionLimit = 0,
          throwsArgumentError,
        );
      } finally {
        UcumDecimal.dividePrecisionLimit = saved;
      }
    });

    test('invalid strings', () {
      for (final s in [
        '',
        '-',
        '.',
        '1.',
        '--1',
        '1.2.3',
        '1e',
        '1e-',
        ' 1',
        '1 ',
        '٣',
        '1٣',
        '1e٣',
        '1e99999999999',
      ]) {
        expect(
          () => UcumDecimal.fromString(s),
          throwsA(isA<UcumException>()),
          reason: "'$s' should not be a valid decimal",
        );
      }
    });

    test('exponent limit', () {
      expect(UcumDecimal.fromString('1e1000').asScientific(), '1e1000');
      expect(UcumDecimal.fromString('1e-1000').asScientific(), '1e-1000');
      expect(UcumDecimal.fromString('15e999').asScientific(), '1.5e1000');
      for (final s in [
        '1e1001',
        '1e-1002',
        '1e300000000',
        '1e2147483647',
        '1.5e2147483647', // used to overflow to 0.15
      ]) {
        expect(
          () => UcumDecimal.fromString(s),
          throwsA(isA<UcumException>()),
          reason: s,
        );
      }
    });

    test('isWholeNumber', () {
      for (final s in [
        '0',
        '1',
        '10',
        '1000',
        '1e3',
        '1.5e3',
        '1e-3',
        '0.0',
        '0.5',
        '1.0',
        '1.50',
        '12.5',
        '-3',
        '-3.5',
        '1.23e1',
        '1.23e2',
        '0.000123',
      ]) {
        final d = UcumDecimal.fromString(s);
        expect(d.isWholeNumber(), !d.asUcumDecimal().contains('.'), reason: s);
      }
    });

    test('long numbers are cheap', () {
      final ones = '1.${_repeat('1', 200000)}';
      final sevens = '1.${_repeat('7', 200000)}';
      // 3 / (16/9) = 27/16
      expect(
        UcumDecimal.fromString('3')
            .divide(UcumDecimal.fromString(sevens))
            .asScientific(),
        '1.687500000000000000000000000000000000000e0',
      );
      // The dividend is rounded to 40 1s first.
      expect(
        UcumDecimal.fromString(ones)
            .divide(UcumDecimal.fromString('3'))
            .asScientific(),
        '3.703703703703703703703703703703703703703e-1',
      );
      expect(
        UcumDecimal.fromString(ones)
            .multiply(UcumDecimal.fromString('2'))
            .asScientific(),
        '2.222222222222222222222222222222222222222e0',
      );
      // Leading zeros.
      expect(
        UcumDecimal.fromString('0.${_repeat('0', 200000)}1').asScientific(),
        '1e-200001',
      );
      expect(
        UcumDecimal.fromString('${_repeat('0', 200000)}1').asUcumDecimal(),
        '1',
      );
    });
  });
}
