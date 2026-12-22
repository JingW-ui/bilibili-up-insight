/// 数字格式化：与网页版保持相同口径。
String fmtCount(num value) {
  final double n = value.toDouble();
  if (n >= 100000000) {
    return '${_trim(n / 100000000)}亿';
  }
  if (n >= 10000) {
    return '${_trim(n / 10000)}万';
  }
  return n.toInt().toString();
}

String _trim(double value) {
  final String fixed = value.toStringAsFixed(1);
  return fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
}

String fmtExact(num value) {
  final String raw = value.toInt().toString();
  final StringBuffer out = StringBuffer();
  for (int i = 0; i < raw.length; i++) {
    if (i > 0 && (raw.length - i) % 3 == 0) out.write(',');
    out.write(raw[i]);
  }
  return out.toString();
}

String _pad2(int n) => n < 10 ? '0$n' : '$n';

String fmtDate(int ts) {
  if (ts <= 0) return '—';
  final DateTime d = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
  return '${d.year}-${_pad2(d.month)}-${_pad2(d.day)}';
}

String fmtDateTime(DateTime d) =>
    '${d.year}-${_pad2(d.month)}-${_pad2(d.day)} ${_pad2(d.hour)}:${_pad2(d.minute)}';

String fmtSec(num val) {
  final int sec = val.round().clamp(0, 2147483647);
  final int h = sec ~/ 3600;
  final int m = (sec % 3600) ~/ 60;
  final int s = sec % 60;
  if (h > 0) return '$h:${_pad2(m)}:${_pad2(s)}';
  return '$m:${_pad2(s)}';
}

int parseDurationSec(dynamic val) {
  if (val is num) return val.round().clamp(0, 2147483647);
  final String str = '${val ?? ''}'.trim();
  if (str.isEmpty) return 0;
  if (RegExp(r'^\d+(\.\d+)?$').hasMatch(str)) return double.parse(str).round();
  final List<String> parts = str.split(':');
  int sec = 0;
  for (final String p in parts) {
    final int? n = int.tryParse(p.trim());
    if (n == null) return 0;
    sec = sec * 60 + n;
  }
  return sec < 0 ? 0 : sec;
}

String fmtDuration(num value) {
  final int sec = value.round().clamp(0, 2147483647);
  if (sec >= 3600) {
    final int h = sec ~/ 3600;
    final int m = ((sec % 3600) / 60).round();
    return '$h 小时${m > 0 ? ' $m 分' : ''}';
  }
  final int m = sec ~/ 60;
  final int s = (sec % 60).round();
  if (m >= 1) return '$m 分${s > 0 ? ' $s 秒' : ''}';
  return '$sec 秒';
}

String fmtDays(double? days) {
  if (days == null || !days.isFinite) return '—';
  if (days < 1) return '${(days * 24).round().clamp(1, 24)} 小时';
  if (days < 10) return '${days.toStringAsFixed(1)} 天';
  return '${days.round()} 天';
}

String picUrl(dynamic value) {
  String u = '${value ?? ''}';
  if (u.startsWith('//')) return 'https:$u';
  if (u.startsWith('http://')) return 'https://${u.substring(7)}';
  return u;
}
