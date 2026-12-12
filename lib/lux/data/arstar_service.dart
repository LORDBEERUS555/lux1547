import 'dart:io';
import 'dart:typed_data';

import 'package:e1547/lux/data/arstar.dart';
import 'package:e1547/settings/settings.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';
import 'package:flutter_edge_ai_mediapipe/flutter_edge_ai_mediapipe.dart';

/// Lux1547 v5: the bridge between Arstar's app-side brain
/// (`arstar.dart`) and the real on-device model: Google's Gemma 3n
/// E2B, run locally by the LiteRT / MediaPipe engines. No cloud, no
/// API keys to any AI service — the only network Arstar ever uses
/// is the one-time model download from Google's Hugging Face repos.
///
/// Mobile loads the MediaPipe `.task` build; desktop loads the
/// LiteRT-LM `.litertlm` build of the same model.
class ArstarException implements Exception {
  const ArstarException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ArstarService {
  ArstarService({required this.settings});

  final Settings settings;

  InferenceChat? _chat;
  bool _initialized = false;

  static bool get _isMobile => Platform.isAndroid || Platform.isIOS;

  String get modelFilename =>
      _isMobile ? ArstarModel.mobileFilename : ArstarModel.desktopFilename;

  String get _modelUrl =>
      _isMobile ? ArstarModel.mobileUrl : ArstarModel.desktopUrl;

  ModelFileType get _fileType =>
      _isMobile ? ModelFileType.task : ModelFileType.litertlm;

  bool get hasToken => settings.arstarToken.value.trim().isNotEmpty;

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await FlutterEdgeAi.initialize(
      inferenceEngines: const [MediaPipeEngine(), LiteRtLmEngine()],
    );
    _initialized = true;
  }

  Future<bool> isInstalled() async {
    await _ensureInitialized();
    return FlutterEdgeAi.isModelInstalled(modelFilename);
  }

  /// Downloads the model from Google's Hugging Face repo. The
  /// user's own read token is required because Google gates the
  /// repo behind its Gemma licence — see [ArstarModel.licenceUrl].
  Future<void> download({
    required void Function(int percent) onProgress,
  }) async {
    await _ensureInitialized();
    final token = settings.arstarToken.value.trim();
    try {
      await FlutterEdgeAi.installModel(
            modelType: ModelType.gemmaIt,
            fileType: _fileType,
          )
          .fromNetwork(_modelUrl, token: token.isEmpty ? null : token)
          .withProgress(onProgress)
          .install();
    } on DownloadException catch (e) {
      throw ArstarException(_friendlyDownloadError(e.error));
    }
    _chat = null;
  }

  Future<void> deleteModel() async {
    await _ensureInitialized();
    await FlutterEdgeAi.uninstallModel(modelFilename);
    _chat = null;
  }

  String _friendlyDownloadError(DownloadError error) => switch (error) {
    UnauthorizedError() || ForbiddenError() =>
      'Hugging Face refused the download. The model is gated by '
          'Google: open the model page once, accept the Gemma '
          'licence, and check the token is a valid read token.',
    NotFoundError() => 'The model file could not be found.',
    RateLimitedError() =>
      'Hugging Face is rate-limiting downloads. Wait a few minutes '
          'and try again.',
    NetworkError() =>
      'The download failed — check the connection and try again. '
          'It is a ${ArstarModel.sizeLabel} file; Wi-Fi is best.',
    _ => 'The download failed. Try again in a little while.',
  };

  Future<InferenceChat> _ensureChat() async {
    if (_chat != null) return _chat!;
    await _ensureInitialized();
    InferenceModel model;
    try {
      model = await FlutterEdgeAi.getActiveModel(
        maxTokens: 4096,
        preferredBackend: PreferredBackend.gpu,
        supportImage: true,
        maxNumImages: 4,
        supportAudio: false,
      );
    } on Object {
      // Some devices refuse the GPU backend; the CPU path is
      // slower but honest.
      model = await FlutterEdgeAi.getActiveModel(
        maxTokens: 4096,
        preferredBackend: PreferredBackend.cpu,
        supportImage: true,
        maxNumImages: 4,
        supportAudio: false,
      );
    }
    _chat = await model.openChat(
      temperature: 1,
      topK: 64,
      topP: 0.95,
      supportImage: true,
      supportAudio: false,
      modelType: ModelType.gemmaIt,
      systemInstruction: arstarPersona,
    );
    return _chat!;
  }

  /// Starts a fresh conversation (the model forgets the chat so
  /// far). The loaded model itself stays in memory.
  Future<void> newChat() async {
    _chat = null;
  }

  /// Lux1547 v5.1: one turn of the persistent conversation. The
  /// engine chat is reset first, so the composed brief (memory
  /// lines + summary + recent thread, built app-side by
  /// `buildArstarBrief`) is the model's whole context — exactly
  /// the same context whether the app was restarted or not.
  /// Continuity lives in the app's store, never in engine state.
  Stream<String> askConversation(String brief, {Uint8List? imageBytes}) async* {
    _chat = null;
    yield* ask(brief, imageBytes: imageBytes);
  }

  /// Asks the model something and streams the answer back token by
  /// token. [imageBytes] attaches a picture the model can look at.
  Stream<String> ask(String prompt, {Uint8List? imageBytes}) async* {
    final chat = await _ensureChat();
    if (imageBytes != null) {
      await chat.addQueryChunk(
        Message.withImage(text: prompt, imageBytes: imageBytes, isUser: true),
      );
    } else {
      await chat.addQueryChunk(Message.text(text: prompt, isUser: true));
    }
    await for (final response in chat.generateChatResponseAsync()) {
      if (response is TextResponse && response.token.isNotEmpty) {
        yield response.token;
      }
    }
  }

  /// One-shot question with the full answer collected. Used by the
  /// duty actions, which need the whole reply to parse.
  Future<String> askOnce(String prompt, {Uint8List? imageBytes}) async {
    final buffer = StringBuffer();
    await for (final token in ask(prompt, imageBytes: imageBytes)) {
      buffer.write(token);
    }
    return buffer.toString().trim();
  }
}
