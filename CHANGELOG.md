## 0.10.1

- New `UcumService.isSpecialUnit(unit)`: whether a unit is, or is built
  from, a UCUM special unit (non-ratio scale, UCUM §21: `Cel`, `[degF]`,
  `[pH]`, `B`, `Np`, ...). The FHIRPath (Math) and CQL (Add) specifications
  refuse arithmetic on such quantities; the engines use this to do so. The
  one table unit that does not parse, `[m/s2/Hz^(1/2)]`, throws, as it does
  in Ucum-java 1.0.12.

## 0.10.0

Port of Ucum-java 1.0.11 and 1.0.12 (both released late 2026). Breaking:
`getCanonicalUnits('Cel')` now returns `K` instead of throwing, and regex
`search` matches the whole name, as Ucum-java does.

**Matches Ucum-java now**
- Decimal multiply and divide are Ucum-java 1.0.11's: exact integer
  multiply, a 40-digit limit on each (`UcumDecimal.multiplyPrecisionLimit`,
  `dividePrecisionLimit`), and exponents limited to ±1000. On 3,900 random
  and 900 hand-picked pairs, every product and quotient equals Java's,
  digit for digit (before, `1 mg/mg` canonicalised to 1.00; Java gives 1.0).
- The converter starts from Java's 31-digit 1, so `/min` canonicalises to
  32 digits, as in Java (was 24).
- Limits on unit strings, from 1.0.11: exponent 30, total exponent 60,
  20 components, 10 levels of brackets, 50 terms. Error messages quote at
  most 100 characters of the input.
- `validate(null)` returns a message; the parser's 1.0.12 fixes (a leading
  `/` only at the start, no sign on a number, no annotation after an
  annotation).
- Temperatures from 1.0.12: `Cel`, `[degF]` and the new `[degRe]` (Réaumur)
  canonicalise to `K`; `isComparable('Cel', '[degF]')` is true.
- Regex `search` matches the whole name, rejects an invalid pattern with
  `ArgumentError`, and stops after 500 ms. Dart can't interrupt a single
  regex evaluation, so one catastrophic pattern on one long name can still
  run past that. Patterns are Dart's dialect, not Java's: inline flags such
  as `(?i)` are refused.
- HL7's functional test file updated (29 new cases), and Ucum-java's
  complexity-limit and decimal tests ported.

**Kept different from Ucum-java, on purpose**
- Temperatures keep their digits through kelvin. Ucum-java 1.0.12 rounds
  the kelvin value to the input's significant figures, so it gives
  `98.6 [degF] -> 36.85 Cel` and `37 Cel -> 98.33 [degF]`. Ours gives
  37.000000000000000000000 (24 digits) and 98.6.
- A unit's own definition is exact. Ucum-java gives `72 [in_i] -> 183 cm`
  and `5 [ft_i] -> 1.52 m`; ours gives 182.88 and 1.524, as before.
- Addition and subtraction are exact. Ucum-java throws on `0.001 + 0.001`
  and gives `-0.0` for `1 - 1.0`.

**Fixes**
- `multiply` and `divideBy` with a unit that starts with `/` (`10 '/d'`)
  failed, as they do in Ucum-java 1.0.12: joining gave `m./d`, which
  UCUM's grammar refuses (a leading `/` is allowed only at the start,
  §7). The operand is now written `1/d`. Found by the CQL suite.
- `ValidatedQuantity.fromString` reads a leading `+` again (`'+10 'A''`),
  as CQL's ToQuantity format allows. `UcumDecimal` itself refuses `+`, as
  Ucum-java's always has.
- Addition left leading zeros in the result (from an operand such as
  `0e50`); the new multiply then counted them as digits, and
  `(0e50 + 1.5) * 2` gave 0.
- The divide-by-zero message printed a closure instead of the number.
- Subtraction threw `Unhandled` whenever the decimal point sat left of the
  first digit (`0.05 - 0.0025`, `0.001 - 0.001`), and so did adding numbers
  of opposite sign. Now exact: checked against exact arithmetic on 3,900
  pairs, which failed 1,184 times before.
- `[degF]` to `K` no longer prints digits past its 24-digit factor.
- `tool/generate_definitions.dart` wrote to the old `lib/resources` path.
  Generate then `dart format` now rebuilds the committed unit data
  exactly; the data was rebuilt that way (formatting changes only).

## 0.9.1

- `ValidatedQuantity.fromString` throws a `FormatException` (which implements
  `Exception`) for a string with no leading number, instead of a bare
  `Exception`, so callers can catch exactly that.

## 0.9.0

Correctness release with breaking changes. All 660+ tests pass, including
the full official UCUM functional suite and the downstream fhirpath (1069)
and cql (595) suites.

**Critical fixes**
- Affine temperature conversions were silently wrong: `convert(37, 'Cel',
  'K')` returned **-10069.55** because the converter folded the affine
  offset into the multiplicative factor. Conversions now route through the
  ratio scale via `SpecialUnitHandler.toRatio`/`fromRatio` (ucum-lhc's
  functional-converter model): `37 Cel -> 310.15 K`, `98.6 [degF] -> 37
  Cel`. Unit-level canonicalization of affine units throws, as Ucum-java
  does; `getCanonicalForm(Pair)` converts through K (the measurement value
  is available at the Pair level); compound/prefixed affine units (`Cel/s`,
  `mCel`) throw instead of mis-converting.
- The lexer hung forever on an unterminated annotation (`'{...'`); it now
  throws `unterminated annotation`.
- The unit data tables were unreproducible, stale (pre-2.2 essence, old
  Avogadro number), and contained 462 non-essence shadow units — 186 with
  empty definitions ('mcg' canonicalized to unity) and several corrupted
  codes. Data is now generated from ucum-essence 2.2 (2024-06-17) by the
  checked-in `tool/generate_definitions.dart`; `[FNU]`/`[NTU]` added; the
  essence version is exposed via `ucumIdentification()` and
  `UcumModel.version`.

**Breaking: strict validation vs explicit resolution**
- `validate()` and the parser are now spec-strict (Ucum-java parity):
  display names and plurals ('meter', 'seconds', 'mcg', 'inch') no longer
  validate. The new explicit `UcumService.resolveCommonUnit` +
  `commonUnitSynonyms` map provide the lenient path ('mcg' -> 'ug',
  including inside compounds: 'mcg/mL' -> 'ug/mL'). `ValidatedQuantity`
  resolves automatically, so `'2.54 cm' == '1 inch'` still works.
- `ValidatedQuantity` fixes: `>`/`<` with String operands now unit-convert
  (`1 m > '50 cm'` was false); `>=`/`<=` include equality for numeric
  operands (`VQ(5) >= 5` was false); `hashCode` is canonical-form based and
  consistent with the unit-converting `==`; numeric operands uniformly mean
  dimensionless `'1'` (CQL promotion rule); `fromString` no longer deletes
  digits inside units (`'2 m2'`); `compareTo` throws a clear
  `UcumException` for incomparable units.
- `UcumDecimal`: negative zero is normalized (`-0` compared less than `0`).
- Package layout: implementation moved under `lib/src/` with a curated
  `package:ucum/ucum.dart` barrel — the lexer/parser/converter internals
  are no longer exported. Import the barrel only.
- Web/WASM support restored: the test-only `dart:io` XML helper left
  `lib/`, and `xml` is now a dev dependency.
- SDK floor raised to `^3.5.0`; added pub.dev topics; rewrote README and
  example against the real API.

## 0.8.0

- Fix +, -, % operators to convert units before arithmetic

## 0.7.0

- Fixed 6 unit definition data bugs (Bd, Oe, [S], [diop], [mesh_i], [mu_0])
- Fixed converter precision to use 24 significant digits consistently
- Removed deprecated lints from analysis_options.yaml
- Updated dependencies (xml ^6.6.1, lints ^6.1.0, test ^1.29.0)

## 0.6.0

- Added asDouble getter to UcumDecimal

## 0.5.0

- Fixed errors with doAdd in UcumDecimal

## 0.4.0

- More lints

## 0.3.0

- Just more linting updates

## 0.2.0

- Updates for linting errors
- I want my pub points

## 0.1.0

- First publication of this package for Dart
- Based on Java-ucum package
