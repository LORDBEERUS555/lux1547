import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';

/// Lux1547 v4: a post from rule34.xxx, through the Gelbooru dapi.
/// Kept deliberately small: only what the R34 side of the app
/// displays. Converted to the app's [Post] model for display.
class R34Post {
  const R34Post({
    required this.id,
    required this.fileUrl,
    required this.sampleUrl,
    required this.previewUrl,
    required this.width,
    required this.height,
    required this.tags,
    required this.rating,
    required this.score,
    required this.owner,
    required this.createdAt,
    required this.source,
    required this.fileName,
  });

  factory R34Post.fromJson(Map<String, dynamic> json) {
    String text(String key) => json[key]?.toString() ?? '';
    int number(String key) {
      final value = json[key];
      if (value is int) return value;
      if (value is String) return int.tryParse(value) ?? 0;
      return 0;
    }

    return R34Post(
      id: number('id'),
      fileUrl: text('file_url'),
      sampleUrl: text('sample_url'),
      previewUrl: text('preview_url'),
      width: number('width'),
      height: number('height'),
      tags: text('tags').split(' ').where((e) => e.isNotEmpty).toList(),
      rating: text('rating'),
      score: number('score'),
      owner: text('owner'),
      createdAt: parseR34Date(text('created_at')),
      source: text('source'),
      fileName: text('image'),
    );
  }

  final int id;
  final String fileUrl;
  final String? sampleUrl;
  final String? previewUrl;
  final int width;
  final int height;
  final List<String> tags;
  final String rating;
  final int score;
  final String owner;
  final DateTime createdAt;
  final String source;
  final String fileName;

  String get ext {
    final dot = fileName.lastIndexOf('.');
    return dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
  }

  /// Adapts this post to the app's post model so the stock tiles
  /// and image widgets render it. Fields the Gelbooru API does not
  /// expose (favourite and comment counts) are zero.
  Post toPost({bool isFavorited = false}) => Post(
    id: id,
    file: fileUrl.isEmpty ? null : fileUrl,
    sample: sampleUrl ?? fileUrl,
    preview: previewUrl ?? sampleUrl ?? fileUrl,
    width: width,
    height: height,
    ext: ext,
    size: 0,
    variants: null,
    tags: {'general': tags},
    uploaderId: 0,
    uploaderName: owner.isEmpty ? null : owner,
    createdAt: createdAt,
    updatedAt: null,
    score: score,
    vote: null,
    isDeleted: false,
    rating: switch (rating) {
      'q' => Rating.q,
      'e' => Rating.e,
      _ => Rating.s,
    },
    favCount: 0,
    isFavorited: isFavorited,
    commentCount: 0,
    description: '',
    sources: [if (source.isNotEmpty) source],
    pools: null,
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: null,
      children: [],
    ),
  );
}

/// Parses the date formats rule34.xxx answers with: ISO-like
/// `yyyy-MM-dd HH:mm:ss` and the older Gelbooru `MM-dd-yyyy
/// HH:mm:ss`. Falls back to the epoch when unrecognised.
DateTime parseR34Date(String value) {
  final direct = DateTime.tryParse(value);
  if (direct != null) return direct;
  final match = RegExp(
    r'^(\d{2})-(\d{2})-(\d{4})[ T](\d{2}):(\d{2}):(\d{2})$',
  ).firstMatch(value.trim());
  if (match != null) {
    return DateTime(
      int.parse(match.group(3)!),
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(4)!),
      int.parse(match.group(5)!),
      int.parse(match.group(6)!),
    );
  }
  return DateTime.fromMillisecondsSinceEpoch(0);
}

/// Lux1547 v4: a minimal Gelbooru dapi client for rule34.xxx.
/// API access there needs the user's own account credentials: a
/// user id and API key from their rule34.xxx account settings,
/// entered in the app's settings and sent as query parameters.
class R34Client {
  R34Client({required this.userId, required this.apiKey, Dio? dio})
    : dio = dio ?? Dio();

  static const String host = 'https://rule34.xxx';

  final String userId;
  final String apiKey;
  final Dio dio;

  bool get hasCredentials => userId.isNotEmpty && apiKey.isNotEmpty;

  Map<String, dynamic> _params(Map<String, dynamic> extra) => {
    'page': 'dapi',
    's': 'post',
    'q': 'index',
    'json': 1,
    if (hasCredentials) 'user_id': userId,
    if (hasCredentials) 'api_key': apiKey,
    ...extra,
  };

  List<R34Post> _decode(Object? data) {
    final List<dynamic> list = switch (data) {
      List list => list,
      Map map when map['post'] is List => map['post'] as List,
      _ => const [],
    };
    return list
        .whereType<Map<String, dynamic>>()
        .map(R34Post.fromJson)
        .where((post) => post.id > 0 && post.fileUrl.isNotEmpty)
        .toList();
  }

  /// One page of posts for [tags]. Gelbooru pages are zero-based
  /// (`pid`), unlike e621's one-based pages.
  Future<List<R34Post>> page({
    required String tags,
    int page = 0,
    int limit = 40,
  }) async {
    final response = await dio.get(
      '$host/index.php',
      queryParameters: _params({'tags': tags, 'pid': page, 'limit': limit}),
    );
    return _decode(response.data);
  }

  Future<R34Post?> byId(int id) async {
    final response = await dio.get(
      '$host/index.php',
      queryParameters: _params({'id': id}),
    );
    final posts = _decode(response.data);
    return posts.isEmpty ? null : posts.first;
  }

  String postUrl(int id) => '$host/index.php?page=post&s=view&id=$id';
}
