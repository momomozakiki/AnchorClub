import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cryptography/dart.dart';
import 'package:cryptography/cryptography.dart' show Mac, SecretBox, SecretBoxAuthenticationError, SecretKey;
import 'package:image/image.dart' as img;

import 'chat_store.dart';
import 'file_kinds.dart';

/// A file ready to be kept and sent: its bytes, and what the others see before they have it.
typedef ReadyFile = ({Uint8List bytes, Map<String, dynamic> details});

/// Why a file can't be sent, in words for the member.
class FileTrouble implements Exception {
  const FileTrouble(this.message);
  final String message;

  @override
  String toString() => message;
}

const longestSide = 1600;

/// The version of a photo that is sent: its longest side 1,600 px at most, 1 MB at most, and without notes such as where it was taken.
/// One that is so already is left as it is, or sending it on would make a second copy everywhere.
Future<ReadyFile> readyPhoto(Uint8List original) async {
  final ui.ImageDescriptor about;
  final ui.ImmutableBuffer buffer;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(original);
    about = await ui.ImageDescriptor.encoded(buffer);
  } catch (_) {
    throw const FileTrouble('This photo can\'t be opened.');
  }
  try {
    final type = typeOf(original), w = about.width, h = about.height;
    if (w * h > 120000000) throw const FileTrouble('This photo is too large.');
    final asIs = type != null && type.startsWith('image/') && max(w, h) <= longestSide && original.length <= photoLimit && !hasNotes(original, type);
    final ui.FrameInfo frame;
    try {
      final codec = await about.instantiateCodec(targetWidth: max(w, h) <= longestSide ? null : (w >= h ? longestSide : null), targetHeight: max(w, h) <= longestSide || w >= h ? null : longestSide);
      frame = await codec.getNextFrame();
      codec.dispose();
    } catch (_) {
      throw const FileTrouble('This photo can\'t be opened.');
    }
    // The phone has turned it the right way round here, as its notes say.
    final wide = frame.image.width, high = frame.image.height;
    final dots = (await frame.image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
    frame.image.dispose();
    final made = await Isolate.run(() => _jpegs(dots, wide, high, whole: !asIs));
    final bytes = asIs ? original : made.whole!;
    if (bytes.length > photoLimit) throw const FileTrouble('This photo is too large.');
    return (bytes: bytes, details: {'type': asIs ? type : 'image/jpeg', 'size': bytes.length, 'print': ChatStore.printOf(bytes), 'w': wide, 'h': high, 'preview': base64.encode(made.small)});
  } finally {
    about.dispose();
    buffer.dispose();
  }
}

/// On white, because a JPEG can't be see-through.
img.Image _onWhite(Uint8List dots, int w, int h) {
  final out = img.Image(width: w, height: h);
  final from = img.Image.fromBytes(width: w, height: h, bytes: dots.buffer, bytesOffset: dots.offsetInBytes, numChannels: 4);
  img.fill(out, color: img.ColorRgb8(255, 255, 255));
  return img.compositeImage(out, from);
}

({Uint8List? whole, Uint8List small}) _jpegs(Uint8List dots, int w, int h, {required bool whole}) {
  final picture = _onWhite(dots, w, h);
  Uint8List? big;
  if (whole) {
    for (final q in [84, 72, 60, 45]) {
      big = img.encodeJpg(picture, quality: q);
      if (big.length <= photoLimit) break;
    }
  }
  final small = img.copyResize(picture, width: w >= h ? min(w, 160) : null, height: w >= h ? null : min(h, 160), interpolation: img.Interpolation.average);
  var q = 60;
  var preview = img.encodeJpg(small, quality: q);
  while (preview.length > 10000 && q > 20) {
    preview = img.encodeJpg(small, quality: q -= 20);
  }
  return (whole: big, small: preview);
}

/// A group's picture: the middle square of a photo, 192 px, as a small JPEG.
Future<Uint8List> readyGroupPicture(Uint8List original) async {
  final ui.Image image;
  try {
    final codec = await ui.instantiateImageCodec(original, targetWidth: 480);
    image = (await codec.getNextFrame()).image;
    codec.dispose();
  } catch (_) {
    throw const FileTrouble('This photo can\'t be opened.');
  }
  final w = image.width, h = image.height;
  final dots = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
  image.dispose();
  return Isolate.run(() {
    final square = img.copyResizeCropSquare(_onWhite(dots, w, h), size: 192, interpolation: img.Interpolation.average);
    var q = 80;
    var out = img.encodeJpg(square, quality: q);
    while (out.length > 28000 && q > 20) {
      out = img.encodeJpg(square, quality: q -= 20);
    }
    return out;
  });
}

/// A document goes as it is, when chat takes its kind.
ReadyFile readyDocument(Uint8List bytes, String name) {
  final type = typeOf(bytes);
  if (type == null || type.startsWith('image/') || type.startsWith('audio/')) {
    throw const FileTrouble('This kind of file can\'t be sent. PDF, Word, Excel, PowerPoint and text can. Old .doc, .xls and .ppt files, and files with macros, can\'t.');
  }
  if (bytes.length > documentLimit) throw const FileTrouble('This document is too large (10 MB at most).');
  final clean = name.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '').trim();
  return (bytes: bytes, details: {'type': type, 'size': bytes.length, 'print': ChatStore.printOf(bytes), 'name': clean.length > 120 ? clean.substring(0, 120) : clean});
}

/// Locks a file with its own key (AES-256-GCM): 12 bytes at random, the locked file, 16 bytes that prove it. 28 bytes more than the file.
Future<Uint8List> sealFile(Uint8List file, String key) => Isolate.run(() async {
      final box = await DartAesGcm.with256bits().encrypt(file, secretKey: SecretKey(_bytes(key)));
      return Uint8List.fromList([...box.nonce, ...box.cipherText, ...box.mac.bytes]);
    });

/// Opens it again. Null when the key doesn't fit or a byte was changed.
Future<Uint8List?> openFile(Uint8List sealed, String key) => sealed.length < 29
    ? Future.value()
    : Isolate.run(() async {
        try {
          final box = SecretBox(Uint8List.sublistView(sealed, 12, sealed.length - 16), nonce: Uint8List.sublistView(sealed, 0, 12), mac: Mac(Uint8List.sublistView(sealed, sealed.length - 16)));
          return Uint8List.fromList(await DartAesGcm.with256bits().decrypt(box, secretKey: SecretKey(_bytes(key))));
        } on SecretBoxAuthenticationError {
          return null;
        }
      });

List<int> _bytes(String hex) => [for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)];
