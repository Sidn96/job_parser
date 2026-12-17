import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../json_read.dart';

enum SalaryPeriod {
  hour,
  day,
  week,
  month,
  year;

  static SalaryPeriod parse(String? name) =>
      values.firstWhere((p) => p.name == name, orElse: () => year);

  /// Multiplier to a yearly amount (full-time: 2080 h, 260 d, 52 w).
  double get perYear => switch (this) {
        hour => 2080,
        day => 260,
        week => 52,
        month => 12,
        year => 1,
      };
}

/// A pay range as published. [min] or [max] may be missing ("from $X",
/// "up to $Y"); at least one is set. [currency] is an ISO 4217 code.
@immutable
class Salary {
  const Salary({
    required this.currency,
    this.min,
    this.max,
    this.period = SalaryPeriod.year,
  }) : assert(min != null || max != null);

  /// Returns `null` unless at least one bound is positive. Swaps reversed
  /// bounds and collapses `min == max`.
  static Salary? of({
    required String currency,
    num? min,
    num? max,
    SalaryPeriod period = SalaryPeriod.year,
  }) {
    double? pos(num? v) => v != null && v > 0 ? v.toDouble() : null;
    var lo = pos(min);
    var hi = pos(max);
    if (lo == null && hi == null) return null;
    if (lo != null && hi != null && lo > hi) (lo, hi) = (hi, lo);
    if (lo != null && lo == hi) hi = null;
    return Salary(
        currency: currency.toUpperCase(), min: lo, max: hi, period: period);
  }

  factory Salary.fromJson(Map<String, Object?> json) => Salary(
        currency: readString(json, 'currency', fallback: 'USD'),
        min: json['min'] is num ? (json['min']! as num).toDouble() : null,
        max: json['max'] is num ? (json['max']! as num).toDouble() : null,
        period: SalaryPeriod.parse(json['period'] as String?),
      );

  final String currency;
  final double? min;
  final double? max;
  final SalaryPeriod period;

  Map<String, Object?> toJson() => {
        'currency': currency,
        'min': min,
        'max': max,
        'period': period.name,
      };

  @override
  bool operator ==(Object other) =>
      other is Salary &&
      other.currency == currency &&
      other.min == min &&
      other.max == max &&
      other.period == period;

  @override
  int get hashCode => Object.hash(currency, min, max, period);

  @override
  String toString() => 'Salary($currency $min-$max/${period.name})';
}

/// Daily reference rates: units of each currency per one unit of [base].
@immutable
class ExchangeRates {
  const ExchangeRates({
    this.base = 'USD',
    this.rates = const {},
    this.date,
    this.fetchedAt,
  });

  factory ExchangeRates.fromJson(Map<String, Object?> json) {
    final raw = json['rates'];
    return ExchangeRates(
      base: readString(json, 'base', fallback: 'USD'),
      rates: raw is Map
          ? {
              for (final e in raw.entries)
                if (e.key is String && e.value is num)
                  e.key as String: (e.value as num).toDouble(),
            }
          : const {},
      date: json['date'] as String?,
      fetchedAt: readDateTime(json, 'fetchedAt'),
    );
  }

  /// Parses a Frankfurter (ECB) `/latest` response.
  static ExchangeRates? fromFrankfurter(Object? json, DateTime fetchedAt) {
    if (json is! Map<String, Object?> || json['rates'] is! Map) return null;
    final rates = ExchangeRates.fromJson({...json, 'fetchedAt': null});
    if (rates.rates.isEmpty) return null;
    return ExchangeRates(
        base: rates.base,
        rates: rates.rates,
        date: rates.date,
        fetchedAt: fetchedAt.toUtc());
  }

  static const ExchangeRates none = ExchangeRates();

  final String base;
  final Map<String, double> rates;

  /// The rates' publication date (`YYYY-MM-DD`), as given by the source.
  final String? date;
  final DateTime? fetchedAt;

  bool get isEmpty => rates.isEmpty;

  /// Units of [currency] per one [base]; `null` when unknown.
  double? rateOf(String currency) =>
      currency == base ? 1 : rates[currency.toUpperCase()];

  bool supports(String currency) => rateOf(currency) != null;

  /// [amount] of [from] in [to], or `null` if either currency is unknown.
  double? convert(double amount, String from, String to) {
    if (from == to) return amount;
    final f = rateOf(from);
    final t = rateOf(to);
    if (f == null || t == null || f == 0) return null;
    return amount / f * t;
  }

  /// Whether these rates are older than [maxAge] (or missing).
  bool isStale(DateTime now, Duration maxAge) =>
      fetchedAt == null || now.difference(fetchedAt!) > maxAge;

  Map<String, Object?> toJson() => {
        'base': base,
        'rates': rates,
        'date': date,
        'fetchedAt': fetchedAt?.toUtc().toIso8601String(),
      };

  @override
  bool operator ==(Object other) =>
      other is ExchangeRates &&
      other.base == base &&
      other.date == date &&
      other.fetchedAt == fetchedAt &&
      const MapEquality<String, double>().equals(other.rates, rates);

  @override
  int get hashCode => Object.hash(
      base, date, fetchedAt, const MapEquality<String, double>().hash(rates));
}
