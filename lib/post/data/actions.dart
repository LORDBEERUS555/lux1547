import 'dart:convert';

import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

extension PostTagging on PostSummary {
  bool hasTag(String tag) {
    if (tag.trim().isEmpty) return false;

    if (tag.contains(':')) {
      String identifier = tag.split(':')[0];
      String value = tag.split(':')[1];
      switch (identifier) {
        case 'id':
          return id == int.tryParse(value);
        case 'rating':
          return rating == Rating.values.asNameMap()[value] ||
              value == rating.title.toLowerCase();
        case 'type':
          return ext.toLowerCase() == value.toLowerCase();
        case 'width':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(width);
        case 'height':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(height);
        case 'filesize':
          NumberRange? range = NumberRange.tryParse(_sizeToBytes(value));
          if (range == null) return false;
          return range.has(size);
        case 'score':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(score);
        case 'favcount':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(favCount);
        case 'fav':
          return isFavorited;
        case 'status':
          return switch (value) {
            'deleted' => isDeleted,
            _ => false,
          };
        case 'uploader':
        case 'user':
          if (value.startsWith('!')) {
            return uploaderId == int.tryParse(value.substring(1));
          }
          return uploaderName?.toLowerCase() == value;
        case 'userid':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(uploaderId);
        case 'username':
          return uploaderName?.toLowerCase() == value;
        case 'pool':
          return pools?.contains(int.tryParse(value)) ?? false;
        case 'tagcount':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(allTags.length);
      }
    }

    if (tag.contains('*')) {
      final RegExp pattern = RegExp(
        '^${RegExp.escape(tag.toLowerCase()).replaceAll(r'\*', '.*')}\$',
      );
      return allTags.any(pattern.hasMatch);
    }

    return allTags.contains(tag.toLowerCase());
  }
}

final RegExp _sizeUnit = RegExp(
  r'(\d+(?:\.\d+)?)\s*(kb|mb|b)',
  caseSensitive: false,
);

/// Rewrites the units in a filesize expression into plain byte counts.
String _sizeToBytes(String value) => value.replaceAllMapped(_sizeUnit, (match) {
  final double number = double.parse(match.group(1)!);
  final int factor = switch (match.group(2)!.toLowerCase()) {
    'kb' => 1024,
    'mb' => 1048576,
    _ => 1,
  };
  return (number * factor).truncate().toString();
});

final RegExp _tagPrefix = RegExp(r'^[~-]+');

extension PostDenying on PostSummary {
  bool isDeniedBy(List<String> denylist) =>
      getDeniers(denylist).iterator.moveNext();

  Iterable<String> getDeniers(List<String> denylist) sync* {
    for (String line in denylist) {
      line = line.trim().toLowerCase();
      if (line.isEmpty || line.startsWith('#')) continue;

      line = line.replaceFirst(RegExp(r' #.*$'), '').trim();
      if (line.isEmpty) continue;

      bool pass = true;
      bool isOptional = false;
      bool hasOptional = false;

      for (String tag in line.split(' ')) {
        if (tag.isEmpty) continue;

        bool optional = false;
        bool inverted = false;

        final String? prefix = _tagPrefix.stringMatch(tag);
        if (prefix != null) {
          optional = prefix.contains('~');
          inverted = prefix.contains('-');
          tag = tag.substring(prefix.length);
        }

        if (tag.isEmpty) continue;

        bool matches = hasTag(tag);

        if (inverted) {
          matches = !matches;
        }

        if (optional) {
          isOptional = true;
          if (matches) {
            hasOptional = true;
          }
        } else {
          if (!matches) {
            pass = false;
            break;
          }
        }
      }

      if (pass && isOptional) {
        pass = hasOptional;
      }

      if (!pass) continue;

      yield line;
    }
  }
}

extension PostComic on PostSummary {
  /// Lux1547 v3: a post is a comic when it belongs to a pool or
  /// carries the `comic` tag. Pool membership is part of the post
  /// payload, so this needs no extra requests.
  bool get isComic => (pools?.isNotEmpty ?? false) || allTags.contains('comic');
}

enum PostType { image, video, unsupported }

extension PostTyping on PostSummary {
  PostType get type {
    switch (ext) {
      case 'mp4':
      case 'webm':
        if (PlatformCapabilities.hasVideos) {
          return PostType.video;
        }
        return PostType.unsupported;
      case 'swf':
        return PostType.unsupported;
      default:
        return PostType.image;
    }
  }
}

extension PostShaping on PostSummary {
  double get aspectRatio => width > 0 && height > 0 ? width / height : 1;
}

/// Lux1547 v3: one playable rendition of a video post — the original
/// file or one of the sample renditions the API provides.
class VideoVariant {
  const VideoVariant({
    required this.url,
    required this.width,
    required this.height,
    required this.original,
  });

  final String url;
  final int width;
  final int height;
  final bool original;

  int get pixels => width * height;

  /// The "p" number: the shorter side, so portrait videos label the
  /// same way as landscape ones (1080x1920 is still "1080p").
  int get definition => width < height ? width : height;

  String get label => original ? 'Original (${definition}p)' : '${definition}p';

  String get shortLabel => original ? 'Original' : '${definition}p';
}

extension PostVideoPlaying on Post {
  /// All playable renditions, largest first. Built from the post's
  /// variant map (original + samples); posts without a variant map
  /// have just the original file.
  List<VideoVariant> get videoVariants {
    final Map<String, VideoVariant> byUrl = {};
    if (file != null) {
      byUrl[file!] = VideoVariant(
        url: file!,
        width: width,
        height: height,
        original: true,
      );
    }
    if (variants != null) {
      for (final MapEntry(:key, :value) in variants!.entries) {
        if (value == null) continue;
        if (!value.endsWith('mp4') && !value.endsWith('webm')) continue;
        final List<String> dimensions = key.split('x');
        if (dimensions.length != 2) continue;
        final int? w = int.tryParse(dimensions[0]);
        final int? h = int.tryParse(dimensions[1]);
        if (w == null || h == null) continue;
        byUrl.putIfAbsent(
          value,
          () => VideoVariant(
            url: value,
            width: w,
            height: h,
            original: value == file,
          ),
        );
      }
    }
    return byUrl.values.toList()..sort((a, b) => b.pixels.compareTo(a.pixels));
  }

  VideoVariant? variantForUrl(String? url) {
    if (url == null) return null;
    for (final variant in videoVariants) {
      if (variant.url == url) return variant;
    }
    return null;
  }

  /// The next rendition below [current], or null when [current] is
  /// already the smallest (or unknown).
  VideoVariant? variantBelow(VideoVariant current) {
    final List<VideoVariant> all = videoVariants;
    final int index = all.indexWhere((v) => v.url == current.url);
    if (index < 0 || index + 1 >= all.length) return null;
    return all[index + 1];
  }

  /// The rendition URL the stock "Video resolution" setting picks:
  /// the one whose pixel count is closest to the target.
  String closestVideoUrl(VideoResolution target) {
    String closestUrl = file!;
    int? closestDifference;
    for (final variant in videoVariants) {
      final int difference = (target.pixels - variant.pixels).abs();
      if (closestDifference == null || difference < closestDifference) {
        closestDifference = difference;
        closestUrl = variant.url;
      }
    }
    return closestUrl;
  }

  /// Whether playing [variant] counts as "very heavy" for the
  /// high-quality warning: 1440p or beyond at any size, or 1080p with
  /// a large (high-bitrate) source file.
  bool isHeavyVariant(VideoVariant variant) =>
      variant.pixels >= 2560 * 1440 ||
      (variant.pixels >= 1920 * 1080 && size >= 50 * 1024 * 1024);

  /// The URL playback will use, without watching anything: the
  /// per-post quality override when one is set, otherwise the stock
  /// resolution setting's pick. For use in callbacks, where
  /// [getVideo]'s watches are not allowed.
  String resolvedVideoUrl(VideoService service, Settings settings) =>
      service.qualityOverrideFor(id) ??
      closestVideoUrl(settings.videoResolution.value);

  VideoPlayer? getVideo(BuildContext context) {
    if (type == PostType.video && file != null) {
      // An inactive subtree holds no player, so that a stack of post routes
      // cannot pin one video each.
      if (!TickerMode.valuesOf(context).enabled) return null;

      VideoService service = context.watch<VideoService>();
      Settings settings = context.watch<Settings>();

      // Lux1547 v3: a per-video quality choice (manual switch or the
      // automatic step-down) overrides the global resolution setting
      // for this post only.
      return service.getVideo(resolvedVideoUrl(service, settings));
    }
    return null;
  }
}

extension PostDownloading on Post {
  String get downloadFileName {
    final String file = '$id.$ext';
    final List<String> artists = filterArtists(tags['artist'] ?? const []);
    if (artists.isEmpty) return file;
    final String named = '${artists.join(', ')} - $file';
    if (utf8.encode(named).length > 255) return file;
    return named;
  }
}

extension PostLinking on Post {
  static String getPostLink(int id) => '/posts/$id';

  String get link => getPostLink(id);
}

extension PostVoting on Post {
  Post withVote({required bool upvote, required bool replace}) {
    final result = applyVote(
      score: score,
      vote: vote,
      upvote: upvote,
      replace: replace,
    );
    return copyWith(score: result.score, vote: result.vote);
  }
}
