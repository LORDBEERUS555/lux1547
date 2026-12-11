import 'package:e1547/lux/data/doctor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DoctorFile file(String name, int size, {String? hash, DateTime? modified}) =>
      DoctorFile(name: name, size: size, hash: hash, modified: modified);

  group('DoctorFile.postId', () {
    test('parses the plain naming scheme', () {
      expect(file('123.jpg', 1).postId, 123);
    });

    test('parses the artist naming scheme', () {
      expect(file('some artist - 456.png', 1).postId, 456);
    });

    test('unrelated names have no post id', () {
      expect(file('holiday photo.jpg', 1).postId, isNull);
    });
  });

  group('analyseDownloads', () {
    test('flags zero-byte files as broken', () {
      final issues = analyseDownloads(
        files: [file('1.jpg', 0), file('2.jpg', 10)],
        records: const {},
      );
      expect(issues, hasLength(1));
      expect(issues.single.kind, DoctorIssueKind.broken);
      expect(issues.single.file?.name, '1.jpg');
    });

    test('flags extra copies of the same post, keeping the newest', () {
      final issues = analyseDownloads(
        files: [
          file('7.jpg', 10, modified: DateTime(2026)),
          file('artist - 7.jpg', 10, modified: DateTime(2026, 2)),
        ],
        records: const {},
      );
      expect(issues, hasLength(1));
      expect(issues.single.kind, DoctorIssueKind.duplicatePost);
      expect(issues.single.file?.name, '7.jpg');
    });

    test('flags byte-identical files under different posts', () {
      final issues = analyseDownloads(
        files: [
          file('1.jpg', 10, hash: 'abc'),
          file('2.jpg', 10, hash: 'abc'),
          file('3.jpg', 10, hash: 'def'),
        ],
        records: const {},
      );
      expect(issues, hasLength(1));
      expect(issues.single.kind, DoctorIssueKind.duplicateContent);
      expect(issues.single.file?.name, '2.jpg');
    });

    test('same-post identical files are not double-reported', () {
      final issues = analyseDownloads(
        files: [
          file('1.jpg', 10, hash: 'abc', modified: DateTime(2026)),
          file('a - 1.jpg', 10, hash: 'abc', modified: DateTime(2026, 1, 2)),
        ],
        records: const {},
      );
      expect(
        issues.map((e) => e.kind),
        isNot(contains(DoctorIssueKind.duplicateContent)),
      );
    });

    test('flags records whose file is gone', () {
      final issues = analyseDownloads(
        files: [file('1.jpg', 10)],
        records: {1: DateTime(2026), 2: DateTime(2026, 1, 2)},
      );
      expect(issues, hasLength(1));
      expect(issues.single.kind, DoctorIssueKind.missingFile);
      expect(issues.single.postId, 2);
    });

    test('a healthy folder reports nothing', () {
      final issues = analyseDownloads(
        files: [file('1.jpg', 10), file('2.jpg', 20)],
        records: {1: DateTime(2026), 2: DateTime(2026)},
      );
      expect(issues, isEmpty);
    });
  });
}
