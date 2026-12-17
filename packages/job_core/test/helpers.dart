import 'dart:io';

import 'package:job_core/job_core.dart';

final DateTime fixedNow = DateTime.utc(2026, 12, 16, 12);

String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

JobItem makeJob({
  String? id,
  String sourceId = 'test',
  String title = 'Software Engineer',
  String company = 'Acme',
  String location = '',
  bool? remote,
  List<String> tags = const [],
  String description = '',
  String? url,
  DateTime? publishedAt,
  DateTime? fetchedAt,
}) {
  final u =
      url ?? 'https://example.com/jobs/${title.hashCode}-${company.hashCode}';
  return JobItem(
    id: id ?? jobIdForUrl(u),
    sourceId: sourceId,
    title: title,
    company: company,
    location: location,
    remote: remote,
    tags: tags,
    descriptionText: description,
    url: u,
    publishedAt: publishedAt,
    fetchedAt: fetchedAt ?? fixedNow,
  );
}
