import 'package:ucum/src/internal.dart'; // Import for File operations

/// Main public entry point of the UCUM library (a process-wide singleton).
///
/// Wraps the parse -> convert -> compose pipeline behind high-level
/// operations: [validate], [convert], [isComparable], [isEqual], [multiply],
/// [divideBy], [analyse], [search], and the FHIR-facing leniency helper
/// [resolveCommonUnit]. Backed by an in-memory [UcumModel] and the special
/// unit handler [Registry].
class UcumService {
  /// Returns the shared [UcumService] singleton.
  factory UcumService() => _ucumService;

  UcumService._();

  static final UcumService _ucumService = UcumService._();

  /// The HL7 OID that identifies the UCUM code system.
  static const String ucumOid = '2.16.840.1.113883.6.8';

  /// In-memory catalogue of every prefix, base unit, and defined unit.
  final UcumModel model = UcumModel();

  /// Registry of handlers for non-linear (special) units such as Celsius.
  Registry handlers = Registry();

  /// Identifies the UCUM essence data backing this service, e.g.
  /// 'UCUM specification 2.2, revision N/A (2024-06-17)'. Parity with
  /// Ucum-java's ucumIdentification(); the raw fields are available as
  /// [ucumEssenceVersion], [ucumEssenceRevision], [ucumEssenceRevisionDate].
  String ucumIdentification() =>
      'UCUM specification $ucumEssenceVersion, revision '
      '$ucumEssenceRevision ($ucumEssenceRevisionDate)';

  static final List<String> _synonymKeysByLength = commonUnitSynonyms.keys
      .toList()
    ..sort((a, b) => b.length.compareTo(a.length));

  /// Resolves a human-friendly unit string to strict UCUM, following
  /// ucum-lhc's substitution contract: input that is already valid UCUM is
  /// returned unchanged; otherwise known synonym tokens ('mcg', 'hours',
  /// 'inch' — see [commonUnitSynonyms]) are substituted on word boundaries
  /// and the result is returned if it now validates. Returns null when no
  /// resolution to valid UCUM exists.
  ///
  /// [validate] itself stays spec-strict; call this when you want the
  /// lenient behavior and can surface the substitution to the caller.
  String? resolveCommonUnit(String unit) {
    if (unit.isEmpty) {
      return null;
    }
    if (validate(unit) == null) {
      return unit;
    }
    var candidate = unit;
    for (final key in _synonymKeysByLength) {
      candidate = candidate.replaceAll(
        RegExp('\\b${RegExp.escape(key)}\\b', caseSensitive: false),
        commonUnitSynonyms[key]!,
      );
    }
    if (candidate != unit && validate(candidate) == null) {
      return candidate;
    }
    return null;
  }

  /// Builds a standardized "invalid argument" message naming the [method],
  /// the offending [param], and the reason [msg]. Used as the failure text
  /// for the argument assertions throughout this class.
  String paramError(String method, String param, String msg) {
    return 'UcumService.$method.$param is not acceptable: $msg';
  }

  /// Searches the [model] for concepts of the given [kind] matching [text],
  /// interpreting [text] as a regular expression when [isRegex] is true.
  List<UcumConcept> search(ConceptKind? kind, String text, bool isRegex) {
    assert(
      text.isNotEmpty,
      paramError('search', 'text', 'must not be null or empty'),
    );
    return Search().doSearch(model, kind, text, isRegex);
  }

  /// Self-checks the loaded [model], returning a list of human-readable
  /// problems found in the essence data (empty when the data is internally
  /// consistent).
  List<String> validateUCUM() {
    return UcumValidator(model: model, handlers: handlers).validate();
  }

  /// The set of distinct physical properties (e.g. 'length', 'mass') across
  /// all defined units in the [model].
  Set<String> getProperties() {
    final result = <String>{};
    for (final unit in model.definedUnits) {
      result.add(unit.property);
    }
    return result;
  }

  /// Spec-strict validation of a UCUM unit string: returns null when [unit]
  /// parses as valid UCUM, otherwise the error message explaining why it did
  /// not.
  String? validate(String? unit) {
    // Not an assertion: callers rely on validate() to report bad input
    // (Ucum-java 1.0.11).
    if (unit == null) {
      return 'unit must not be null';
    }
    try {
      ExpressionParser(model).parse(unit);
      return null;
    } on Exception catch (e) {
      return _errorMessage(e);
    }
  }

  /// The message of [e] for a validate method: as UcumService.validate in
  /// the Java reference, any parse failure is the unit's problem and comes
  /// back as the message.
  String _errorMessage(Exception e) =>
      e is UcumException ? e.message : e.toString();

  /// Validates that [unit] belongs to the named physical [property] (e.g.
  /// 'length', 'concentration'). Returns an empty string on success, or an
  /// explanatory message when [unit] resolves to a different property.
  String validateInProperty(String unit, String property) {
    assert(
      unit.isNotEmpty,
      paramError('validate', 'unit', 'must not be null or empty'),
    );
    assert(
      property.isNotEmpty,
      paramError(
        'validateInProperty',
        'property',
        'must not be null or empty',
      ),
    );

    try {
      final term = ExpressionParser(model).parse(unit);
      final can = Converter(model, handlers, unitsOnly: true).convert(term);
      final cu = ExpressionComposer().composeCanonical(can, false);
      if (can.units.length == 1) {
        if (property == can.units[0].base.property) {
          return '';
        } else {
          return 'unit ${Utilities.truncate(unit)} is of the property type '
              '${can.units[0].base.property} ($cu), not '
              '${Utilities.truncate(property)} as required.';
        }
      }
      // Defined special case
      if (property == 'concentration' && (cu == 'g/L' || cu == 'mol/L')) {
        return '';
      }
      return 'unit ${Utilities.truncate(unit)} has the base units $cu, and '
          'are not from the property ${Utilities.truncate(property)} as '
          'required.';
    } on Exception catch (e) {
      return _errorMessage(e);
    }
  }

  /// Validates that [unit] canonicalizes to exactly the expected [canonical]
  /// base-unit form. Returns an empty string on match, or a message stating
  /// the actual canonical form otherwise.
  String validateCanonicalUnits(String unit, String canonical) {
    assert(
      unit.isNotEmpty,
      paramError('validate', 'unit', 'must not be null or empty'),
    );
    assert(
      canonical.isNotEmpty,
      paramError(
        'validateCanonicalUnits',
        'canonical',
        'must not be null or empty',
      ),
    );

    try {
      final term = ExpressionParser(model).parse(unit);
      final can = Converter(model, handlers, unitsOnly: true).convert(term);
      final cu = ExpressionComposer().composeCanonical(can, false);
      if (canonical != cu) {
        return 'unit ${Utilities.truncate(unit)} has the base units $cu, not '
            '${Utilities.truncate(canonical)} as required.';
      }
      return '';
    } on Exception catch (e) {
      return _errorMessage(e);
    }
  }

  /// Produces a human-readable description of [unit] by parsing it and
  /// rendering the formal structure of its terms (e.g. 'gram / deciliter').
  /// Returns '(unity)' for the empty/dimensionless unit.
  String analyse(String unit) {
    if (Utilities.noString(unit)) {
      return '(unity)';
    }
    assert(
      checkStringParam(unit),
      paramError('analyse', 'unit', 'must not be null or empty'),
    );
    final term = ExpressionParser(model).parse(unit);
    return FormalStructureComposer().compose(term);
  }

  /// Whether [unit] uses a special unit: one on a non-ratio scale, such as
  /// `Cel`, `[degF]` or `[pH]`, converted by a function rather than a factor
  /// (UCUM §21 ■1, §23 ■1: marked in the tables, here `isSpecial`). A unit
  /// defined in terms of a special unit counts too. The FHIRPath and CQL
  /// specifications refuse arithmetic on such quantities (FHIRPath, Math:
  /// "Attempting to operate on quantities with invalid or "special" units
  /// will result in empty"; CQL reference, Add: "... will result in a
  /// null"), and engines use this to decide it. The empty unit is not
  /// special. Throws [UcumException] if [unit] does not parse.
  bool isSpecialUnit(String unit) {
    if (Utilities.noString(unit)) {
      return false;
    }
    return _termHasSpecial(ExpressionParser(model).parse(unit), <String>{});
  }

  bool _termHasSpecial(Term? term, Set<String> seen) {
    for (var t = term; t != null; t = t.term) {
      final comp = t.comp;
      if (comp is Term && _termHasSpecial(comp, seen)) {
        return true;
      }
      if (comp is Symbol) {
        final unit = comp.unit;
        if (unit is DefinedUnit) {
          if (unit.isSpecial ?? false) {
            return true;
          }
          final def = unit.value.unit;
          if (def != null && def.isNotEmpty && seen.add(unit.code)) {
            if (_termHasSpecial(ExpressionParser(model).parse(def), seen)) {
              return true;
            }
          }
        }
      }
    }
    return false;
  }

  /// Returns the canonical (base-unit) string form of [unit], e.g. 'mg/dL'
  /// becomes 'g/L'-equivalent base units. Throws [UcumException] if [unit]
  /// cannot be parsed or converted.
  String getCanonicalUnits(String unit) {
    final u = _unity(unit);
    try {
      final term = ExpressionParser(model).parse(u);
      return ExpressionComposer().composeCanonical(
        Converter(model, handlers, unitsOnly: true).convert(term),
        false,
      );
    } on UcumException catch (e) {
      throw UcumException(
        'Error processing ${Utilities.truncate(u)}: ${e.message}',
      );
    }
  }

  /// In arithmetic (canonical forms, conversion, multiplication...), no unit
  /// is unity: '' is '1'. validate() and the other checks don't accept it -
  /// it is not a valid unit (Ucum-java 1.0.11).
  static String _unity(String unit) => Utilities.noString(unit) ? '1' : unit;

  /// A unit ready to be joined into a larger term: [_unity], and a leading
  /// solidus written as `1/`. UCUM §7 ■3 makes a leading `/` a unary
  /// inverse, and its grammar allows it only at the start of the whole
  /// expression (`<main-term> ::= "/" <term> | <term>`), so `m./d` and
  /// `m/(/d)` are not valid; `m.1/d` and `m/(1/d)` are. Not in Ucum-java
  /// 1.0.12, whose multiply and divideBy fail on a unit such as `/d`.
  static String _operand(String unit) {
    final u = _unity(unit);
    return u.startsWith('/') ? '1$u' : u;
  }

  /// Returns every non-special defined unit whose canonical form equals the
  /// canonical base-unit [code] — i.e. all the named units measuring that
  /// same physical quantity.
  List<DefinedUnit> getDefinedForms(String code) {
    assert(
      checkStringParam(code),
      paramError('getDefinedForms', 'code', 'must not be null or empty'),
    );
    final result = <DefinedUnit>[];
    for (final unit in model.definedUnits) {
      if (!(unit.isSpecial ?? false) && code == getCanonicalUnits(unit.code)) {
        result.add(unit);
      }
    }
    return result;
  }

  /// Whether [s] is a usable (non-empty) string argument.
  bool checkStringParam(String s) {
    return s.isNotEmpty;
  }

  /// Canonicalizes a value+unit [Pair], returning a new [Pair] whose unit is
  /// the base-unit form and whose value has been scaled accordingly. Bare
  /// affine special units (Cel, [degF]) are routed through their ratio scale
  /// (K) so temperature Pairs can be canonicalized despite having no
  /// multiplicative canonical form.
  Pair getCanonicalForm(Pair value) {
    var v = value;
    if (Utilities.noString(v.unit)) {
      v = Pair(value: v.value, unit: _unity(v.unit));
    }

    // A temperature on a scale with an offset (Cel, [degF], [degRe]), alone:
    // in kelvin first (Ucum-java 1.0.12).
    final offset = _offsetHandler(v.unit);
    if (offset != null) {
      return getCanonicalForm(
        Pair(
          value: _fromOffsetUnit(offset, v.value),
          unit: offset.getUnits(),
        ),
      );
    }

    final term = ExpressionParser(model).parse(v.unit);
    final c = Converter(model, handlers).convert(term);
    Pair p;
    p = Pair(
      value: v.value.multiply(c.value),
      unit: ExpressionComposer().composeCanonical(c, false),
    );
    if (v.value.isWholeNumber()) {
      p.value.checkForCouldBeWholeNumber();
    }
    return p;
  }

  /// Converts a numeric [value] from [sourceUnit] to [destUnit], returning
  /// the converted value. Affine special units (Cel, [degF]) are converted
  /// through their ratio scale (K). Throws [UcumException] when the two units
  /// do not share a canonical form (are not convertible).
  UcumDecimal convert(UcumDecimal value, String sourceUnit, String destUnit) {
    final source = _unity(sourceUnit);
    final dest = _unity(destUnit);

    if (source == dest) {
      return value;
    }

    // Temperatures on scales with an offset (Cel, [degF], [degRe]): through
    // kelvin (Ucum-java 1.0.12). A unit with an offset inside a larger one
    // (Cel/h) can't take a value: the Converter throws.
    final srcOffset = _offsetHandler(source);
    final dstOffset = _offsetHandler(dest);
    if (srcOffset != null || dstOffset != null) {
      var v = value;
      var src = source;
      if (srcOffset != null) {
        v = _fromOffsetUnit(srcOffset, v);
        src = srcOffset.getUnits();
      }
      UcumDecimal res;
      if (dstOffset != null) {
        final k = _atWorkingPrecision(convert(v, src, dstOffset.getUnits()));
        res = k.divide(dstOffset.getValue()).subtract(dstOffset.getOffset());
      } else {
        res = convert(v, src, dest);
      }
      if (value.isWholeNumber()) {
        res.checkForCouldBeWholeNumber();
      }
      return res;
    }

    final srcTerm = ExpressionParser(model).parse(source);
    final dstTerm = ExpressionParser(model).parse(dest);
    final src = Converter(model, handlers).convert(srcTerm);
    final dst = Converter(model, handlers).convert(dstTerm);
    final s = ExpressionComposer().composeCanonical(src, false);
    final d = ExpressionComposer().composeCanonical(dst, false);

    if (s != d) {
      throw UcumException(
        'Unable to convert between units ${Utilities.truncate(source)} and '
        '${Utilities.truncate(dest)} as they '
        'do not have matching canonical forms ($s and $d respectively)',
      );
    }

    final canValue = value.multiply(src.value);
    final res = canValue.divide(dst.value);

    if (value.isWholeNumber()) {
      res.checkForCouldBeWholeNumber();
    }

    return res;
  }

  /// Divides the [dividend] quantity by the [divisor] quantity, composing a
  /// `dividend/divisor` unit (parenthesizing compound operands) and returning
  /// the canonicalized result [Pair].
  Pair divideBy(Pair dividend, Pair divisor) {
    String wrap(String u) => u.contains('/') || u.contains('*') ? '($u)' : u;
    final unit =
        '${wrap(_operand(dividend.unit))}/${wrap(_operand(divisor.unit))}';
    final res = Pair(value: dividend.value.divide(divisor.value), unit: unit);
    return getCanonicalForm(res);
  }

  /// A friendlier display of [code] with the UCUM square-bracket markers
  /// (used for non-metric/customary codes such as `[in_i]`) stripped out.
  String getCommonDisplay(String code) {
    return code.replaceAll('[', '').replaceAll(']', '');
  }

  /// Whether [units1] and [units2] measure the same dimension, i.e. share a
  /// canonical base-unit form and so can be converted between each other.
  bool isComparable(String units1, String units2) {
    final u1 = getCanonicalUnits(units1);
    final u2 = getCanonicalUnits(units2);
    return u1 == u2;
  }

  /// The handler of a unit that is a special unit with an offset from zero
  /// (Cel, [degF], [degRe]) and nothing else, or null (Ucum-java 1.0.12).
  SpecialUnitHandler? _offsetHandler(String code) {
    final h = handlers.get(code.trim());
    return (h != null && h.hasOffset()) ? h : null;
  }

  /// A value in a unit with an offset, in the handler's units:
  /// (value + offset) * factor (Ucum-java 1.0.12).
  ///
  /// Not as Ucum-java 1.0.12, which works at the value's own precision: the
  /// value's significant figures count from the unit's zero, not from
  /// absolute zero, so Java rounds the kelvin value of 98.6 [degF] to
  /// 310 K and gives 36.85 Cel. Here the value is carried at 24 digits
  /// (as the converter carries unit factors), which gives 37.
  /// The product is rounded to those 24 digits: [degF]'s factor 5/9 is
  /// itself only good to 24, and the digits past them are noise
  /// (0 [degF] gave 255.372222222222222222222242652 K).
  UcumDecimal _fromOffsetUnit(SpecialUnitHandler handler, UcumDecimal value) =>
      _atWorkingPrecision(value)
          .add(handler.getOffset())
          .multiply(handler.getValue())
          .roundedTo(_workingPrecision);

  static const int _workingPrecision = 24;

  /// [value] carried at 24 significant digits, so a temperature on an offset
  /// scale doesn't lose digits when it moves to or from kelvin.
  static UcumDecimal _atWorkingPrecision(UcumDecimal value) =>
      value.precision < _workingPrecision
          ? UcumDecimal.fromString(value.asUcumDecimal(), _workingPrecision)
          : value;

  /// Multiplies the two quantities [o1] and [o2], composing an `o1.o2` unit
  /// and returning the canonicalized product [Pair]. Wraps any failure in a
  /// [UcumException].
  Pair multiply(Pair o1, Pair o2) {
    try {
      final resultValue = o1.value.multiply(o2.value);
      final resultCode = '${_operand(o1.unit)}.${_operand(o2.unit)}';
      final result = Pair(value: resultValue, unit: resultCode);
      return getCanonicalForm(result);
    } catch (e) {
      throw UcumException(e.toString());
    }
  }

  /// Whether [validatedQuantity]'s unit resolves to valid UCUM (directly or
  /// via a known common-unit synonym).
  bool isValid(ValidatedQuantity validatedQuantity) =>
      resolveCommonUnit(validatedQuantity.unit) != null;

  /// Quantity equality with unit conversion. Because the operands are
  /// [ValidatedQuantity]s (the lenient, FHIR-facing type), common synonyms
  /// are resolved first ('1 inch' == '2.54 cm'); the String-based APIs
  /// ([validate], [convert], [isComparable]) remain spec-strict.
  bool isEqual(ValidatedQuantity value1, ValidatedQuantity value2) {
    final u1 = resolveCommonUnit(value1.unit);
    final u2 = resolveCommonUnit(value2.unit);
    if (u1 == null || u2 == null || !isComparable(u1, u2)) {
      return false;
    }
    final converted = convert(value2.value, u2, u1);
    return value1.value.equalsValue(converted);
  }
}
