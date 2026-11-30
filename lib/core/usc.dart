import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

/// The four states covered by the USC lookup.
enum UscRegion {
  telangana('Telangana', 'TG'),
  andhra('Andhra Pradesh', 'AP'),
  odisha('Odisha', 'OD'),
  chhattisgarh('Chhattisgarh', 'CG');

  final String label;
  final String code;
  const UscRegion(this.label, this.code);

  static UscRegion? fromCode(String? c) {
    for (final r in values) {
      if (r.code == c) return r;
    }
    return null;
  }
}

/// One distribution company (DISCOM) inside a state.
class UscDiscom {
  final String code;
  final String name;
  final UscRegion region;

  /// Confirmed USC number lengths for this DISCOM. Empty means not confirmed yet,
  /// so the number can't be matched to it automatically.
  final List<int> usclengths;
  const UscDiscom(this.code, this.name, this.region, {this.usclengths = const []});
}

/// DISCOMs offered for the lookup.
const kDiscoms = <UscDiscom>[
  UscDiscom('TGSPDCL', 'Southern Power Distribution (Hyderabad area)', UscRegion.telangana, usclengths: [9, 10, 11, 12]),
  UscDiscom('TGNPDCL', 'Northern Power Distribution (Warangal / Karimnagar area)', UscRegion.telangana, usclengths: [8]),
  UscDiscom('APSPDCL', 'Southern Power Distribution (Andhra Pradesh)', UscRegion.andhra),
  UscDiscom('APEPDCL', 'Eastern Power Distribution (Visakhapatnam)', UscRegion.andhra),
  UscDiscom('APCPDCL', 'Central Power Distribution (Vijayawada / Guntur)', UscRegion.andhra, usclengths: [13]),
  UscDiscom('TPCODL', 'Central Odisha Distribution', UscRegion.odisha),
  UscDiscom('TPNODL', 'Northern Odisha Distribution', UscRegion.odisha),
  UscDiscom('TPSODL', 'Southern Odisha Distribution', UscRegion.odisha),
  UscDiscom('TPWODL', 'Western Odisha Distribution', UscRegion.odisha),
  UscDiscom('CSPDCL', 'Chhattisgarh State Power Distribution', UscRegion.chhattisgarh),
];

List<UscDiscom> discomsFor(UscRegion r) => kDiscoms.where((d) => d.region == r).toList();

UscDiscom? discomByCode(String? code) {
  for (final d in kDiscoms) {
    if (d.code == code) return d;
  }
  return null;
}

/// USC numbers are 8 to 12 digits. Spaces are ignored.
String? validateUsc(String raw, {UscDiscom? discom}) {
  final v = cleanUscNumber(raw);
  if (v.isEmpty) return 'Enter the USC number';
  if (!RegExp(r'^\d+$').hasMatch(v)) return 'USC number has digits only';
  if (discom != null && discom.usclengths.isNotEmpty) {
    if (!discom.usclengths.contains(v.length)) {
      return '${discom.code} USC numbers are ${discom.usclengths.join(' or ')} digits';
    }
    return null;
  }
  if (v.length < 8 || v.length > 12) return 'USC number is 8 to 12 digits';
  return null;
}

/// DISCOMs whose confirmed length rule matches this number. More than one means the
/// user must choose; none means the number doesn't match any confirmed rule.
List<UscDiscom> detectDiscoms(String raw) {
  final len = cleanUscNumber(raw).length;
  return [for (final d in kDiscoms) if (d.usclengths.contains(len)) d];
}

String cleanUscNumber(String raw) => raw.replaceAll(RegExp(r'\s'), '');

/// One billing month as returned by the portal.
class UscMonth {
  /// Label as shown on the bill, for example "Nov 2026".
  final String month;
  final double units;
  final double bill;
  final double arrears;
  final double paid;
  final double adjust;
  final double balance;

  /// False when the portal had no figure for this month. Units and bill are 0 then.
  final bool onPortal;

  /// True for the current, unpaid bill.
  final bool present;

  const UscMonth({
    required this.month,
    required this.units,
    required this.bill,
    this.arrears = 0,
    this.paid = 0,
    this.adjust = 0,
    this.balance = 0,
    this.onPortal = true,
    this.present = false,
  });

  Map<String, dynamic> toJson() => {
        'month': month,
        'units': units,
        'bill': bill,
        'arrears': arrears,
        'paid': paid,
        'adjust': adjust,
        'balance': balance,
        'onPortal': onPortal,
        'present': present,
      };

  factory UscMonth.fromJson(Map<String, dynamic> j) => UscMonth(
        month: j['month'] as String,
        units: (j['units'] as num).toDouble(),
        bill: (j['bill'] as num).toDouble(),
        arrears: (j['arrears'] as num? ?? 0).toDouble(),
        paid: (j['paid'] as num? ?? 0).toDouble(),
        adjust: (j['adjust'] as num? ?? 0).toDouble(),
        balance: (j['balance'] as num? ?? 0).toDouble(),
        onPortal: j['onPortal'] as bool? ?? true,
        present: j['present'] as bool? ?? false,
      );
}

/// One line of the portal's charge breakup, for example "Energy Chg" = 431.20.
class ChargeLine {
  final String label;
  final double amount;
  const ChargeLine(this.label, this.amount);
}

/// The current bill and service details shown on the official bill card.
class BillDetail {
  final String billNo;
  final String ero;
  final String section;
  final String meterNo;
  final String category;
  final String loadPhase;
  final String meterReading;
  final String billDate;
  final String dueDate;
  final String lastPaid;
  final String disconnDate;
  final double billUnits;
  final double billAmount;
  final double totalPayable;
  final List<ChargeLine> charges;

  const BillDetail({
    this.billNo = '',
    this.ero = '',
    this.section = '',
    this.meterNo = '',
    this.category = '',
    this.loadPhase = '',
    this.meterReading = '',
    this.billDate = '',
    this.dueDate = '',
    this.lastPaid = '',
    this.disconnDate = '',
    this.billUnits = 0,
    this.billAmount = 0,
    this.totalPayable = 0,
    this.charges = const [],
  });

  Map<String, dynamic> toJson() => {
        'billNo': billNo,
        'ero': ero,
        'section': section,
        'meterNo': meterNo,
        'category': category,
        'loadPhase': loadPhase,
        'meterReading': meterReading,
        'billDate': billDate,
        'dueDate': dueDate,
        'lastPaid': lastPaid,
        'disconnDate': disconnDate,
        'billUnits': billUnits,
        'billAmount': billAmount,
        'totalPayable': totalPayable,
        'charges': [for (final c in charges) {'label': c.label, 'amount': c.amount}],
      };

  factory BillDetail.fromJson(Map<String, dynamic> j) => BillDetail(
        billNo: j['billNo'] as String? ?? '',
        ero: j['ero'] as String? ?? '',
        section: j['section'] as String? ?? '',
        meterNo: j['meterNo'] as String? ?? '',
        category: j['category'] as String? ?? '',
        loadPhase: j['loadPhase'] as String? ?? '',
        meterReading: j['meterReading'] as String? ?? '',
        billDate: j['billDate'] as String? ?? '',
        dueDate: j['dueDate'] as String? ?? '',
        lastPaid: j['lastPaid'] as String? ?? '',
        disconnDate: j['disconnDate'] as String? ?? '',
        billUnits: (j['billUnits'] as num? ?? 0).toDouble(),
        billAmount: (j['billAmount'] as num? ?? 0).toDouble(),
        totalPayable: (j['totalPayable'] as num? ?? 0).toDouble(),
        charges: [
          for (final c in (j['charges'] as List? ?? const []))
            ChargeLine((c as Map)['label'] as String, (c['amount'] as num).toDouble()),
        ],
      );
}

/// Everything the portal returned for one USC number, plus when it was fetched.
class UscRecord {
  final String usc;
  final UscDiscom discom;
  final String consumerName;
  final String address;
  final DateTime fetchedAt;

  /// Oldest first. Usually 13 months: the 12 used for averages plus one earlier month.
  final List<UscMonth> months;

  /// Current bill details. Null when the portal did not return them.
  final BillDetail? bill;

  /// Contracted load in kW, and 'single_phase' / 'three_phase' / '' when the portal did not say.
  final double? contractedLoadKw;
  final String phaseType;

  /// Latest bill date as the portal shows it.
  final String billDate;

  /// Every plain value the portal returned with the bill, keyed by the portal's field name.
  final Map<String, String> portalFields;

  const UscRecord({
    required this.usc,
    required this.discom,
    required this.consumerName,
    required this.months,
    required this.fetchedAt,
    this.address = '',
    this.bill,
    this.contractedLoadKw,
    this.phaseType = '',
    this.billDate = '',
    this.portalFields = const {},
  });

  /// The most recent 12 months (oldest first). Missing months count as 0.
  List<UscMonth> get last12 => months.length <= 12 ? months : months.sublist(months.length - 12);

  int get missingMonths => last12.where((m) => !m.onPortal).length;

  /// Months on the portal, out of the months in the list.
  int get verifiedMonths => months.where((m) => m.onPortal).length;

  /// Billed months among the last 12: on the portal, with units or a bill.
  List<UscMonth> get billed => last12.where((m) => m.onPortal && (m.units > 0 || m.bill > 0)).toList();

  /// Number of billed months used for the averages (up to 12).
  int get billedCount => billed.length;

  /// Average units per month over the billed months that are available.
  double get avgUnits => billed.isEmpty ? 0 : totalUnits12 / billed.length;

  /// Average bill per month over the billed months that are available.
  double get avgBill => billed.isEmpty ? 0 : totalBill12 / billed.length;

  double get totalUnits12 => billed.fold<double>(0, (a, m) => a + m.units);
  double get totalBill12 => billed.fold<double>(0, (a, m) => a + m.bill);

  /// Rupees per unit over the billed months.
  double get blendedRate => totalUnits12 > 0 ? totalBill12 / totalUnits12 : 0;

  /// The 12 months ending at [end] (its month included). Months the portal did not return are 0.
  /// If no label holds a month, the entries are placed by position: the list is oldest first and
  /// ends at the month the record was fetched.
  UscWindow window12(DateTime end) {
    final endMonth = DateTime(end.year, end.month);
    final parsed = [for (final m in months) billMonthOf(m.month)];
    final byMonth = <String, UscMonth>{};
    if (parsed.any((d) => d != null)) {
      for (var i = 0; i < months.length; i++) {
        final d = parsed[i];
        if (d != null) byMonth['${d.year}-${d.month}'] = months[i];
      }
    } else {
      final fetched = fetchedAt.toLocal();
      for (var i = 0; i < months.length; i++) {
        final back = months.length - 1 - i;
        final d = DateTime(fetched.year, fetched.month - back);
        byMonth['${d.year}-${d.month}'] = months[i];
      }
    }
    final list = <UscMonth>[];
    for (var i = 11; i >= 0; i--) {
      final d = DateTime(endMonth.year, endMonth.month - i);
      final hit = byMonth['${d.year}-${d.month}'];
      list.add(hit == null
          ? UscMonth(month: billMonthLabel(d), units: 0, bill: 0, onPortal: false)
          : UscMonth(
              month: billMonthLabel(d),
              units: hit.units,
              bill: hit.bill,
              arrears: hit.arrears,
              paid: hit.paid,
              adjust: hit.adjust,
              balance: hit.balance,
              onPortal: hit.onPortal,
              present: hit.present,
            ));
    }
    return UscWindow(list);
  }

  Map<String, dynamic> toJson() => {
        'usc': usc,
        'discom': discom.code,
        'name': consumerName,
        'address': address,
        'fetchedAt': fetchedAt.toIso8601String(),
        'months': months.map((m) => m.toJson()).toList(),
        'bill': bill?.toJson(),
        'contractedLoadKw': contractedLoadKw,
        'phaseType': phaseType,
        'billDate': billDate,
        'portalFields': portalFields,
      };

  /// Returns null when the saved data is damaged or its DISCOM is no longer known.
  static UscRecord? fromJson(Map<String, dynamic> j) {
    try {
      final d = discomByCode(j['discom'] as String?);
      if (d == null) return null;
      final b = j['bill'];
      return UscRecord(
        usc: j['usc'] as String,
        discom: d,
        consumerName: j['name'] as String? ?? '',
        address: j['address'] as String? ?? '',
        fetchedAt: DateTime.parse(j['fetchedAt'] as String),
        months: (j['months'] as List).map((e) => UscMonth.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        bill: b is Map ? BillDetail.fromJson(Map<String, dynamic>.from(b)) : null,
        contractedLoadKw: (j['contractedLoadKw'] as num?)?.toDouble(),
        phaseType: j['phaseType'] as String? ?? '',
        billDate: j['billDate'] as String? ?? '',
        portalFields: (j['portalFields'] as Map?)?.map((k, v) => MapEntry(k.toString(), v.toString())) ?? const {},
      );
    } catch (_) {
      return null;
    }
  }
}

/// Error the UI shows as a message. [message] is safe to display.
class UscException implements Exception {
  final String message;
  const UscException(this.message);
  @override
  String toString() => message;
}

/// The portal wants the security code shown in [image] before it returns a bill.
/// Type the code and fetch again with the same [captchaId].
class UscCaptchaRequired extends UscException {
  final String captchaId;
  final String image;
  const UscCaptchaRequired(String message, {required this.captchaId, required this.image}) : super(message);
}

/// Where the data comes from. The live portal connector implements this per DISCOM.
abstract class UscSource {
  /// Throws [UscException] with a readable message when data can't be fetched.
  /// [captchaId] comes back from a captcha challenge; send it with the typed [captcha].
  Future<UscRecord> fetch({required String usc, required UscDiscom discom, String? captcha, String? captchaId});

  /// True when this DISCOM needs the user to type the captcha shown by the portal.
  bool needsCaptcha(UscDiscom discom);
}

/// Used until a portal connector is configured for a DISCOM. It never invents data.
class UnconfiguredUscSource implements UscSource {
  const UnconfiguredUscSource();

  @override
  bool needsCaptcha(UscDiscom discom) => true;

  @override
  Future<UscRecord> fetch({required String usc, required UscDiscom discom, String? captcha, String? captchaId}) async {
    throw UscException('${discom.code} lookup is not connected yet. No bill data was shown.');
  }
}

/// Saved USC lookups on this device.
class UscStore {
  static const _key = 'usc_records';

  static Future<List<UscRecord>> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw == null) return [];
      final list = jsonDecode(raw) as List;
      return list.map((e) => UscRecord.fromJson(Map<String, dynamic>.from(e as Map))).whereType<UscRecord>().toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<UscRecord> records) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode(records.map((r) => r.toJson()).toList()));
    } catch (_) {
      // Saving is a convenience. The screen still works without it.
    }
  }
}

/// Result of pasting bill rows copied from a portal.
class PastedBills {
  final List<UscMonth> months;

  /// Lines that could not be read.
  final int skipped;
  const PastedBills(this.months, this.skipped);
}

const _monthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

int _monthKey(String label) {
  final y = int.parse(label.substring(4));
  return y * 12 + _monthShort.indexOf(label.substring(0, 3));
}

/// Reads lines like "Nov 2025 360 2580" (month, year, units, bill). Returns rows oldest first.
PastedBills parsePastedBills(String text) {
  final re = RegExp(r"^\s*([A-Za-z]{3})[A-Za-z]*\.?[\s\-/,']*(\d{4})\s+([\d,]+(?:\.\d+)?)\s+([\d,]+(?:\.\d+)?)\s*$");
  final rows = <UscMonth>[];
  var skipped = 0;
  for (final raw in text.split('\n')) {
    if (raw.trim().isEmpty) continue;
    final m = re.firstMatch(raw);
    final idx = m == null ? -1 : _monthShort.indexWhere((x) => x.toLowerCase() == m.group(1)!.toLowerCase());
    if (m == null || idx < 0) {
      skipped++;
      continue;
    }
    rows.add(UscMonth(
      month: '${_monthShort[idx]} ${m.group(2)}',
      units: double.parse(m.group(3)!.replaceAll(',', '')),
      bill: double.parse(m.group(4)!.replaceAll(',', '')),
    ));
  }
  rows.sort((a, b) => _monthKey(a.month).compareTo(_monthKey(b.month)));
  return PastedBills(rows, skipped);
}

/// Turns the captcha image from the portal into bytes. Accepts a data URL or plain base64.
/// Returns null when the text can't be decoded, so the form shows no image instead of failing.
Uint8List? decodeCaptchaImage(String image) {
  if (image.isEmpty) return null;
  final comma = image.indexOf(',');
  final raw = image.startsWith('data:') && comma >= 0 ? image.substring(comma + 1) : image;
  try {
    return base64Decode(raw);
  } catch (_) {
    return null;
  }
}

const _shortMonthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Label for a month as shown on the bill: "Nov 2026".
String billMonthLabel(DateTime d) => '${_shortMonthNames[d.month - 1]} ${d.year}';

/// Reads a bill label into its month. Handles "Nov 2026", "NOV-25", "November 2026",
/// "2026-11", "2026-11-01T00:00:00", "11/2026", "01/11/2026" (day/month/year), "202511".
/// Returns null when the label holds no month.
DateTime? billMonthOf(String label) {
  final t = label.trim().toLowerCase();
  if (t.isEmpty) return null;

  final name = RegExp(r'(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*').firstMatch(t);
  if (name != null) {
    final month = _shortMonthNames.indexWhere((n) => n.toLowerCase() == name.group(1));
    final rest = t.replaceFirst(name.group(0)!, ' ');
    final four = RegExp(r'(?<!\d)(\d{4})(?!\d)').firstMatch(rest);
    final twos = RegExp(r'(?<!\d)(\d{2})(?!\d)').allMatches(rest).map((m) => m.group(1)!).toList();
    final year = four != null ? int.parse(four.group(1)!) : (twos.isNotEmpty ? 2000 + int.parse(twos.last) : null);
    if (month >= 0 && year != null) return DateTime(year, month + 1);
    return null;
  }

  DateTime? make(int year, int month) => (month >= 1 && month <= 12) ? DateTime(year, month) : null;

  final ym = RegExp(r'(?<!\d)(\d{4})[-/.](\d{1,2})(?!\d)').firstMatch(t);
  if (ym != null) return make(int.parse(ym.group(1)!), int.parse(ym.group(2)!));

  final dmy = RegExp(r'(?<!\d)\d{1,2}[-/.](\d{1,2})[-/.](\d{4})(?!\d)').firstMatch(t);
  if (dmy != null) return make(int.parse(dmy.group(2)!), int.parse(dmy.group(1)!));

  final my = RegExp(r'(?<!\d)(\d{1,2})[-/.](\d{4})(?!\d)').firstMatch(t);
  if (my != null) return make(int.parse(my.group(2)!), int.parse(my.group(1)!));

  final compact = RegExp(r'(?<!\d)(\d{4})(\d{2})(?!\d)').firstMatch(t);
  if (compact != null) return make(int.parse(compact.group(1)!), int.parse(compact.group(2)!));

  return null;
}

/// The 12 months ending at a chosen month (oldest first). Months not on the portal count as 0.
class UscWindow {
  /// Exactly 12 entries, oldest first. The last one is the chosen month.
  final List<UscMonth> months;

  const UscWindow(this.months);

  UscMonth get selected => months.last;
  int get verified => months.where((m) => m.onPortal).length;
  int get missing => months.length - verified;
  double get totalUnits => months.fold<double>(0, (a, m) => a + m.units);
  double get totalBill => months.fold<double>(0, (a, m) => a + m.bill);

  /// Average over all 12 months. Months with no figure count as 0.
  double get avgUnits => months.isEmpty ? 0 : totalUnits / months.length;
  double get avgBill => months.isEmpty ? 0 : totalBill / months.length;

  /// Rupees per unit over the 12 months.
  double get blendedRate => totalUnits > 0 ? totalBill / totalUnits : 0;
}
