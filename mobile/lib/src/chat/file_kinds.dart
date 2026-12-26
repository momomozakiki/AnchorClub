import 'dart:convert';
import 'dart:typed_data';

import 'adts.dart';

/// Which files chat takes (docs/chat.md section 9). The type is read from the bytes and never believed from a name: a program, a web page or a
/// file with macros doesn't pass, whatever it is called. The server checks sizes and types again, but it can't look into a locked file.

const photoLimit = 1048576;
const documentLimit = 10485760;

/// Documents above this wait for a tap, so that nobody's mobile data is used up.
const byItself = 2097152;

const _docx = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
const _xlsx = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const _pptx = 'application/vnd.openxmlformats-officedocument.presentationml.presentation';

const _endings = {
  'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp', 'application/pdf': 'pdf', 'text/plain': 'txt', //
  _docx: 'docx', _xlsx: 'xlsx', _pptx: 'pptx', 'audio/aac': 'aac',
};
bool _isDocument(String type) => !type.startsWith('image/') && !type.startsWith('audio/');
const _names = {'audio/aac': 'Voice message', 'application/pdf': 'PDF', 'text/plain': 'Text', _docx: 'Word', _xlsx: 'Excel', _pptx: 'PowerPoint'};

String extensionOf(String type) => _endings[type] ?? 'bin';
String? typeOfExtension(String ending) => _endings.entries.where((e) => e.value == ending).firstOrNull?.key;
String kindName(String type) => _names[type] ?? (type.startsWith('image/') ? 'Photo' : 'File');
List<String> get documentEndings => [for (final e in _endings.entries) if (_isDocument(e.key)) e.value, 'csv'];

List<String> get documentTypes => [for (final t in _endings.keys) if (_isDocument(t)) t, 'text/csv'];

bool _has(Uint8List b, int at, String s) {
  if (b.length < at + s.length) return false;
  for (var i = 0; i < s.length; i++) {
    if (b[at + i] != s.codeUnitAt(i)) return false;
  }
  return true;
}

/// The type of these bytes, or null when chat doesn't take them.
String? typeOf(Uint8List b) {
  if (b.length > 3 && b[0] == 0xff && b[1] == 0xd8 && b[2] == 0xff) return 'image/jpeg';
  if (_has(b, 0, '\x89PNG\r\n\x1a\n')) return 'image/png';
  if (_has(b, 0, 'RIFF') && _has(b, 8, 'WEBP')) return 'image/webp';
  if (_has(b, 0, '%PDF-')) return 'application/pdf';
  if (_has(b, 0, 'PK\x03\x04')) return _office(b);
  if (isSound(b)) return 'audio/aac';
  if (b.isEmpty || b.contains(0)) return null;
  try {
    utf8.decode(b);
  } on FormatException {
    return null;
  }
  return 'text/plain';
}

/// Word, Excel and PowerPoint files are zip files. Their list of contents says which one it is, and whether programs are inside.
String? _office(Uint8List b) {
  final names = <String>{};
  // The end record, within the last 64 KB, says where the list starts.
  var end = b.length - 22;
  while (end >= 0 && end > b.length - 65557 && !_has(b, end, 'PK\x05\x06')) {
    end--;
  }
  if (end < 0 || !_has(b, end, 'PK\x05\x06')) return null;
  final d = ByteData.sublistView(b);
  var at = d.getUint32(end + 16, Endian.little);
  for (var i = d.getUint16(end + 10, Endian.little); i > 0; i--) {
    if (at + 46 > b.length || !_has(b, at, 'PK\x01\x02')) return null;
    final n = d.getUint16(at + 28, Endian.little);
    if (at + 46 + n > b.length) return null;
    names.add(latin1.decode(Uint8List.sublistView(b, at + 46, at + 46 + n)).toLowerCase());
    at += 46 + n + d.getUint16(at + 30, Endian.little) + d.getUint16(at + 32, Endian.little);
  }
  if (!names.contains('[content_types].xml')) return null;
  if (names.any((n) => n.contains('vbaproject') || n.contains('activex') || n.contains('oleobject') || n.contains('macrosheets') || n.endsWith('.exe') || n.endsWith('.js'))) return null;
  if (names.contains('word/document.xml')) return _docx;
  if (names.contains('xl/workbook.xml')) return _xlsx;
  if (names.contains('ppt/presentation.xml')) return _pptx;
  return null;
}

/// Does this photo carry notes besides the picture, such as where it was taken? When in doubt: yes, and then it is made anew without them.
bool hasNotes(Uint8List b, String type) {
  final d = ByteData.sublistView(b);
  switch (type) {
    case 'image/jpeg':
      var at = 2;
      while (at + 4 <= b.length) {
        if (b[at] != 0xff) return true;
        final m = b[at + 1];
        if (m == 0xff) {
          at++;
          continue;
        }
        // The picture starts. Behind its end some phones hang a film or notes of their own.
        if (m == 0xda) return b[b.length - 2] != 0xff || b[b.length - 1] != 0xd9;
        // Only the plain header, colours, and how it is packed. Anything else is a note.
        if (!(m == 0xe0 || m == 0xe2 || m == 0xee || m == 0xdb || m == 0xc4 || m == 0xdd || m >= 0xc0 && m <= 0xcf)) return true;
        if (m == 0xe2 && !_has(b, at + 4, 'ICC_PROFILE')) return true; // more pictures inside, with notes of their own
        at += 2 + d.getUint16(at + 2);
      }
      return true;
    case 'image/png':
      var at = 8;
      while (at + 12 <= b.length) {
        final n = d.getUint32(at), kind = latin1.decode(Uint8List.sublistView(b, at + 4, at + 8));
        if (kind == 'IEND') return at + 12 + n != b.length; // something hangs behind the picture
        if (!const {'IHDR', 'PLTE', 'IDAT', 'tRNS', 'gAMA', 'cHRM', 'sRGB', 'iCCP', 'sBIT', 'bKGD', 'pHYs', 'cICP'}.contains(kind)) return true;
        at += 12 + n;
      }
      return true;
    case 'image/webp':
      var at = 12;
      while (at + 8 <= b.length) {
        final kind = latin1.decode(Uint8List.sublistView(b, at, at + 4)), n = d.getUint32(at + 4, Endian.little);
        if (!const {'VP8 ', 'VP8L', 'VP8X', 'ALPH', 'ICCP'}.contains(kind)) return true;
        at += 8 + n + (n & 1);
      }
      return at < b.length;
  }
  return true;
}

/// "1.4 MB", "820 KB".
String sizeText(int bytes) => bytes >= 1000000 ? '${(bytes / 1000000).toStringAsFixed(1)} MB' : '${(bytes / 1000).ceil()} KB';

/// The sender's name for a document, safe to show and to save under: no path, no marks that turn text around, and the ending of what it really is.
String saveName(String? name, String type) {
  var n = (name ?? '').replaceAll(RegExp(r'[\x00-\x1f\x7f\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff/\\:*?"<>|]'), '').trim();
  final end = extensionOf(type), dot = n.lastIndexOf('.');
  if (dot > 0 && n.length - dot <= 6) n = n.substring(0, dot);
  n = n.replaceAll(RegExp(r'^\.+|\.+$'), '');
  if (n.length > 80) n = n.substring(0, 80);
  return '${n.isEmpty ? 'AnchorClub ${type.startsWith('image/') ? 'photo' : type.startsWith('audio/') ? 'voice message' : 'document'}' : n}.$end';
}
