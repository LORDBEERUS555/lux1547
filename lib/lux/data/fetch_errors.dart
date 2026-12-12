import 'dart:async';

import 'package:dio/dio.dart';

/// Lux1547 v5.3: human fetch errors for feature pages.
///
/// v5.2 taught Arstar's duties to fail in words instead of raw
/// exceptions; the v4 feature pages still had catch-alls like
/// "The digger hit a wall", which say nothing — a DNS hiccup, a
/// timeout and a site error all looked identical, and none of
/// them mentioned the connection. This mapper turns any fetch
/// failure into one short human sentence, by error kind. Pages
/// append their own retry hint ("Pull to try again."). The raw
/// error belongs in the debug log, never on screen.

/// The site label for messages: the host the failed request was
/// actually aimed at (e621.net, e926.net, …), minus any "www.".
/// Falls back to e621 when the error carries no request.
String _siteOf(DioException? error) {
  final host = error?.requestOptions.uri.host;
  if (host == null || host.isEmpty) return 'e621';
  final bare = host.startsWith('www.') ? host.substring(4) : host;
  final dot = bare.indexOf('.');
  return dot > 0 ? bare.substring(0, dot) : bare;
}

/// True when the error text smells like a name-resolution or
/// no-connection failure: the device could not even reach the
/// site. Covers dart:io lookups, Android's Cronet errors (the
/// v5.1 live case: `net::ERR_NAME_NOT_RESOLVED` wrapped in a
/// NetworkClientException inside a DioException) and desktop
/// resolver wording.
bool _looksUnreachable(String text) {
  final lower = text.toLowerCase();
  return lower.contains('err_name_not_resolved') ||
      lower.contains('err_internet_disconnected') ||
      lower.contains('err_network_changed') ||
      lower.contains('err_address_unreachable') ||
      lower.contains('failed host lookup') ||
      lower.contains('no address associated with hostname') ||
      lower.contains('nodename nor servname') ||
      lower.contains('socketexception');
}

bool _looksLikeTimeout(String text) {
  final lower = text.toLowerCase();
  return lower.contains('timed out') ||
      lower.contains('timeout') ||
      lower.contains('err_timed_out');
}

/// Maps any fetch failure to the one human sentence a page
/// shows. Never includes exception text, class names or URIs —
/// those belong in the debug log.
String luxFetchErrorMessage(Object error) {
  DioException? dio;
  if (error is DioException) dio = error;

  // The site answered: an HTTP error is the most specific story.
  final status = dio?.response?.statusCode;
  if (status != null) {
    return '${_siteOf(dio)} answered with an error ($status).';
  }

  final type = dio?.type;
  if (type == DioExceptionType.connectionTimeout ||
      type == DioExceptionType.sendTimeout ||
      type == DioExceptionType.receiveTimeout ||
      error is TimeoutException) {
    return '${_siteOf(dio)} took too long to answer.';
  }

  // Connection failures arrive in many wrappers; match on the
  // dio type first, then on the combined error text.
  final text = [
    error.toString(),
    dio?.error?.toString(),
  ].whereType<String>().join(' ');
  if (type == DioExceptionType.connectionError || _looksUnreachable(text)) {
    return "Couldn't reach ${_siteOf(dio)} — check your internet.";
  }
  if (_looksLikeTimeout(text)) {
    return '${_siteOf(dio)} took too long to answer.';
  }
  return 'Something went wrong while loading.';
}
