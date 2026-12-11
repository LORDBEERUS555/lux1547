import 'dart:convert';

/// Lux1547 v4: a named bundle of search tags, fired as one search
/// in a single tap.
class TagBundle {
  const TagBundle({required this.name, required this.tags});

  final String name;
  final String tags;

  /// The bundle as a search string.
  String get query => tags.trim();

  Map<String, dynamic> toJson() => {'name': name, 'tags': tags};

  static TagBundle? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final name = value['name'];
    final tags = value['tags'];
    if (name is! String || tags is! String) return null;
    if (name.trim().isEmpty || tags.trim().isEmpty) return null;
    return TagBundle(name: name, tags: tags);
  }
}

/// Lux1547 v4: all of one identity's tag bundles.
class TagBundles {
  const TagBundles({this.bundles = const []});

  factory TagBundles.decode(String source) {
    if (source.isEmpty) return const TagBundles();
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const TagBundles();
    }
    if (decoded is! List) return const TagBundles();
    return TagBundles(
      bundles: decoded.map(TagBundle.fromJson).nonNulls.toList(),
    );
  }

  final List<TagBundle> bundles;

  bool get isEmpty => bundles.isEmpty;

  /// Adds a bundle, replacing any bundle with the same name
  /// (compared case-insensitively).
  TagBundles add(TagBundle bundle) {
    final kept = bundles
        .where((e) => e.name.toLowerCase() != bundle.name.toLowerCase())
        .toList();
    return TagBundles(bundles: [...kept, bundle]);
  }

  TagBundles remove(String name) => TagBundles(
    bundles: bundles
        .where((e) => e.name.toLowerCase() != name.toLowerCase())
        .toList(),
  );

  String encode() => jsonEncode(bundles.map((e) => e.toJson()).toList());
}

/// Decodes the per-identity bundle store: a JSON object mapping
/// identity ids to encoded [TagBundles].
TagBundles bundlesForIdentity(String store, int identity) {
  if (store.isEmpty) return const TagBundles();
  final Object? decoded;
  try {
    decoded = jsonDecode(store);
  } on FormatException {
    return const TagBundles();
  }
  if (decoded is! Map<String, dynamic>) return const TagBundles();
  final value = decoded['$identity'];
  return value is String ? TagBundles.decode(value) : const TagBundles();
}

/// Returns [store] with [identity]'s bundles replaced by [bundles].
String storeBundlesForIdentity(String store, int identity, TagBundles bundles) {
  Map<String, dynamic> map = {};
  if (store.isNotEmpty) {
    try {
      final decoded = jsonDecode(store);
      if (decoded is Map<String, dynamic>) map = decoded;
    } on FormatException {
      map = {};
    }
  }
  map['$identity'] = bundles.encode();
  return jsonEncode(map);
}
