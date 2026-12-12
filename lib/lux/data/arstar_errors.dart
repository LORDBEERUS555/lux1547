import 'dart:async';

import 'package:dio/dio.dart';

/// Lux1547 v5.2: human duty errors.
///
/// v5.1's duty runner showed the raw exception in the chat —
/// Mal's "Rank my subscriptions" tap on a phone with a DNS
/// hiccup dumped a full DioException / Cronet stack into the
/// bubble. The failure was the network, not the duty, but a raw
/// exception must never reach the chat. This mapper turns any
/// duty failure into one short human sentence, by error kind;
/// the raw error goes to the debug log only (see the duty
/// runner in arstar_page.dart).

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

/// Maps any duty failure to the one human sentence the chat
/// shows. Never includes exception text, class names or URIs —
/// those belong in the debug log.
String arstarDutyErrorMessage(Object error) {
  DioException? dio;
  if (error is DioException) dio = error;

  // The site answered: an HTTP error is the most specific story.
  final status = dio?.response?.statusCode;
  if (status != null) {
    return '${_siteOf(dio)} answered with an error ($status). '
        'Give it a moment and try again.';
  }

  final type = dio?.type;
  if (type == DioExceptionType.connectionTimeout ||
      type == DioExceptionType.sendTimeout ||
      type == DioExceptionType.receiveTimeout ||
      error is TimeoutException) {
    return '${_siteOf(dio)} took too long to answer. '
        'Check your internet and try again.';
  }

  // Connection failures arrive in many wrappers; match on the
  // dio type first, then on the combined error text.
  final text = [
    error.toString(),
    dio?.error?.toString(),
  ].whereType<String>().join(' ');
  if (type == DioExceptionType.connectionError || _looksUnreachable(text)) {
    return "Couldn't reach ${_siteOf(dio)} — your connection "
        "couldn't look the site up. Check your internet and "
        'try again.';
  }
  if (_looksLikeTimeout(text)) {
    return '${_siteOf(dio)} took too long to answer. '
        'Check your internet and try again.';
  }
  return 'That duty hit a problem. Try again in a bit.';
}
