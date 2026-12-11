import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/posts.dart';

void main() {
  final post = samplePost(
    id: 5,
    ext: 'webm',
    file: 'https://example.com/original.webm',
    width: 1920,
    height: 1080,
    size: 80 * 1024 * 1024,
    variants: const {
      '1920x1080': 'https://example.com/original.webm',
      '1280x720': 'https://example.com/720.webm',
      '640x360': 'https://example.com/360.webm',
      'broken': 'https://example.com/broken.webm',
      '854x480': null,
    },
  );

  test('variants are deduplicated and sorted largest first', () {
    final variants = post.videoVariants;
    expect(variants, hasLength(3));
    expect(variants.map((v) => v.definition), [1080, 720, 360]);
    expect(variants.first.original, isTrue);
    expect(variants.first.label, 'Original (1080p)');
    expect(variants[1].label, '720p');
    expect(variants[1].shortLabel, '720p');
    expect(variants.first.shortLabel, 'Original');
  });

  test('variantBelow walks down and stops at the smallest', () {
    final variants = post.videoVariants;
    expect(post.variantBelow(variants[0])?.definition, 720);
    expect(post.variantBelow(variants[1])?.definition, 360);
    expect(post.variantBelow(variants[2]), isNull);
  });

  test('closestVideoUrl follows the stock resolution targets', () {
    expect(
      post.closestVideoUrl(VideoResolution.source),
      'https://example.com/original.webm',
    );
    expect(
      post.closestVideoUrl(VideoResolution.high),
      'https://example.com/720.webm',
    );
    expect(
      post.closestVideoUrl(VideoResolution.standard),
      'https://example.com/360.webm',
    );
  });

  test('a post without a variant map has only its original', () {
    final bare = samplePost(id: 6, ext: 'mp4', file: 'https://x/v.mp4');
    expect(bare.videoVariants, hasLength(1));
    expect(bare.videoVariants.single.original, isTrue);
    expect(bare.variantBelow(bare.videoVariants.single), isNull);
  });

  group('heavy rendition threshold', () {
    Post at(int w, int h, int size) => samplePost(
      id: 9,
      ext: 'webm',
      file: 'https://example.com/v.webm',
      width: w,
      height: h,
      size: size,
      variants: {'${w}x$h': 'https://example.com/v.webm'},
    );

    test('1440p is heavy at any size', () {
      final p = at(2560, 1440, 5 * 1024 * 1024);
      expect(p.isHeavyVariant(p.videoVariants.single), isTrue);
    });

    test('1080p is heavy only with a large file', () {
      final big = at(1920, 1080, 80 * 1024 * 1024);
      expect(big.isHeavyVariant(big.videoVariants.single), isTrue);
      final small = at(1920, 1080, 10 * 1024 * 1024);
      expect(small.isHeavyVariant(small.videoVariants.single), isFalse);
    });

    test('720p is never heavy', () {
      final p = at(1280, 720, 200 * 1024 * 1024);
      expect(p.isHeavyVariant(p.videoVariants.single), isFalse);
    });
  });

  group('VideoService quality overrides', () {
    test('overrides are per post and can be cleared', () {
      final service = VideoService();
      expect(service.qualityOverrideFor(5), isNull);
      service.setQualityOverride(5, 'https://example.com/720.webm');
      expect(service.qualityOverrideFor(5), 'https://example.com/720.webm');
      expect(service.qualityOverrideFor(6), isNull);
      service.setQualityOverride(5, null);
      expect(service.qualityOverrideFor(5), isNull);
    });

    test('the heavy-video warning fires only once per post', () {
      final service = VideoService();
      expect(service.hasWarnedHq(5), isFalse);
      service.markWarnedHq(5);
      expect(service.hasWarnedHq(5), isTrue);
      expect(service.hasWarnedHq(6), isFalse);
    });
  });
}
