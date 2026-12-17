import 'strings.dart';

/// "5m ago", "3h ago", "2 days ago". Future times count as "just now".
String timeAgo(DateTime time, DateTime now) {
  final d = now.difference(time);
  if (d.inMinutes < 1) return AppStrings.justNow;
  if (d.inHours < 1) return AppStrings.minutesAgo(d.inMinutes);
  if (d.inDays < 1) return AppStrings.hoursAgo(d.inHours);
  return AppStrings.daysAgo(d.inDays);
}

/// Score as shown on chips: whole numbers without a decimal.
String formatScore(double score) => score == score.roundToDouble()
    ? score.toStringAsFixed(0)
    : score.toStringAsFixed(1);
