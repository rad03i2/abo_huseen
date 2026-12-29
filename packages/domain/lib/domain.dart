import 'dart:math';

typedef RowData = Map<String, dynamic>;
List<RowData> rows(dynamic v) => (v as List? ?? []).cast<RowData>();
RowData? find(List<RowData> list, dynamic id) =>
    list.where((x) => x['id'] == id).firstOrNull;
const cats = [
  'الأساسات',
  'دنك الطابق الأول',
  'سقف الطابق الأول',
  'دنك الطابق الثاني',
  'سقف الطابق الثاني',
];
const marks = [
  'كامل',
  'نصف',
  'ساعات',
  'غياب',
  'إجازة مدفوعة',
  'إجازة غير مدفوعة',
];
const symbols = ['X', '/', 'س', 'غ', 'إ م', 'إ'];
const week = [
  'السبت',
  'الأحد',
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
];
const labels = {
  'work': 'إنجاز',
  'attendance': 'يومية',
  'payment': 'دفع للعامل',
  'return': 'إعادة للمدير',
  'receipt': 'قبض',
  'allocation': 'توزيع',
  'plan': 'عمل مخطّط',
  'opening': 'رصيد افتتاحي',
  'adjust': 'تسوية',
  'refund': 'رد للمقاول',
  'reverse': 'عكس حركة',
};
const types = {'advance': 'سلفة', 'correction': 'تصحيح'};
const attendanceMarks = ['كامل', 'نصف', 'ساعات', 'غياب'];
const monthNames = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];
String dateDisplay(String d) => d.split('-').reversed.join('-');
String dailyDate(String d) {
  final t = dt(d);
  return '${week[(t.weekday + 1) % 7]} ${t.day} ${monthNames[t.month - 1]} (${isolate(dateDisplay(d))})';
}

String digits(String s) => s.replaceAllMapped(
  RegExp('[٠-٩۰-۹]'),
  (m) => (m[0]!.codeUnitAt(0) % 16).toString(),
);
String searchKey(String s) => digits(
  s.toLowerCase(),
).replaceAll(RegExp('[ً-ٟـ]'), '').replaceAll(RegExp('[أإآ]'), 'ا');
int? number(dynamic n) =>
    int.tryParse(digits('$n').replaceAll(RegExp('[,٬ ]'), ''));
String format(int n, {bool arabic = false}) {
  var s = n.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );
  return arabic
      ? s.replaceAllMapped(
          RegExp('[0-9]'),
          (m) => '٠١٢٣٤٥٦٧٨٩'[int.parse(m[0]!)],
        )
      : s;
}

String isolate(dynamic s) => '\u2066$s\u2069';
String iso(DateTime d) => d.toIso8601String().substring(0, 10);
String get baghdad => iso(DateTime.now().toUtc().add(const Duration(hours: 3)));
DateTime dt(String s) => DateTime.parse('${s}T00:00:00Z');
String shift(String d, int days) => iso(dt(d).add(Duration(days: days)));
String saturday(String d) => shift(d, -((dt(d).weekday + 1) % 7));
String month(String d, [int add = 0]) =>
    iso(DateTime.utc(dt(d).year, dt(d).month + add));
String pretty(String d) {
  const months = [
    'كانون الثاني',
    'شباط',
    'آذار',
    'نيسان',
    'أيار',
    'حزيران',
    'تموز',
    'آب',
    'أيلول',
    'تشرين الأول',
    'تشرين الثاني',
    'كانون الأول',
  ];
  final t = dt(d);
  return '${week[(t.weekday + 1) % 7]}، ${t.day} ${months[t.month - 1]}';
}

String clock(int n) =>
    "${(n ~/ 60).toString().padLeft(2, '0')}:${(n % 60).toString().padLeft(2, '0')}";
String stamp(String t) => DateTime.parse(
  t,
).toUtc().add(const Duration(hours: 3)).toString().substring(0, 16);
List<String> between(String from, String to) => [
  for (var d = from; d.compareTo(to) <= 0; d = shift(d, 1)) d,
];
RowData? effective(dynamic versions, String day) {
  final list =
      rows(versions).where((v) => day.compareTo(v['date']) >= 0).toList()
        ..sort((a, b) => b['date'].compareTo(a['date']));
  return list.firstOrNull;
}

int rounded(int n, int d) => n.sign * ((2 * n.abs() + d) ~/ (2 * d));
int? estimate(RowData t, int regular, int extra, {bool half = false}) {
  final day = number(t['day']),
      s = number(t['standard']),
      price = number(t['extra']);
  if (day == null || s == null || s <= 0 || extra > 0 && price == null)
    return null;
  final basic = half ? rounded(day, 2) : rounded(day * regular, s);
  return basic +
      (extra == 0
          ? 0
          : t['factor'] == true
          ? rounded(day * extra * price!, s * 100)
          : rounded(extra * price!, 60));
}

String operationId() {
  final rng = Random.secure();
  return List.generate(
    16,
    (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}
