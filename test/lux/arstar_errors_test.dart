import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/lux/data/arstar_errors.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lux1547 v5.2: duty failures must reach the chat as one human
/// sentence, never as a raw exception. These tests pin the
/// mapping, including the exact live v5.1 case: a Cronet
/// ERR_NAME_NOT_RESOLVED wrapped in a DioException.
void main() {
  RequestOptions options([String host = 'e621.net']) =>
      RequestOptions(path: 'https://$host/posts.json?limit=10&mode=extended');

  group('arstarDutyErrorMessage', () {
    test('the live v5.1 case: Cronet name-not-resolved in a DioException', () {
      final error = DioException(
        requestOptions: options(),
        error: Exception(
          'NetworkClientException: Exception in CronetUrlRequest: '
          'net::ERR_NAME_NOT_RESOLVED, ErrorCode=1, '
          'InternalErrorCode=-105, Retryable=false',
        ),
      );
      final message = arstarDutyErrorMessage(error);
      expect(
        message,
        "Couldn't reach e621 — your connection couldn't look "
        'the site up. Check your internet and try again.',
      );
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
        StateError('some internal detail'),
      ];
      for (final error in errors) {
        final message = arstarDutyErrorMessage(error);
        expect(message, isNot(contains('Exception')));
        expect(message, isNot(contains('Dio')));
        expect(message, isNot(contains('Cronet')));
        expect(message, isNot(contains('http')));
        expect(message, isNot(contains('uri')));
      }
    });

    test('connectionError type maps to the unreachable message', () {
      final error = DioException(
        requestOptions: options(),
        type: DioExceptionType.connectionError,
      );
      expect(arstarDutyErrorMessage(error), contains("Couldn't reach e621"));
    });

    test('a bare SocketException maps to the unreachable message', () {
      expect(
        arstarDutyErrorMessage(
          const SocketException('Failed host lookup: e621.net'),
        ),
        contains("Couldn't reach e621"),
      );
    });

    test('the site label follows the request host', () {
      final error = DioException(
        requestOptions: options('e926.net'),
        type: DioExceptionType.connectionError,
      );
      expect(arstarDutyErrorMessage(error), contains("Couldn't reach e926"));
    });

    test('dio timeout types map to the timeout message', () {
      for (final type in [
        DioExceptionType.connectionTimeout,
        DioExceptionType.sendTimeout,
        DioExceptionType.receiveTimeout,
      ]) {
        final error = DioException(requestOptions: options(), type: type);
        expect(
          arstarDutyErrorMessage(error),
          'e621 took too long to answer. '
          'Check your internet and try again.',
          reason: '$type',
        );
      }
    });

    test('a dart TimeoutException maps to the timeout message', () {
      expect(
        arstarDutyErrorMessage(TimeoutException('slow')),
        contains('took too long'),
      );
    });

    test('HTTP errors name the status code, nothing else', () {
      for (final status in [403, 429, 500, 503]) {
        final error = DioException(
          requestOptions: options(),
          response: Response(requestOptions: options(), statusCode: status),
        );
        final message = arstarDutyErrorMessage(error);
        expect(message, contains('e621 answered with an error ($status)'));
        expect(message, isNot(contains('Exception')));
      }
    });

    test('anything else gets the generic message', () {
      expect(
        arstarDutyErrorMessage(StateError('boom')),
        'That duty hit a problem. Try again in a bit.',
      );
      expect(
        arstarDutyErrorMessage(Exception('mystery')),
        'That duty hit a problem. Try again in a bit.',
      );
    });
  });
}
