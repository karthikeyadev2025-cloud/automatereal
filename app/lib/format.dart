import 'package:intl/intl.dart';

final _inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
final _num = NumberFormat.decimalPattern('en_IN');
final _num2 = NumberFormat('#,##,##0.00', 'en_IN');

double toD(dynamic v) => v == null ? 0 : (v is num ? v.toDouble() : double.tryParse(v.toString()) ?? 0);

String inr(dynamic v) => _inr.format(toD(v));
String bv(dynamic v, {bool decimals = false}) => decimals ? _num2.format(toD(v)) : _num.format(toD(v).round());
String rbp(dynamic v) => '${bv(v)} RB Points';
String count(dynamic v) => _num.format(toD(v).round());

String dateShort(dynamic s) {
  if (s == null) return '—';
  final d = s is DateTime ? s : DateTime.parse(s.toString()).toLocal();
  return DateFormat('dd MMM yyyy').format(d);
}

String dateTime(dynamic s) {
  if (s == null) return '—';
  return DateFormat('dd MMM, hh:mm a').format(DateTime.parse(s.toString()).toLocal());
}

String dayMonth(DateTime d) => DateFormat('dd MMM').format(d);

String titleCase(String? s) =>
    (s ?? '').replaceAll('_', ' ').split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');

String greeting() {
  final h = DateTime.now().hour;
  if (h < 12) return 'Good Morning';
  if (h < 17) return 'Good Afternoon';
  return 'Good Evening';
}

/// Monday of the week containing [d]
DateTime weekStart(DateTime d) => DateTime(d.year, d.month, d.day).subtract(Duration(days: d.weekday - 1));

int isoWeek(DateTime d) {
  final thursday = d.add(Duration(days: 4 - d.weekday));
  final firstJan = DateTime(thursday.year, 1, 1);
  return ((thursday.difference(firstJan).inDays) / 7).floor() + 1;
}
