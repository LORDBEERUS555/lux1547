import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Lux1547 v5.7.1: photo plumbing for Arstar's vision calls.
///
/// Two live v5.7 bugs are fixed here:
///
/// - **The pickers only surfaced PNGs.** The Checker (and
///   Arstar's chat) picked with the picker's generic "image"
///   type, and on Mal's PC only PNG files showed — the JPEGs
///   every phone camera produces were invisible. The pickers
///   now use [arstarPhotoExtensions], an explicit list, on
///   every platform.
/// - **A full-size photo killed the PC's model server.**
///   A 2048×1536 PNG (~2.3 MB) fed to the Checker made
///   llama-server die mid-answer ("Connection closed while
///   receiving data"). Every photo now goes through
///   [prepareArstarPhoto] before any model call, so the
///   model only ever sees a photo sized to what it can chew.

/// The file extensions the photo pickers offer: the common
/// camera and screenshot formats. Lowercase, no leading dots
/// (that is the shape `file_picker`'s custom type wants).
const List<String> arstarPhotoExtensions = [
  'jpg',
  'jpeg',
  'png',
  'webp',
  'gif',
  'bmp',
];

/// The longest edge a photo handed to the model may have.
/// Qwen3-VL reads a photo this size comfortably; a full-size
/// phone photo is several times that and adds nothing the
/// state read (or a chat look) can use. (v5.7.1 capped this
/// at 1024; v5.7.2 tightened it to 768 as a defensive extra
/// after a 1024-edge photo still killed the Windows sidecar
/// — the real v5.7.2 fix is the CPU picture reader in
/// `arstar_qwen.dart`, this just lightens every vision
/// call's encode a little more.)
const int arstarPhotoMaxEdge = 768;

/// JPEG quality for a shrunk photo: visually faithful, and a
/// fraction of the bytes of the original.
const int arstarPhotoJpegQuality = 85;

/// Returns [bytes] made safe to hand to the model: decoded,
/// and — when either edge is longer than [arstarPhotoMaxEdge]
/// — shrunk to fit and re-encoded as JPEG. A photo already
/// small enough is returned untouched, byte for byte. Bytes
/// that do not decode as an image at all are also returned
/// untouched: the model call will fail honestly on them,
/// which beats this helper guessing. (The decode itself is
/// guarded — some of the image library's format sniffers
/// throw on junk input instead of declining it, and a weird
/// file must never crash the ask path.)
Uint8List prepareArstarPhoto(Uint8List bytes) {
  final img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } on Object {
    return bytes;
  }
  if (decoded == null) return bytes;
  if (decoded.width <= arstarPhotoMaxEdge &&
      decoded.height <= arstarPhotoMaxEdge) {
    return bytes;
  }
  // Bake any EXIF orientation in before the resize: the
  // re-encode below drops the flag, and an un-baked photo
  // would come out turned on its side.
  final oriented = img.bakeOrientation(decoded);
  final resized = oriented.width >= oriented.height
      ? img.copyResize(oriented, width: arstarPhotoMaxEdge)
      : img.copyResize(oriented, height: arstarPhotoMaxEdge);
  return img.encodeJpg(resized, quality: arstarPhotoJpegQuality);
}
