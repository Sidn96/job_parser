import 'dart:convert';

import 'package:job_core/job_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

Salary s(String c, num? min, num? max, [SalaryPeriod p = SalaryPeriod.year]) =>
    Salary.of(currency: c, min: min, max: max, period: p)!;

void main() {
  group('parseSalaryText (Remotive-style phrases seen in live feeds)', () {
    final cases = <String, Salary?>{
      r'$170k - $200k': s('USD', 170000, 200000),
      r'$35,3k- $52k': s('USD', 35300, 52000),
      r'$14 - $20/hour': s('USD', 14, 20, SalaryPeriod.hour),
      r'OTE $25k - $35k': s('USD', 25000, 35000),
      r'$50-$75 /hour': s('USD', 50, 75, SalaryPeriod.hour),
      r'$20k -$35k': s('USD', 20000, 35000),
      r'$3.5k–$5k/month': s('USD', 3500, 5000, SalaryPeriod.month),
      r'$57K - $67K': s('USD', 57000, 67000),
      r'$14/hour': s('USD', 14, null, SalaryPeriod.hour),
      r'$120,000 - $150,000 per year': s('USD', 120000, 150000),
      r'$50-75k': s('USD', 50000, 75000),
      '€60.000 – 75.000 p.a.': s('EUR', 60000, 75000),
      '60.000 - 70.000 EUR': s('EUR', 60000, 70000),
      '£60k-£65k': s('GBP', 60000, 65000),
      '₹12 - 18 LPA': s('INR', 1200000, 1800000),
      'Rs. 80,000 per month': s('INR', 80000, null, SalaryPeriod.month),
      r'CA$90k - CA$110k': s('CAD', 90000, 110000),
      '100k-120k USD': s('USD', 100000, 120000),
      'Competitive': null,
      '': null,
      'Founded 2015': null,
    };
    cases.forEach((text, expected) {
      test(text.isEmpty ? '(empty)' : text, () {
        expect(parseSalaryText(text), expected);
      });
    });

    test('a bare number uses the default currency, or nothing without one', () {
      expect(parseSalaryText('90000 - 110000'), s('USD', 90000, 110000));
      expect(parseSalaryText('90000 - 110000', defaultCurrency: null), isNull);
    });

    test('period from size when unstated', () {
      expect(parseSalaryText(r'$45')!.period, SalaryPeriod.hour);
      expect(parseSalaryText(r'$6,000')!.period, SalaryPeriod.month);
      expect(parseSalaryText(r'$90,000')!.period, SalaryPeriod.year);
      expect(parseSalaryText('₹50,000')!.period, SalaryPeriod.month);
    });

    test('"pa" inside words is not "per annum"', () {
      expect(
          parseSalaryText(r'$6,000 company bonus')!.period, SalaryPeriod.month);
    });
  });

  group('salaryFromDescription', () {
    test('phrases from We Work Remotely postings', () {
      expect(
          salaryFromDescription(
              'We offer a salary ranging from \$44,000 to \$56,000 per year.'),
          s('USD', 44000, 56000));
      expect(
          salaryFromDescription('Compensation\n£60k-£65k; which we expect '
              'to review after 6-12 months.'),
          s('GBP', 60000, 65000));
      expect(
          salaryFromDescription('Compensation will be commensurate with '
              'experience - starting at \$250,000 - and include stock.'),
          s('USD', 250000, null));
    });

    test('perks next to a cue are not salary', () {
      expect(
          salaryFromDescription('Top-Vergütung inklusive VSOPs.\n'
              'Bis zu 500 € Wohnzuschuss pro Monat.'),
          isNull);
      expect(
          salaryFromDescription('Compensation: \$1,000 home office budget and '
              'a \$500 learning stipend.'),
          isNull);
      expect(
          salaryFromDescription('Great compensation!\nTraining stipend of '
              '\$500 weekly during the first month.'),
          isNull);
    });

    test('amounts on the line after an introducing cue', () {
      expect(salaryFromDescription('Salary Range:\n\$20 to \$27 per hour.'),
          s('USD', 20, 27, SalaryPeriod.hour));
      expect(
          salaryFromDescription('The expected base salary ranges for this '
              'position are:\n187,500 USD – 364,000 USD'),
          s('USD', 187500, 364000));
      expect(salaryFromDescription('Base Pay Range\n\$80,000 — \$94,000 USD'),
          s('USD', 80000, 94000));
      expect(
          salaryFromDescription('Salary Range or On Target Earnings:\n'
              '\$80,600.00 - \$161,300.00'),
          s('USD', 80600, 161300));
      expect(
          salaryFromDescription('Compensation: CAD \$65,600 - \$82,000 Base '
              'Salary, Eligible for bonus and equity'),
          s('CAD', 65600, 82000));
      // A long cue line that doesn't introduce the next one.
      expect(
          salaryFromDescription('We pay a competitive salary and review it '
              'every year with you\n\$40 off your first order'),
          isNull);
    });

    test('German', () {
      expect(salaryFromDescription('Gehalt: 55.000 - 65.000 € pro Jahr'),
          s('EUR', 55000, 65000));
    });

    test('ignores numbers without a salary cue or a currency', () {
      expect(salaryFromDescription('We have 250 employees and \$40M funding.'),
          isNull);
      expect(
          salaryFromDescription('Compensation based on experience.'), isNull);
      expect(salaryFromDescription('Salary band 5, reviewed in 2026.'), isNull);
    });
  });

  group('formatting', () {
    test('compact amounts', () {
      expect(formatAmount(170000, 'USD'), r'$170k');
      expect(formatAmount(3500, 'USD'), r'$3.5k');
      expect(formatAmount(14, 'USD'), r'$14');
      expect(formatAmount(1250000, 'EUR'), '€1.25M');
      expect(formatAmount(65000, 'GBP'), '£65k');
      expect(formatAmount(90000, 'CHF'), 'CHF 90k');
    });

    test('Indian rupees use lakh, crore and Indian grouping', () {
      expect(formatAmount(1560000, 'INR'), '₹15.6L');
      expect(formatAmount(18400000, 'INR'), '₹1.84Cr');
      expect(formatAmount(100000, 'INR'), '₹1L');
      expect(formatAmount(91234, 'INR'), '₹91,234');
      expect(formatAmount(1288, 'INR'), '₹1,288');
    });

    test('ranges and periods', () {
      expect(formatSalary(s('USD', 170000, 200000)), r'$170k – $200k /yr');
      expect(formatSalary(s('USD', 14, null, SalaryPeriod.hour)), r'$14 /hr');
      expect(formatSalary(const Salary(currency: 'GBP', max: 65000)),
          'up to £65k /yr');
    });

    test('displaySalary converts with rates, marked approximate', () {
      const rates = ExchangeRates(rates: {'INR': 92, 'EUR': 0.93});
      final usd = s('USD', 170000, 200000);
      expect(displaySalary(usd, 'INR', rates),
          (text: '≈ ₹1.56Cr – ₹1.84Cr /yr', converted: true));
      expect(displaySalary(s('EUR', 60000, null), 'INR', rates).text,
          '≈ ₹59.4L /yr');
      // No target, same currency, or unknown currency: original.
      expect(displaySalary(usd, null, rates).converted, isFalse);
      expect(displaySalary(usd, 'USD', rates).text, r'$170k – $200k /yr');
      expect(displaySalary(s('ZAR', 500000, null), 'INR', rates).text,
          'ZAR 500k /yr');
    });
  });

  group('ExchangeRates', () {
    test('parses a Frankfurter response and converts both ways', () {
      final r = ExchangeRates.fromFrankfurter(
          jsonDecode('{"amount":1.0,"base":"USD","date":"2026-12-15",'
              '"rates":{"EUR":0.93171,"INR":92.0}}'),
          fixedNow)!;
      expect(r.date, '2026-12-15');
      expect(r.convert(100, 'USD', 'INR'), 9200);
      expect(r.convert(9200, 'INR', 'USD'), closeTo(100, 1e-9));
      expect(r.convert(93.171, 'EUR', 'INR'), closeTo(9200, 1e-6));
      expect(r.convert(1, 'XYZ', 'INR'), isNull);
      expect(ExchangeRates.fromJson(r.toJson()), r);
    });

    test('rejects malformed responses', () {
      expect(ExchangeRates.fromFrankfurter('nope', fixedNow), isNull);
      expect(
          ExchangeRates.fromFrankfurter(
              {'rates': <String, Object?>{}}, fixedNow),
          isNull);
    });

    test('staleness', () {
      final r = ExchangeRates(rates: const {'INR': 92}, fetchedAt: fixedNow);
      expect(
          r.isStale(fixedNow.add(const Duration(hours: 1)),
              const Duration(hours: 12)),
          isFalse);
      expect(
          r.isStale(fixedNow.add(const Duration(hours: 13)),
              const Duration(hours: 12)),
          isTrue);
      expect(ExchangeRates.none.isStale(fixedNow, const Duration(hours: 1)),
          isTrue);
    });
  });

  group('models', () {
    test('Salary.of normalizes bounds', () {
      expect(Salary.of(currency: 'usd', min: 0, max: 0), isNull);
      expect(Salary.of(currency: 'usd', min: 200, max: 100),
          const Salary(currency: 'USD', min: 100, max: 200));
      expect(Salary.of(currency: 'USD', min: 5, max: 5),
          const Salary(currency: 'USD', min: 5));
    });

    test('JobItem round-trips its salary; older JSON has none', () {
      final job = makeJob(title: 'Dev').copyWith(salary: s('USD', 1e5, 2e5));
      expect(JobItem.fromJson(viaJson(job.toJson())), job);
      final old = viaJson(makeJob(title: 'Dev').toJson())..remove('salary');
      expect(JobItem.fromJson(old).salary, isNull);
    });

    test('settings salaryCurrency round-trips and clears with ""', () {
      const set = RadarSettings(salaryCurrency: 'INR');
      expect(RadarSettings.fromJson(viaJson(set.toJson())), set);
      expect(set.copyWith(scoreThreshold: 5).salaryCurrency, 'INR');
      expect(set.copyWith(salaryCurrency: '').salaryCurrency, isNull);
      expect(RadarSettings.fromJson(const {}).salaryCurrency, isNull);
    });
  });

  group('adapters', () {
    test('Remotive salary field', () {
      final r = parseFeed(defaultSources[0], fixture('remotive.json'),
          fetchedAt: fixedNow);
      expect(r.items.first.salary, s('USD', 120000, 150000));
    });

    test('RemoteOK numbers; zeros mean none', () {
      final body = jsonEncode([
        {'legal': 'x'},
        {
          'position': 'Dev', 'url': 'https://remoteok.com/1', 'company': 'A',
          'salary_min': 90000, 'salary_max': 120000, //
        },
        {
          'position': 'Ops', 'url': 'https://remoteok.com/2', 'company': 'B',
          'salary_min': 0, 'salary_max': 0, //
        },
      ]);
      final r = parseFeed(defaultSources[1], body, fetchedAt: fixedNow);
      expect(r.items[0].salary, s('USD', 90000, 120000));
      expect(r.items[1].salary, isNull);
    });

    test('description fallback for feeds without a salary field', () {
      final body = jsonEncode({
        'data': [
          {
            'title': 'Backend Entwickler',
            'url': 'https://www.arbeitnow.com/x',
            'company_name': 'C',
            'description':
                '<p>Wir bieten ein Gehalt von 60.000 € - 70.000 € jährlich.</p>',
          },
        ],
      });
      final r = parseFeed(defaultSources[2], body, fetchedAt: fixedNow);
      expect(r.items.single.salary, s('EUR', 60000, 70000));
    });

    test('generic JSON: min/max keys, strings and objects', () {
      const src = FeedSource(
          id: 'c', name: 'c', url: 'https://x.io', kind: FeedKind.json);
      final body = jsonEncode([
        {
          'title': 'A',
          'url': 'https://x.io/a',
          'salary_min': 50000,
          'salary_currency': 'EUR'
        },
        {'title': 'B', 'url': 'https://x.io/b', 'salary': '£40k-£50k'},
        {
          'title': 'C',
          'url': 'https://x.io/c',
          'compensation': {'min': 10, 'max': 20, 'currency': 'CAD'}
        },
      ]);
      final items = parseFeed(src, body, fetchedAt: fixedNow).items;
      expect(items[0].salary, s('EUR', 50000, null));
      expect(items[1].salary, s('GBP', 40000, 50000));
      expect(items[2].salary, s('CAD', 10, 20));
    });
  });
}

Map<String, Object?> viaJson(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;
