import 'dart:io';
import 'dart:typed_data';

import 'package:e1547/lux/data/arstar.dart';
import 'package:e1547/lux/data/arstar_image.dart';
import 'package:e1547/lux/data/arstar_qwen.dart';
import 'package:e1547/settings/settings.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// Lux1547 v5.7: the bridge between Arstar's app-side brain
/// (`arstar.dart`) and the one real on-device model: Qwen3-VL
/// 4B, run locally by llama.cpp (`arstar_qwen.dart`). No cloud,
/// no API keys to any AI service — the only network Arstar ever
/// uses is the one-time model download from Hugging Face.
///
/// Gemma is gone. It was Arstar's first brain (LiteRT/MediaPipe)
/// and the v5.6 trial's fallback; Mal ran the trial, Qwen
/// cleared every gate that mattered, and he ruled the swap
/// permanent. The Gemma engine code, its gated download and its
/// token are all removed. Arstar's memory, thread and brief live
/// in the app settings store, not in any model, and carried
/// over untouched. The service's cleanup deletes the old
/// ~3.1 GB Gemma model file when it finds it in app storage,
/// so the space comes back.
class ArstarException implements Exception {
  const ArstarException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ArstarService {
  ArstarService({required this.settings});

  final Settings settings;

  final QwenArstarEngine _qwen = QwenArstarEngine();

  /// The two filenames the removed Gemma engine downloaded its
  /// model under (mobile `.task`, desktop `.litertlm`).
  static const List<String> legacyGemmaFilenames = [
    'gemma-3n-E2B-it-int4.task',
    'gemma-3n-E2B-it-int4.litertlm',
  ];

  /// Deletes a leftover Gemma model file from app storage, if
  /// one is there. Best-effort by design: the old engine kept
  /// its model inside the app's own support/documents folders,
  /// so those are scanned (a few levels deep) for the two known
  /// filenames. Anything else is left exactly where it is, and
  /// every failure is swallowed — cleanup must never break
  /// Arstar. Returns the number of files deleted.
  Future<int> cleanupLegacyGemma() async {
    var deleted = 0;
    try {
      final roots = <Directory>[];
      try {
        roots.add(await getApplicationSupportDirectory());
      } on Object {
        // A missing root just narrows the scan.
      }
      try {
        roots.add(await getApplicationDocumentsDirectory());
      } on Object {
        // Same as above.
      }
      for (final root in roots) {
        deleted += await _deleteLegacyGemmaIn(root, depth: 0);
      }
    } on Object {
      // Best-effort; see the doc comment.
    }
    return deleted;
  }

  Future<int> _deleteLegacyGemmaIn(Directory dir, {required int depth}) async {
    if (depth > 4 || !dir.existsSync()) return 0;
    var deleted = 0;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          if (legacyGemmaFilenames.contains(path.basename(entity.path))) {
            try {
              await entity.delete();
              deleted++;
            } on Object {
              // Locked or already gone; leave it.
            }
          }
        } else if (entity is Directory) {
          deleted += await _deleteLegacyGemmaIn(entity, depth: depth + 1);
        }
      }
    } on Object {
      // An unreadable folder is skipped, not fatal.
    }
    return deleted;
  }

  /// Stops the Qwen runtime (the Windows sidecar process, the
  /// Android model). Called when the model is deleted.
  Future<void> shutdown() => _qwen.shutdown();

  Future<bool> isInstalled() => _qwen.isInstalled();

  /// Downloads the model from its Hugging Face repo. The repo
  /// is ungated — no token, no licence click-through.
  Future<void> download({
    required void Function(int percent) onProgress,
  }) async {
    try {
      await _qwen.download(onProgress: onProgress);
    } on ArstarQwenException catch (e) {
      throw ArstarException(e.message);
    }
  }

  Future<void> deleteModel() => _qwen.deleteModel();

  /// Starts a fresh conversation. Continuity lives in the app's
  /// store, never in engine state, so there is nothing to reset
  /// here — the method stays because the chat page calls it.
  Future<void> newChat() async {}

  /// Lux1547 v5.1: one turn of the persistent conversation. The
  /// composed brief (memory lines + summary + recent thread,
  /// built app-side by `buildArstarBrief`) is the model's whole
  /// context — exactly the same context whether the app was
  /// restarted or not.
  Stream<String> askConversation(String brief, {Uint8List? imageBytes}) =>
      ask(brief, imageBytes: imageBytes);

  /// Asks Arstar something and streams the answer back token by
  /// token. [imageBytes] attaches a picture the model can look
  /// at. Every finished reply records its speed (see
  /// [ArstarSpeed]), shown on the Arstar page.
  ///
  /// [retryWholeAnswer] is passed through to the engine for
  /// single-shot callers (see [askOnce]): a mid-answer
  /// sidecar death re-asks the whole question once instead
  /// of surfacing a partial answer.
  Stream<String> ask(
    String prompt, {
    Uint8List? imageBytes,
    bool retryWholeAnswer = false,
  }) async* {
    // v5.7.1: every photo is shrunk to a model-safe size
    // before the engine ever sees it — a full-resolution
    // photo killed the Windows sidecar mid-answer in v5.7.
    // This is the one choke point: the chat, the duties and
    // the Penis Checker all reach the model through here.
    final preparedImage = imageBytes == null
        ? null
        : prepareArstarPhoto(imageBytes);
    final stopwatch = Stopwatch()..start();
    int? firstTokenMs;
    var chunks = 0;
    try {
      await for (final token in _qwen.ask(
        prompt,
        imageBytes: preparedImage,
        retryWholeAnswer: retryWholeAnswer,
      )) {
        firstTokenMs ??= stopwatch.elapsedMilliseconds;
        chunks++;
        yield token;
      }
    } on ArstarQwenException catch (e) {
      throw ArstarException(e.message);
    }
    stopwatch.stop();
    final tokens = _qwen.lastTokenCount > 0 ? _qwen.lastTokenCount : chunks;
    if (tokens > 0 && firstTokenMs != null) {
      final generationMs = stopwatch.elapsedMilliseconds - firstTokenMs;
      final tps =
          _qwen.lastServerTps ??
          (generationMs > 0 ? tokens * 1000 / generationMs : 0.0);
      if (tps > 0) {
        settings.arstarLastSpeed.value = ArstarSpeed(
          engine: 'qwen',
          tokensPerSecond: tps,
          timeToFirstTokenMs: firstTokenMs,
          tokens: tokens,
          at: DateTime.now(),
        ).encode();
      }
    }
  }

  /// One-shot question with the full answer collected. Used by
  /// the duty actions and the Penis Checker, which need the
  /// whole reply to parse. v5.7.2: single-shot callers get
  /// the engine's whole-read retry — if the Windows sidecar
  /// dies mid-answer, the question is re-asked once from
  /// scratch, so what lands here is a complete answer or
  /// the human death sentence, never half a reply.
  Future<String> askOnce(String prompt, {Uint8List? imageBytes}) async {
    final buffer = StringBuffer();
    await for (final token in ask(
      prompt,
      imageBytes: imageBytes,
      retryWholeAnswer: true,
    )) {
      buffer.write(token);
    }
    return buffer.toString().trim();
  }
}
