import 'dart:convert';

/// Lux1547 v4: one post stored in an offline pack.
class PackedPost {
  const PackedPost({
    required this.postId,
    required this.path,
    required this.size,
    required this.packedAt,
  });

  final int postId;

  /// File name inside the pack directory (not a full path, so the
  /// pack survives the app's storage directory moving).
  final String path;

  final int size;
  final DateTime packedAt;

  Map<String, dynamic> toJson() => {
    'postId': postId,
    'path': path,
    'size': size,
    'packedAt': packedAt.toIso8601String(),
  };

  static PackedPost? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final postId = value['postId'];
    final path = value['path'];
    final size = value['size'];
    final packedAt = value['packedAt'];
    if (postId is! int || path is! String || size is! int) return null;
    return PackedPost(
      postId: postId,
      path: path,
      size: size,
      packedAt: packedAt is String
          ? DateTime.tryParse(packedAt) ?? DateTime(0)
          : DateTime(0),
    );
  }
}

/// Lux1547 v4: the offline pack manifest for one identity.
class OfflinePack {
  const OfflinePack({this.posts = const []});

  factory OfflinePack.decode(String source) {
    if (source.isEmpty) return const OfflinePack();
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const OfflinePack();
    }
    if (decoded is! List) return const OfflinePack();
    return OfflinePack(
      posts: decoded.map(PackedPost.fromJson).nonNulls.toList(),
    );
  }

  final List<PackedPost> posts;

  bool get isEmpty => posts.isEmpty;

  int get totalSize => posts.fold(0, (sum, post) => sum + post.size);

  bool contains(int postId) => posts.any((e) => e.postId == postId);

  OfflinePack add(PackedPost post) => OfflinePack(
    posts: [...posts.where((e) => e.postId != post.postId), post],
  );

  OfflinePack remove(int postId) =>
      OfflinePack(posts: posts.where((e) => e.postId != postId).toList());

  String encode() => jsonEncode(posts.map((e) => e.toJson()).toList());
}

/// The per-identity pack store: a JSON object mapping identity ids
/// to encoded [OfflinePack]s.
OfflinePack packForIdentity(String store, int identity) {
  if (store.isEmpty) return const OfflinePack();
  final Object? decoded;
  try {
    decoded = jsonDecode(store);
  } on FormatException {
    return const OfflinePack();
  }
  if (decoded is! Map<String, dynamic>) return const OfflinePack();
  final value = decoded['$identity'];
  return value is String ? OfflinePack.decode(value) : const OfflinePack();
}

String storePackForIdentity(String store, int identity, OfflinePack pack) {
  Map<String, dynamic> map = {};
  if (store.isNotEmpty) {
    try {
      final decoded = jsonDecode(store);
      if (decoded is Map<String, dynamic>) map = decoded;
    } on FormatException {
      map = {};
    }
  }
  map['$identity'] = pack.encode();
  return jsonEncode(map);
}
