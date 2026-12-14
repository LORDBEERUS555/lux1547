import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/lux/data/arstar_image.dart';
import 'package:e1547/lux/data/arstar_qwen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Lux1547 v5.7.1: the two live Checker bugs, pinned.
///
/// Bug 1: the photo pickers only surfaced PNG files, hiding
/// the JPEGs every phone camera produces. The pickers now
/// take their extension list from [arstarPhotoExtensions].
/// Bug 2: a full-resolution photo killed the Windows
/// llama-server sidecar mid-answer. [prepareArstarPhoto]
/// now shrinks every photo before the model call, and
/// [isArstarServerDeath] recognises a dead sidecar so the
/// engine can restart it and answer in plain words.
///
/// v5.7.2: the shrink was not the whole cure — a shrunken
/// photo still killed the sidecar, while text chat ran
/// fine. The last group pins the escalation rule that
/// moves the picture reader to the CPU after a vision
/// death, and the evidence-keeping constants (the sidecar
/// log's filename, the server-side image token bound).

/// A noisy photo-like image: random pixels, so the encoded
/// bytes are genuinely large like a real camera photo's.
Uint8List noisyPng(int width, int height) {
  final random = Random(42);
  final bytes = Uint8List(width * height * 4);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = random.nextInt(256);
  }
  final image = img.Image.fromBytes(
    width: width,
    height: height,
    bytes: bytes.buffer,
    order: img.ChannelOrder.rgba,
  );
  return img.encodePng(image);
}

void main() {
  group('arstarPhotoExtensions (bug 1: the picker list)', () {
    test('offers the formats phone cameras and screenshots use', () {
      expect(arstarPhotoExtensions, contains('jpg'));
      expect(arstarPhotoExtensions, contains('jpeg'));
      expect(arstarPhotoExtensions, contains('png'));
      expect(arstarPhotoExtensions, contains('webp'));
    });

    test('entries are picker-shaped: lowercase, no dots', () {
      for (final extension in arstarPhotoExtensions) {
        expect(extension, extension.toLowerCase());
        expect(extension.startsWith('.'), isFalse);
        expect(extension, isNotEmpty);
      }
    });
  });

  group('prepareArstarPhoto (bug 2: shrink before the model)', () {
    test('the cap is 768 (v5.7.2 tightened it from 1024)', () {
      expect(arstarPhotoMaxEdge, 768);
    });

    test('the live case: a 2048x1536 PNG comes back model-sized', () {
      final photo = noisyPng(2048, 1536);
      final prepared = prepareArstarPhoto(photo);
      final decoded = img.decodeImage(prepared)!;
      expect(decoded.width, arstarPhotoMaxEdge);
      expect(decoded.height, 576);
      // Re-encoded as JPEG (the FF D8 magic), and far smaller
      // than the full-size original that killed the server.
      expect(prepared[0], 0xFF);
      expect(prepared[1], 0xD8);
      expect(prepared.length, lessThan(photo.length));
    });

    test('a tall photo keeps its shape, long edge capped', () {
      final photo = img.encodePng(img.Image(width: 1000, height: 3000));
      final decoded = img.decodeImage(prepareArstarPhoto(photo))!;
      expect(decoded.height, arstarPhotoMaxEdge);
      expect(decoded.width, inInclusiveRange(255, 257));
    });

    test('a photo already small enough passes through untouched', () {
      final photo = img.encodePng(img.Image(width: 400, height: 300));
      expect(prepareArstarPhoto(photo), equals(photo));
    });

    test('bytes that are not an image pass through untouched', () {
      final junk = Uint8List.fromList([1, 2, 3, 4, 5]);
      expect(prepareArstarPhoto(junk), equals(junk));
    });
  });

  group('isArstarServerDeath (bug 2: spotting a dead sidecar)', () {
    test('the live v5.7 error: connection closed mid-answer', () {
      final error = HttpException(
        'Connection closed while receiving data',
        uri: Uri.parse('http://127.0.0.1:61909/v1/chat/completions'),
      );
      expect(isArstarServerDeath(error), isTrue);
    });

    test('a refused connection to a dead server counts', () {
      expect(
        isArstarServerDeath(
          const SocketException('Connection refused', port: 61909),
        ),
        isTrue,
      );
    });

    test('a Dio connection error counts', () {
      final error = DioException(
        requestOptions: RequestOptions(
          path: 'http://127.0.0.1:61909/v1/chat/completions',
        ),
        type: DioExceptionType.connectionError,
        error: const HttpException('Connection closed while receiving data'),
      );
      expect(isArstarServerDeath(error), isTrue);
    });

    test('a timeout is slow, not dead', () {
      final error = DioException(
        requestOptions: RequestOptions(
          path: 'http://127.0.0.1:61909/v1/chat/completions',
        ),
        type: DioExceptionType.receiveTimeout,
      );
      expect(isArstarServerDeath(error), isFalse);
    });

    test('a server that never started is not a mid-answer death', () {
      const error = ArstarQwenException(
        'The llama-server runner did not start on this PC. '
        'Details: exited or never became ready (ngl 99)',
      );
      expect(isArstarServerDeath(error), isFalse);
    });

    test('unrelated errors are not death', () {
      expect(isArstarServerDeath(StateError('some bug')), isFalse);
    });

    test('the human message carries no exception internals', () {
      expect(arstarServerDiedMessage, isNot(contains('HttpException')));
      expect(arstarServerDiedMessage, isNot(contains('127.0.0.1')));
      expect(arstarServerDiedMessage.toLowerCase(), contains('try again'));
    });
  });

  group('v5.7.2: the picture reader moves to the CPU', () {
    // The live record behind the rule: on Mal's PC, text
    // chat ran fine while every vision call killed the
    // sidecar — at full size in v5.7, and at the shrunken
    // 1024-edge size in v5.7.1. A death on a photo ask
    // indicts the GPU picture reader; a text death does
    // not, and once the reader is on the CPU there is
    // nothing further to escalate.
    test('a death on a photo ask escalates the projector', () {
      expect(
        arstarDeathEscalatesProjector(
          hadImage: true,
          alreadyCpuProjector: false,
        ),
        isTrue,
      );
    });

    test('a death on a text ask does not', () {
      expect(
        arstarDeathEscalatesProjector(
          hadImage: false,
          alreadyCpuProjector: false,
        ),
        isFalse,
      );
    });

    test('an already-CPU projector stays where it is', () {
      expect(
        arstarDeathEscalatesProjector(
          hadImage: true,
          alreadyCpuProjector: true,
        ),
        isFalse,
      );
    });

    test('the sidecar log has a stable filename', () {
      expect(arstarServerLogFilename, 'llama-server.log');
    });

    test('the server-side image token bound is a real bound', () {
      // Above what a 768-edge photo tokenises to (~730), so
      // it never clips a legitimate read; finite, so no
      // image can blow the encode up unbounded.
      expect(arstarImageMaxTokens, greaterThan(730));
      expect(arstarImageMaxTokens, lessThan(4096));
    });
  });
}
