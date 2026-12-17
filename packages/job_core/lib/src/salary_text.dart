/// Finding salaries in free text, and formatting them for display.
library;

import 'models/salary.dart';

// --- parsing ---------------------------------------------------------------

/// Currency markers, longest first so `CA$` wins over `$`.
const _symbols = <String, String>{
  'CA\$': 'CAD',
  'C\$': 'CAD',
  'AU\$': 'AUD',
  'A\$': 'AUD',
  'NZ\$': 'NZD',
  'US\$': 'USD',
  'R\$': 'BRL',
  'S\$': 'SGD',
  'HK\$': 'HKD',
  '\$': 'USD',
  '€': 'EUR',
  '£': 'GBP',
  '₹': 'INR',
  '¥': 'JPY',
  '₩': 'KRW',
  'zł': 'PLN',
  'Rs.': 'INR',
  'Rs': 'INR',
};

/// ISO codes recognised next to a number.
const currencyCodes = {
  'USD', 'EUR', 'GBP', 'INR', 'CAD', 'AUD', 'NZD', 'CHF', 'SEK', 'NOK', //
  'DKK', 'PLN', 'CZK', 'HUF', 'RON', 'BGN', 'JPY', 'CNY', 'HKD', 'SGD',
  'KRW', 'BRL', 'MXN', 'ZAR', 'ILS', 'TRY', 'IDR', 'MYR', 'PHP', 'THB',
  'ISK',
};

final String _symbolAlt = (_symbols.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length)))
    .map(RegExp.escape)
    .join('|');
final String _codeAlt = currencyCodes.join('|');

// A number like 120,000 / 120.000 / 35,3 / 3.5 with an optional k/m suffix.
const _num = r'(\d{1,3}(?:[.,   ]\d{3})+(?:[.,]\d+)?|\d+(?:[.,]\d+)?)'
    r'\s*([kKmM](?![a-zA-Z])|lpa|LPA|lakhs?|Lakhs?|L(?![a-zA-Z]))?';

// [currency] num [ - [currency] num ] [currency], with the currency either
// side (`$50k`, `50k USD`, `€ 60.000`, `60.000 €`).
final RegExp _amountRange = RegExp(
  '(?<pre>$_symbolAlt|\\b(?:$_codeAlt)\\b)?\\s*$_num'
  '(?:\\s*(?<mid>$_symbolAlt|\\b(?:$_codeAlt)\\b)?\\s*(?:-|–|—|to|bis)\\s*(?<pre2>$_symbolAlt|\\b(?:$_codeAlt)\\b)?\\s*$_num)?'
  '\\s*(?<post>$_symbolAlt|\\b(?:$_codeAlt)\\b)?',
);

final RegExp _codeBeforeDollar = RegExp(r'\b([A-Z]{3})\s*$');

final RegExp _hour = RegExp(
    r'(?:/|per |an |a )\s*(?:hour|hr|h)\b|hourly|stündlich|pro stunde',
    caseSensitive: false);
final RegExp _day = RegExp(r'(?:/|per |a )\s*day\b|daily|day rate|pro tag',
    caseSensitive: false);
final RegExp _week =
    RegExp(r'(?:/|per |a )\s*(?:week|wk)\b|weekly', caseSensitive: false);
final RegExp _month = RegExp(
    r'(?:/|per |a )\s*(?:month|mo|mth)\b|monthly|monatlich|pro monat|/m\b',
    caseSensitive: false);
final RegExp _year = RegExp(
    r'(?:/|per |a )\s*(?:year|yr|annum)\b|annual|yearly|\bp\.\s?a\.?(?![a-z])|\bpa\b|jährlich|pro jahr|lpa\b',
    caseSensitive: false);

double? _parseNumber(String digits, String? suffix) {
  var s = digits.replaceAll(RegExp('[   ]'), '');
  // A separator followed by exactly three digits groups thousands
  // ("120,000", "60.000"); otherwise it is a decimal ("35,3k", "3.5k").
  final groups = RegExp(r'^\d{1,3}([.,]\d{3})+$');
  if (groups.hasMatch(s) && suffix == null) {
    s = s.replaceAll(RegExp('[.,]'), '');
  } else if (RegExp(r'^\d{1,3}([.,]\d{3})+[.,]\d+$').hasMatch(s)) {
    final last = s.lastIndexOf(RegExp('[.,]'));
    s = '${s.substring(0, last).replaceAll(RegExp('[.,]'), '')}.${s.substring(last + 1)}';
  } else {
    s = s.replaceAll(',', '.');
  }
  final v = double.tryParse(s);
  if (v == null) return null;
  return switch (suffix?.toLowerCase()) {
    'k' => v * 1e3,
    'm' => v * 1e6,
    'l' || 'lakh' || 'lakhs' || 'lpa' => v * 1e5,
    _ => v,
  };
}

String? _currencyOf(String? marker) {
  if (marker == null) return null;
  return _symbols[marker] ?? (currencyCodes.contains(marker) ? marker : null);
}

SalaryPeriod? _periodIn(String text) {
  if (_hour.hasMatch(text)) return SalaryPeriod.hour;
  if (_day.hasMatch(text)) return SalaryPeriod.day;
  if (_week.hasMatch(text)) return SalaryPeriod.week;
  if (_month.hasMatch(text)) return SalaryPeriod.month;
  if (_year.hasMatch(text)) return SalaryPeriod.year;
  return null;
}

/// Guesses the period from the size of the amount when the text says none.
SalaryPeriod _periodBySize(double amount, String currency) {
  // Rough USD value, so ₹ or ¥ amounts aren't mistaken for hourly pay.
  const perUsd = {
    'INR': 90.0,
    'JPY': 150.0,
    'KRW': 1300.0,
    'IDR': 16000.0,
    'HUF': 350.0,
    'CZK': 23.0,
    'ISK': 130.0,
    'PHP': 57.0,
    'THB': 35.0,
    'MXN': 19.0,
    'ZAR': 18.0,
    'SEK': 10.5,
    'NOK': 10.5,
    'DKK': 7.0
  };
  final usd = amount / (perUsd[currency] ?? 1);
  if (usd < 300) return SalaryPeriod.hour;
  if (usd < 15000) return SalaryPeriod.month;
  return SalaryPeriod.year;
}

/// Parses a salary written as a short phrase, such as Remotive's `salary`
/// field: `$170k - $200k`, `$14 - $20/hour`, `€60.000 – 75.000 p.a.`,
/// `OTE $25k - $35k`, `₹12 - 18 LPA`. A bare number with no currency is
/// read as [defaultCurrency]. Returns `null` when nothing plausible is found.
Salary? parseSalaryText(String? text, {String? defaultCurrency = 'USD'}) {
  if (text == null || text.trim().isEmpty) return null;
  for (final m in _amountRange.allMatches(text)) {
    // Groups: 1 pre, 2 low number, 3 low suffix, 4 mid, 5 pre2,
    // 6 high number, 7 high suffix, 8 post.
    final explicit = _currencyOf(m.namedGroup('pre')) ??
        _currencyOf(m.namedGroup('mid')) ??
        _currencyOf(m.namedGroup('pre2')) ??
        _currencyOf(m.namedGroup('post'));
    // "CAD $65,600": a code written just before a dollar sign wins.
    final codeBefore =
        _codeBeforeDollar.firstMatch(text.substring(0, m.start))?.group(1);
    final currency = (explicit == 'USD' &&
                codeBefore != null &&
                currencyCodes.contains(codeBefore)
            ? codeBefore
            : explicit) ??
        defaultCurrency;
    if (currency == null) continue;
    final lo = _parseNumber(m.group(2)!, m.group(3));
    final hiDigits = m.group(6);
    final hi = hiDigits == null
        ? null
        : _parseNumber(hiDigits, m.group(7) ?? m.group(3));
    // "$50-75k": a suffix on the upper bound applies to both.
    final loScaled = lo != null &&
            hi != null &&
            m.group(3) == null &&
            m.group(7) != null &&
            lo < hi / 100
        ? _parseNumber(m.group(2)!, m.group(7))
        : lo;
    if (loScaled == null || loScaled < 1) continue;
    // A lone bare number that looks like a year ("Founded 2015").
    if (explicit == null &&
        hi == null &&
        m.group(3) == null &&
        loScaled >= 1900 &&
        loScaled <= 2100) {
      continue;
    }
    final period = _periodIn(text) ?? _periodBySize(hi ?? loScaled, currency);
    final salary =
        Salary.of(currency: currency, min: loScaled, max: hi, period: period);
    if (salary != null && _plausible(salary)) return salary;
  }
  return null;
}

final RegExp _salaryCue = RegExp(
  r'\b(salary|salaries|compensation|pay range|pay band|base pay|pay:|'
  r'pay rate|wage|remuneration|ote\b|gehalt|vergütung|ctc|rate:)',
  caseSensitive: false,
);

/// Words that make an amount a perk rather than pay, when they sit right
/// next to it ("500 € Wohnzuschuss", "$1,000 home office budget",
/// "stipend of $500").
const _perkWords = r'(allowance|budget|bonus|stipend|equity|relocation|'
    r'reimburse\w*|signing|voucher|credit|grant|benefit|\w*zuschuss|zulage)';
final RegExp _perkAfter =
    RegExp('^\\s*(?:[\\w-]+\\s+){0,2}$_perkWords\\b', caseSensitive: false);
final RegExp _perkBefore =
    RegExp('\\b$_perkWords\\s+(?:[\\w-]+\\s+){0,2}\$', caseSensitive: false);

/// Finds a salary mentioned in a job description, near a word like
/// "salary" or "compensation", with an explicit currency. Conservative:
/// the amount must be on the cue's line (or the line after a short heading
/// like "Compensation"), carry a currency, and not be a perk.
Salary? salaryFromDescription(String description) {
  for (final cue in _salaryCue.allMatches(description)) {
    final window = _cueWindow(description, cue.start, cue.end);
    for (final m in _amountRange.allMatches(window)) {
      final hasCurrency = m.namedGroup('pre') != null ||
          m.namedGroup('mid') != null ||
          m.namedGroup('pre2') != null ||
          m.namedGroup('post') != null;
      if (!hasCurrency) continue;
      final after = window.substring(m.end);
      if (_perkAfter.hasMatch(after) ||
          _perkBefore.hasMatch(window.substring(0, m.start))) {
        continue;
      }
      final sentenceEnd = after.indexOf(RegExp(r'[.!?\n](\s|$)'));
      final context = sentenceEnd < 0 ? after : after.substring(0, sentenceEnd);
      final salary = parseSalaryText(
          // A few characters before, for "CAD \$65,600".
          '${window.substring((m.start - 4).clamp(0, m.start), m.start)}'
          '${m.group(0)} $context', defaultCurrency: null);
      if (salary != null) return salary;
    }
  }
  return null;
}

/// The cue's line; plus the next line when the cue line introduces it
/// ("Salary range:", "Base Pay Range", "Compensation").
String _cueWindow(String text, int start, int cueEnd) {
  int lineEnd(int from) {
    final i = text.indexOf('\n', from);
    return i < 0 ? text.length : i;
  }

  var end = lineEnd(cueEnd);
  final restOfLine = text.substring(cueEnd, end);
  final rest = restOfLine.trim();
  final introduces = rest.endsWith(':') ||
      (rest.length <= 15 && !rest.contains(RegExp(r'\d')));
  if (introduces && end < text.length) {
    end = lineEnd(end + 1);
  }
  return text.substring(start, end.clamp(start, start + 240));
}

/// Rejects numbers that can't be pay (years, headcounts, absurd values).
bool _plausible(Salary s) {
  final yearly = (s.max ?? s.min)! * s.period.perYear;
  const perUsd = {
    'INR': 90.0,
    'JPY': 150.0,
    'KRW': 1300.0,
    'IDR': 16000.0,
    'HUF': 350.0,
    'CZK': 23.0,
    'ISK': 130.0,
    'PHP': 57.0,
    'THB': 35.0
  };
  final usd = yearly / (perUsd[s.currency] ?? 1);
  return usd >= 1000 && usd <= 5e6;
}

// --- formatting ------------------------------------------------------------

const _displaySymbols = {
  'USD': '\$',
  'EUR': '€',
  'GBP': '£',
  'INR': '₹',
  'JPY': '¥',
  'KRW': '₩',
  'CAD': 'CA\$',
  'AUD': 'A\$',
  'NZD': 'NZ\$',
  'SGD': 'S\$',
  'HKD': 'HK\$',
  'BRL': 'R\$',
  'CNY': 'CN¥',
  'PLN': 'zł ',
  'CHF': 'CHF ',
};

String _symbol(String currency) => _displaySymbols[currency] ?? '$currency ';

String _trim(double v, int decimals) {
  final s = v.toStringAsFixed(decimals);
  return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}

/// Indian digit grouping: 12,34,567.
String _indianGrouping(int n) {
  final s = n.toString();
  if (s.length <= 3) return s;
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last3';
}

/// One amount, compact: `$170k`, `€1.2M`, `₹15.6L`, `₹1.84Cr`, `₹1,288`.
String formatAmount(double amount, String currency) {
  final sym = _symbol(currency);
  if (currency == 'INR') {
    if (amount >= 1e7) return '$sym${_trim(amount / 1e7, 2)}Cr';
    if (amount >= 1e5) return '$sym${_trim(amount / 1e5, 1)}L';
    return '$sym${_indianGrouping(amount.round())}';
  }
  if (amount >= 1e6) return '$sym${_trim(amount / 1e6, 2)}M';
  if (amount >= 1e4) return '$sym${_trim(amount / 1e3, 0)}k';
  if (amount >= 1e3) return '$sym${_trim(amount / 1e3, 1)}k';
  return '$sym${_trim(amount, amount < 100 ? 2 : 0)}';
}

const _periodLabel = {
  SalaryPeriod.hour: '/hr',
  SalaryPeriod.day: '/day',
  SalaryPeriod.week: '/wk',
  SalaryPeriod.month: '/mo',
  SalaryPeriod.year: '/yr',
};

/// `$170k – $200k /yr`, `from €60k /yr`, `up to £65k /yr`.
String formatSalary(Salary s, {String? currency, double rate = 1}) {
  final c = currency ?? s.currency;
  String amt(double v) => formatAmount(v * rate, c);
  final range = switch ((s.min, s.max)) {
    (final lo?, final hi?) => '${amt(lo)} – ${amt(hi)}',
    (final lo?, null) => amt(lo),
    (null, final hi?) => 'up to ${amt(hi)}',
    _ => '',
  };
  return '$range ${_periodLabel[s.period]}';
}

/// [s] in [target] using [rates], prefixed with `≈`; or in its own
/// currency when [target] is null, the same, or not convertible.
({String text, bool converted}) displaySalary(
    Salary s, String? target, ExchangeRates rates) {
  if (target == null || target == s.currency) {
    return (text: formatSalary(s), converted: false);
  }
  final rate = rates.convert(1, s.currency, target);
  if (rate == null) return (text: formatSalary(s), converted: false);
  return (
    text: '≈ ${formatSalary(s, currency: target, rate: rate)}',
    converted: true
  );
}
