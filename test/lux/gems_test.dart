import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/follow/data/favlive.dart';
import 'package:e1547/lux/data/fetch_errors.dart';
import 'package:e1547/lux/data/gems.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lux1547 v5.3: the hidden-gem digger failed every time for a
/// full Favourites Live source set. Root cause, verified live
/// against e621's posts.json: a search may hold at most 40
/// terms in total, metatags included — 39 OR terms plus
/// order:score returned 200, 40 OR terms plus order:score
/// returned HTTP 422 "You cannot search for more than 40 tags
/// at a time". The digger sent up to 50 OR terms plus
/// order:score in one search. These tests pin the chunking
/// that keeps every search under the cap, the merge that
/// reassembles the chunks, and the human error messages that
/// replaced "The digger hit a wall".

Post fakePost(int id, {int score = 10, int favCount = 0}) => Post(
  id: id,
  file: null,
  sample: null,
  preview: null,
  width: 100,
  height: 100,
  ext: 'jpg',
  size: 1000,
  variants: null,
  tags: const {},
  uploaderId: 1,
  uploaderName: 'tester',
  createdAt: DateTime.utc(2026),
  updatedAt: null,
  score: score,
  vote: null,
  isDeleted: false,
  rating: Rating.s,
  favCount: favCount,
  isFavorited: false,
  commentCount: 0,
  description: '',
  sources: const [],
  pools: null,
  relationships: const Relationships(
    parentId: null,
    hasChildren: false,
    hasActiveChildren: null,
    children: [],
  ),
);

void main() {
  group('chunkFavLiveSources', () {
    test('a full 50-source set splits under the cap with order:score', () {
      final sources = List.generate(50, (i) => 'tag_$i');
      final chunks = chunkFavLiveSources(sources, reservedTerms: 1);
      // 39 sources per chunk leaves room for the order: term.
      expect(chunks.map((c) => c.length), [39, 11]);
      for (final chunk in chunks) {
        expect(chunk.length + 1, lessThanOrEqualTo(e621MaxSearchTerms));
      }
      expect(chunks.expand((c) => c).toList(), sources);
    });

    test('exactly at the cap stays one chunk', () {
      final sources = List.generate(39, (i) => 'tag_$i');
      expect(chunkFavLiveSources(sources, reservedTerms: 1), [sources]);
    });

    test('one over the cap splits into two', () {
      final sources = List.generate(40, (i) => 'tag_$i');
      final chunks = chunkFavLiveSources(sources, reservedTerms: 1);
      expect(chunks.map((c) => c.length), [39, 1]);
    });

    test('no reservation uses the full 40', () {
      final sources = List.generate(41, (i) => 'tag_$i');
      final chunks = chunkFavLiveSources(sources);
      expect(chunks.map((c) => c.length), [40, 1]);
    });

    test('empty and small sets pass through untouched', () {
      expect(chunkFavLiveSources(const []), isEmpty);
      expect(chunkFavLiveSources(const ['a', 'b']), [
        ['a', 'b'],
      ]);
    });

    test('a reservation that eats the whole cap is rejected', () {
      expect(
        () => chunkFavLiveSources(const ['a'], reservedTerms: 40),
        throwsArgumentError,
      );
    });
  });

  group('favLiveOrQuery', () {
    test('wraps terms as a parenthesised OR group', () {
      expect(favLiveOrQuery(const ['a', 'b']), '( ~a ~b )');
      expect(favLiveOrQuery(const ['solo']), '( ~solo )');
    });
  });

  group('mergeGemsById', () {
    test('a post found by two chunks is kept once', () {
      final found = <int, Post>{};
      mergeGemsById(found, [fakePost(1), fakePost(2)]);
      mergeGemsById(found, [fakePost(2), fakePost(3)]);
      expect(found.keys.toSet(), {1, 2, 3});
    });

    test('chunked results rank exactly like one big search', () {
      final all = [
        fakePost(1, score: 100, favCount: 0),
        fakePost(2, score: 90, favCount: 90),
        fakePost(3, score: 50, favCount: 0),
        fakePost(4, score: 10, favCount: 0),
      ];
      final found = <int, Post>{};
      // Two chunks, with post 2 straddling the seam.
      mergeGemsById(found, all.sublist(0, 2));
      mergeGemsById(found, all.sublist(1));
      // Gem scores: post 1 = 100, post 3 = 50, post 4 = 10,
      // post 2 = 90 / (1 + 90/10) = 9.
      expect(rankGems(found.values).map((p) => p.id), [1, 3, 4, 2]);
      expect(
        rankGems(found.values).map((p) => p.id),
        rankGems(all).map((p) => p.id),
      );
    });
  });

  group('luxFetchErrorMessage', () {
    RequestOptions options([String host = 'e621.net']) =>
        RequestOptions(path: 'https://$host/posts.json');

    test('the digger screenshot class: name-not-resolved', () {
      final error = DioException(
        requestOptions: options(),
        error: Exception(
          'NetworkClientException: Exception in CronetUrlRequest: '
          'net::ERR_NAME_NOT_RESOLVED, ErrorCode=1, '
          'InternalErrorCode=-105, Retryable=false',
        ),
      );
      expect(
        luxFetchErrorMessage(error),
        "Couldn't reach e621 — check your internet.",
      );
    });

    test('an HTTP error names the site and the code', () {
      final error = DioException(
        requestOptions: options(),
        response: Response(requestOptions: options(), statusCode: 422),
        type: DioExceptionType.badResponse,
      );
      expect(
        luxFetchErrorMessage(error),
        'e621 answered with an error (422).',
      );
    });

    test('a timeout says the site took too long', () {
      final error = DioException(
        requestOptions: options(),
        type: DioExceptionType.receiveTimeout,
      );
      expect(
        luxFetchErrorMessage(error),
        'e621 took too long to answer.',
      );
      expect(
        luxFetchErrorMessage(TimeoutException('slow')),
        'e621 took too long to answer.',
      );
    });

    test('an unknown failure stays generic and leaks nothing', () {
      final message = luxFetchErrorMessage(
        StateError('some internal detail'),
      );
      expect(message, 'Something went wrong while loading.');
    });

    test('no message ever leaks exception internals', () {
      final errors = <Object>[
        DioException(
          requestOptions: options(),
          error: Exception(
            'NetworkClientException: net::ERR_NAME_NOT_RESOLVED',
          ),
        ),
        DioException(
          requestOptions: options(),
          type: DioExceptionType.connectionError,
          error: const SocketException('Failed host lookup: e621.net'),
        ),
        DioException(
          requestOptions: options(),
          response: Response(requestOptions: options(), statusCode: 503),
          type: DioExceptionType.badResponse,
        ),
        StateError('some internal detail'),
      ];
      for (final error in errors) {
        final message = luxFetchErrorMessage(error);
        expect(message, isNot(contains('Exception')));
        expect(message, isNot(contains('Dio')));
        expect(message, isNot(contains('Cronet')));
        expect(message, isNot(contains('http')));
        expect(message, isNot(contains('uri')));
      }
    });
  });
}
