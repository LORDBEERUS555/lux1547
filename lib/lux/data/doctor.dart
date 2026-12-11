// Lux1547 v4: Download doctor analysis. Pure logic over a listing
// of the download directory plus the permanent download records,
// so it can be tested without a filesystem.

/// One file found in the download directory.
class DoctorFile {
  const DoctorFile({
    required this.name,
    required this.size,
    this.hash,
    this.modified,
  });

  final String name;
  final int size;

  /// Content hash, when the scan computed one (only files that
  /// share a size with another file get hashed).
  final String? hash;

  final DateTime? modified;

  DoctorFile copyWith({String? hash}) => DoctorFile(
    name: name,
    size: size,
    hash: hash ?? this.hash,
    modified: modified,
  );

  /// The post id encoded in the file name, following the download
  /// naming scheme (`<id>.<ext>` or `<artists> - <id>.<ext>`).
  int? get postId {
    final base = name.split('.').first;
    final tail = base.split(' - ').last.trim();
    return int.tryParse(tail);
  }
}

enum DoctorIssueKind {
  /// A zero-byte file: the download never really landed.
  broken,

  /// The same post saved as more than one file.
  duplicatePost,

  /// Byte-identical content under different names.
  duplicateContent,

  /// A download record whose file is gone from the directory.
  missingFile,
}

class DoctorIssue {
  const DoctorIssue({
    required this.kind,
    required this.title,
    required this.detail,
    this.file,
    this.postId,
  });

  final DoctorIssueKind kind;
  final String title;
  final String detail;

  /// The file to delete for this issue, when the fix is a deletion.
  final DoctorFile? file;

  /// The post whose download record should be forgotten, for
  /// [DoctorIssueKind.missingFile] issues.
  final int? postId;
}

/// Analyses [files] against the downloaded post ids in [records]
/// (post id to download date). Nothing is deleted here; the result
/// is the list the doctor page shows before any cleanup happens.
List<DoctorIssue> analyseDownloads({
  required List<DoctorFile> files,
  required Map<int, DateTime> records,
}) {
  final issues = <DoctorIssue>[];

  for (final file in files) {
    if (file.size == 0) {
      issues.add(
        DoctorIssue(
          kind: DoctorIssueKind.broken,
          title: 'Broken file',
          detail: '${file.name} is empty — the download never landed.',
          file: file,
        ),
      );
    }
  }

  final byPost = <int, List<DoctorFile>>{};
  for (final file in files) {
    final id = file.postId;
    if (id != null) byPost.putIfAbsent(id, () => []).add(file);
  }
  for (final MapEntry(:key, :value) in byPost.entries) {
    if (value.length < 2) continue;
    final sorted = [...value]
      ..sort((a, b) {
        final byTime = (b.modified ?? DateTime(0)).compareTo(
          a.modified ?? DateTime(0),
        );
        return byTime != 0 ? byTime : a.name.compareTo(b.name);
      });
    for (final extra in sorted.skip(1)) {
      issues.add(
        DoctorIssue(
          kind: DoctorIssueKind.duplicatePost,
          title: 'Post #$key saved ${value.length} times',
          detail: '${extra.name} duplicates ${sorted.first.name}.',
          file: extra,
        ),
      );
    }
  }

  final byHash = <String, List<DoctorFile>>{};
  for (final file in files) {
    if (file.hash != null && file.size > 0) {
      byHash.putIfAbsent('${file.size}:${file.hash}', () => []).add(file);
    }
  }
  for (final group in byHash.values) {
    if (group.length < 2) continue;
    // Same-post duplicates are already reported as such.
    if (group.map((e) => e.postId).toSet().length == 1 &&
        group.first.postId != null) {
      continue;
    }
    final sorted = [...group]..sort((a, b) => a.name.compareTo(b.name));
    for (final extra in sorted.skip(1)) {
      issues.add(
        DoctorIssue(
          kind: DoctorIssueKind.duplicateContent,
          title: 'Identical files',
          detail: '${extra.name} is byte-identical to ${sorted.first.name}.',
          file: extra,
        ),
      );
    }
  }

  final present = byPost.keys.toSet();
  for (final id in records.keys) {
    if (!present.contains(id)) {
      issues.add(
        DoctorIssue(
          kind: DoctorIssueKind.missingFile,
          title: 'Post #$id is recorded but missing',
          detail:
              'The file is not in the download folder anymore. '
              'Forgetting the record stops the already-saved warning.',
          postId: id,
        ),
      );
    }
  }

  return issues;
}
