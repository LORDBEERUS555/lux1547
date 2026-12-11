import 'package:e1547/lux/data/r34.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('R34Post.fromJson', () {
    final json = <String, dynamic>{
      'id': 1234,
      'file_url': 'https://rule34.xxx/images/1/abc.jpg',
      'sample_url': 'https://rule34.xxx/samples/1/sample_abc.jpg',
      'preview_url': 'https://rule34.xxx/thumbnails/1/thumbnail_abc.jpg',
      'width': 1000,
      'height': 800,
      'tags': 'wolf solo red_eyes',
      'rating': 'e',
      'score': '42',
      'owner': 'someartist',
      'created_at': '2026-01-02 03:04:05',
      'source': 'https://example.com/art',
      'image': 'abc.jpg',
    };

    test('parses the dapi shape', () {
      final post = R34Post.fromJson(json);
      expect(post.id, 1234);
      expect(post.tags, ['wolf', 'solo', 'red_eyes']);
      expect(post.score, 42);
      expect(post.ext, 'jpg');
      expect(post.createdAt, DateTime(2026, 1, 2, 3, 4, 5));
    });

    test('adapts to the app post model', () {
      final post = R34Post.fromJson(json).toPost(isFavorited: true);
      expect(post.id, 1234);
      expect(post.rating, Rating.e);
      expect(post.isFavorited, isTrue);
      expect(post.tags['general'], ['wolf', 'solo', 'red_eyes']);
      expect(post.aspectRatio, closeTo(1.25, 0.001));
    });
  });

  group('parseR34Date', () {
    test('parses the old Gelbooru format', () {
      expect(
        parseR34Date('01-02-2026 03:04:05'),
        DateTime(2026, 1, 2, 3, 4, 5),
      );
    });

    test('falls back to the epoch on junk', () {
      expect(parseR34Date('someday'), DateTime.fromMillisecondsSinceEpoch(0));
    });
  });
}
