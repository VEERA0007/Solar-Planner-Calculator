import 'package:calculator/core/usc.dart';
import 'package:flutter_test/flutter_test.dart';

UscRecord _rec(List<UscMonth> months, {DateTime? fetched}) => UscRecord(
      usc: '1234567890',
      discom: kDiscoms.first,
      consumerName: 'Test',
      months: months,
      fetchedAt: fetched ?? DateTime(2026, 11, 29),
    );

UscMonth _m(String label, double units, double bill) => UscMonth(month: label, units: units, bill: bill);

void main() {
  test('reads common bill label formats', () {
    expect(billMonthOf('Nov 2026'), DateTime(2026, 11));
    expect(billMonthOf('NOV-25'), DateTime(2025, 11));
    expect(billMonthOf('November 2026'), DateTime(2026, 11));
    expect(billMonthOf('2026-11'), DateTime(2026, 11));
    expect(billMonthOf('2026-11-01T00:00:00'), DateTime(2026, 11));
    expect(billMonthOf('11/2026'), DateTime(2026, 11));
    expect(billMonthOf('01/11/2026'), DateTime(2026, 11));
    expect(billMonthOf('01-Nov-2026'), DateTime(2026, 11));
    expect(billMonthOf('202511'), DateTime(2025, 11));
    expect(billMonthOf('Latest'), isNull);
    expect(billMonthOf(''), isNull);
  });

  test('window is exactly 12 months ending at the chosen month', () {
    const labels = ['Nov 2025', 'Dec 2025', 'Jan 2026', 'Feb 2026', 'Mar 2026', 'Apr 2026', 'May 2026',
        'Jun 2026', 'Jul 2026', 'Aug 2026', 'Sep 2026', 'Oct 2026', 'Nov 2026'];
    final r = _rec([for (var i = 0; i < labels.length; i++) _m(labels[i], 100.0 + i, 1000.0 + i)]);
    final w = r.window12(DateTime(2026, 10));
    expect(w.months.length, 12);
    expect(w.months.first.month, 'Nov 2025');
    expect(w.months.last.month, 'Oct 2026');
    expect(w.selected.units, 111);
  });

  test('months with no figure are zero and count as 0 in the average', () {
    final r = _rec([_m('Nov 2025', 300, 2400), _m('Dec 2025', 360, 2880)]);
    final w = r.window12(DateTime(2026, 1));
    expect(w.months.first.month, 'Feb 2025');
    expect(w.selected.month, 'Jan 2026');
    expect(w.selected.onPortal, isFalse);
    expect(w.selected.units, 0);
    expect(w.missing, 10);
    expect(w.totalUnits, 660);
    expect(w.avgUnits, 660 / 12);
  });

  test('selected month shows its units and amount', () {
    final r = _rec([_m('Dec 2025', 360, 2880), _m('Jan 2026', 410, 3300)]);
    final w = r.window12(DateTime(2026, 1));
    expect(w.selected.units, 410);
    expect(w.selected.bill, 3300);
    expect(w.selected.onPortal, isTrue);
  });

  test('positional fallback when no label holds a month', () {
    final r = _rec([_m('Bill', 300, 2400), _m('Latest', 410, 3300)], fetched: DateTime(2026, 11, 29));
    final w = r.window12(DateTime(2026, 11));
    expect(w.selected.month, 'Nov 2026');
    expect(w.selected.units, 410);
    expect(w.months[10].units, 300);
  });
}
