/// Lux1547 v4: tag suggestions for the upload helper, drawn from
/// the tag sets of the user's own previous uploads. Tags used most
/// often come first; tags already on the post being uploaded are
/// left out.
List<String> suggestUploadTags({
  required Iterable<Iterable<String>> previousUploads,
  Iterable<String> current = const [],
  int limit = 30,
}) {
  final counts = <String, int>{};
  for (final tags in previousUploads) {
    for (final tag in tags.toSet()) {
      counts[tag] = (counts[tag] ?? 0) + 1;
    }
  }
  final present = current.toSet();
  final entries = counts.entries.where((e) => !present.contains(e.key)).toList()
    ..sort((a, b) {
      final byCount = b.value.compareTo(a.value);
      return byCount != 0 ? byCount : a.key.compareTo(b.key);
    });
  return entries.take(limit).map((e) => e.key).toList();
}
