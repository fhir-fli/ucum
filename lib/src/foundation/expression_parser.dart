// ***************************************************************************
// BSD 3-Clause License
// Copyright (c) 2006+, Health Intersections Pty Ltd
// All rights reserved.
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions are met:
//
// * Redistributions of source code must retain the above copyright notice, this
//   list of conditions and the following disclaimer.
//
// * Redistributions in binary form must reproduce the above copyright notice,
//   this list of conditions and the following disclaimer in the documentation
//   and/or other materials provided with the distribution.
//
// * Neither the name of the copyright holder nor the names of its
//   contributors may be used to endorse or promote products derived from
//   this software without specific prior written permission.
//
// THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
// AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
// IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
// ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE
// LIABLE
// FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
// DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
// SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
// CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
// OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
// OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

import 'package:ucum/src/internal.dart';

/// Recursive-descent parser that turns a UCUM unit string into a [Term] tree,
/// driving a [Lexer] and resolving symbols/prefixes against a [UcumModel].
class ExpressionParser {
  /// Creates a parser resolving units and prefixes against [model].
  ExpressionParser(this.model);

  // Limits on the complexity of a unit expression (Ucum-java 1.0.11).
  // Converting a unit to canonical form multiplies exact decimal values once
  // per unit of exponent, so without these a short hostile unit string
  // (e.g. "km2000000000" or a long chain of "Ym24") can consume unbounded
  // CPU. They are well beyond anything used in practice (the largest real
  // exponents are things like 10*23 or 10*-24).

  /// Largest absolute value of any single exponent.
  static const int maxExponent = 30;

  /// Largest sum of the absolute values of all exponents in the expression.
  static const int maxTotalExponent = 60;

  /// Most symbols and numbers in the expression.
  static const int maxComponents = 20;

  /// Deepest nesting of brackets.
  static const int maxNesting = 10;

  /// Most terms (annotations and stray '/'s included); each is a level of
  /// recursion.
  static const int maxTerms = 50;

  /// The unit model used to resolve symbols and prefixes.
  UcumModel model;

  int _componentCount = 0;
  int _totalExponent = 0;
  int _nesting = 0;
  int _termCount = 0;

  /// Parses [code] into a [Term] tree, throwing a [UcumException] for a
  /// syntax error or input left unconsumed.
  Term parse(String code) {
    _componentCount = 0;
    _totalExponent = 0;
    _nesting = 0;
    _termCount = 0;
    final lexer = Lexer(code);
    if (lexer.type == TokenType.none) {
      throw UcumException('The unit is empty'); // (unity is "1")
    }
    Term res;
    if (lexer.type == TokenType.solidus) {
      // `<main-term> ::= "/" <term> | <term>`: a leading "/" only here, for the
      // whole expression.
      _termCount++;
      res = Term()..op = Operator.division;
      lexer.consume();
      res.term = parseTerm(lexer);
    } else {
      res = parseTerm(lexer);
    }
    // Every token used: a ")" that closes nothing is the token left over.
    if (lexer.type != TokenType.none || !lexer.finished()) {
      lexer.error(
        "Unexpected '${lexer.token}': the unit was not parsed completely",
      );
    }
    return res;
  }

  /// A term: `<term> "." <component>`, `<term> "/" <component>` or
  /// `<component>`, where a component may be an annotation, or have one after
  /// it (only one). The grammar has annotations only after a unit, but
  /// UCUM's own common units have them after a number (/100{WBC}) and a
  /// bracketed term (g/(8.h){shift}), so those are accepted too. The term is
  /// built right-recursively; the converter applies each operator to the
  /// component after it, left to right.
  Term parseTerm(Lexer lexer) {
    _termCount++;
    if (_termCount > maxTerms) {
      lexer.error(
        'The unit expression is too complex (limit is $maxTerms terms)',
      );
    }
    final res = Term();
    final annotation = lexer.type == TokenType.annotation;
    if (annotation) {
      res.comp = Factor(1); // still lose the annotation
      lexer.consume();
    } else {
      res.comp = parseComp(lexer);
    }
    if (lexer.type != TokenType.none && lexer.type != TokenType.close) {
      if (lexer.type == TokenType.solidus) {
        res.op = Operator.division;
        lexer.consume();
      } else if (lexer.type == TokenType.period) {
        res.op = Operator.multiplication;
        lexer.consume();
      } else if (lexer.type == TokenType.annotation) {
        if (annotation) {
          lexer.error("An annotation can't follow another annotation");
        }
        res.op = Operator.multiplication; // implicit
      } else {
        lexer.error("Expected '/' or '.'");
      }
      res.term = parseTerm(lexer);
    }
    return res;
  }

  /// Parses a single component from [lexer]: a numeric factor, a symbol, or a
  /// bracketed sub-term.
  Component parseComp(Lexer lexer) {
    if (lexer.type == TokenType.number || lexer.type == TokenType.symbol) {
      _componentCount++;
      if (_componentCount > maxComponents) {
        lexer.error(
          'Too many components in the unit expression (limit is '
          '$maxComponents)',
        );
      }
    }
    if (lexer.type == TokenType.number) {
      if (lexer.token!.startsWith('+') || lexer.token!.startsWith('-')) {
        lexer.error("A number can't have a sign (only an exponent can)");
      }
      final fact = Factor(_parseInt(lexer));
      lexer.consume();
      return fact;
    } else if (lexer.type == TokenType.symbol) {
      return parseSymbol(lexer);
    } else if (lexer.type == TokenType.none) {
      lexer.error('unexpected end of expression looking for a symbol or a '
          'number');
    } else if (lexer.type == TokenType.open) {
      _nesting++;
      if (_nesting > maxNesting) {
        lexer.error('Brackets are nested too deeply (limit is $maxNesting)');
      }
      lexer.consume();
      final res = parseTerm(lexer);
      _nesting--;
      if (lexer.type == TokenType.close) {
        lexer.consume();
      } else {
        lexer.error(
          "Unexpected Token Type '${lexer.type!.name.toUpperCase()}' looking "
          'for a close bracket',
        );
      }
      return res;
    } else {
      lexer.error('unexpected token looking for a symbol or a number');
    }
  }

  /// Parses a unit symbol from [lexer], greedily splitting off a metric prefix
  /// (matched by code) that leaves a valid base or metric unit, then reading an
  /// optional trailing exponent (defaulting to 1).
  Component parseSymbol(Lexer lexer) {
    final symbol = Symbol();
    final sym = lexer.token!;

    // Now, can we pick a prefix that leaves behind a metric unit?
    // Prefixes match by CODE only ('k', 'm', 'u'...), as in Ucum-java —
    // matching prefix display names ('kilo') here made strict validation
    // accept non-UCUM strings like 'kseconds'; that leniency belongs in
    // UcumService.resolveCommonUnit.
    Prefix? selected;
    UcumUnit? unit;
    for (final prefix in model.prefixes) {
      if (sym.startsWith(prefix.code)) {
        unit = model.getUnit(sym.substring(prefix.code.length));
        if (unit != null && (unit is BaseUnit || (unit.isMetric ?? false))) {
          selected = prefix;
          break;
        }
      }
    }

    if (selected != null) {
      symbol
        ..prefix = selected
        ..unit = unit;
    } else {
      unit = model.getUnit(sym);
      if (unit != null) {
        symbol.unit = unit;
      } else if (sym != '1') {
        lexer.error("The unit '${Utilities.truncate(sym)}' is unknown");
      }
    }

    lexer.consume();
    if (lexer.type == TokenType.number) {
      final exp = _parseInt(lexer);
      if (exp > maxExponent || exp < -maxExponent) {
        lexer.error(
          'The exponent $exp is too large (limit is +/-$maxExponent)',
        );
      }
      symbol.exponent = exp;
      lexer.consume();
    } else {
      symbol.exponent = 1;
    }
    _totalExponent += symbol.exponent!.abs();
    if (_totalExponent > maxTotalExponent) {
      lexer.error(
        'The exponents in the unit expression are too large in total (limit '
        'is $maxTotalExponent)',
      );
    }

    return symbol;
  }

  /// The current token as a 32-bit integer, as Java's Integer.parseInt.
  int _parseInt(Lexer lexer) {
    final t = lexer.token!;
    final v = int.tryParse(t.startsWith('+') ? t.substring(1) : t);
    if (v == null || v < -2147483648 || v > 2147483647) {
      lexer.error("The number '${Utilities.truncate(t)}' is not valid");
    }
    return v;
  }
}
