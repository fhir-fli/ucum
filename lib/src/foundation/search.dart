import 'package:ucum/src/internal.dart';

/// Free-text and regex search across the concepts held in a [UcumModel].
class Search {
  /// Ucum-java 1.0.11 RegexTimeout.DEFAULT_TIMEOUT: one deadline for all the
  /// evaluations of a search.
  static const Duration regexTimeout = Duration(milliseconds: 500);

  /// Searches [model] for concepts matching [text], optionally restricted to a
  /// single [kind] (null searches prefixes, base units, and defined units).
  /// When [isRegex] is true [text] is a regular expression that must match
  /// the whole of a name, code or property; otherwise it is a
  /// case-insensitive substring.
  ///
  /// Throws an [ArgumentError] when [isRegex] and [text] is not a valid
  /// regular expression, or the search takes longer than [regexTimeout]
  /// (Ucum-java 1.0.11). Java checks the deadline inside the regular
  /// expression engine; Dart's RegExp can't be interrupted, so here it is
  /// checked before each evaluation.
  List<UcumConcept> doSearch(
    UcumModel model,
    ConceptKind? kind,
    String text,
    bool isRegex,
  ) {
    final regex = isRegex ? _RegexDeadline(text, regexTimeout) : null;
    final concepts = <UcumConcept>[];
    if (kind == null || kind == ConceptKind.prefix) {
      _searchPrefixes(concepts, model.prefixes, text, regex);
    }
    if (kind == null || kind == ConceptKind.baseUnit) {
      _searchUnits(concepts, model.baseUnits, text, regex);
    }
    if (kind == null || kind == ConceptKind.unit) {
      _searchUnits(concepts, model.definedUnits, text, regex);
    }
    return concepts;
  }

  void _searchUnits(
    List<UcumConcept> concepts,
    List<UcumUnit> units,
    String text,
    _RegexDeadline? regex,
  ) {
    for (final unit in units) {
      if (_matches(unit.property, text, regex) ||
          _matchesConcept(unit, text, regex)) {
        concepts.add(unit);
      }
    }
  }

  void _searchPrefixes(
    List<UcumConcept> concepts,
    List<Prefix> prefixes,
    String text,
    _RegexDeadline? regex,
  ) {
    for (final concept in prefixes) {
      if (_matchesConcept(concept, text, regex)) {
        concepts.add(concept);
      }
    }
  }

  bool _matchesConcept(
    UcumConcept concept,
    String text,
    _RegexDeadline? regex,
  ) {
    for (final name in concept.names) {
      if (_matches(name, text, regex)) {
        return true;
      }
    }
    return _matches(concept.code, text, regex) ||
        _matches(concept.codeUC, text, regex) ||
        _matches(concept.printSymbol, text, regex);
  }

  bool _matches(String? value, String text, _RegexDeadline? regex) {
    if (value == null) {
      return false;
    } else if (regex != null) {
      return regex.matches(value);
    } else {
      return value.toLowerCase().contains(text.toLowerCase());
    }
  }
}

/// A caller's regular expression, matched against the whole of each value,
/// with one deadline for all its evaluations (Ucum-java 1.0.11
/// RegexTimeout).
class _RegexDeadline {
  _RegexDeadline(this.source, this.timeout) {
    try {
      // Compiled alone first: a pattern that is only valid inside the
      // wrapper ('a)|(b' closes the wrapper's group) would otherwise escape
      // the whole-name match. Java compiles the pattern alone too.
      RegExp(source);
      _pattern = RegExp('^(?:$source)\$');
    } on FormatException catch (e) {
      throw ArgumentError(
        "The regular expression '${Utilities.truncate(source)}' is not "
        'valid: ${Utilities.truncate(e.message)}',
      );
    }
    _watch.start();
  }

  final String source;
  final Duration timeout;
  late final RegExp _pattern;
  final Stopwatch _watch = Stopwatch();

  bool matches(String value) {
    if (_watch.elapsed > timeout) {
      throw ArgumentError(
        "The regular expression '${Utilities.truncate(source)}' took too "
        'long to evaluate (limit is ${timeout.inMilliseconds}ms)',
      );
    }
    return _pattern.hasMatch(value);
  }
}
