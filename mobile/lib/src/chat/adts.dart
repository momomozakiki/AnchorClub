import 'dart:typed_data';

/// Sound as chat keeps it: AAC in ADTS (docs/chat.md section 8). It is a row of small frames, each with its own header, so a recording that was cut
/// off still plays up to its last whole frame, and its length can be counted and never has to be believed.

const _rates = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000];
const _samples = 1024;

/// How many bytes are whole frames, how many frames, and how long they play. Zero of everything when it isn't sound.
typedef Sound = ({int bytes, int frames, Duration length});

/// Walks through the frames from [from]. Stops at the first byte that isn't one.
Sound soundOf(Uint8List b, {int from = 0}) {
  var at = from, frames = 0, micros = 0.0;
  while (at + 7 <= b.length && b[at] == 0xff && (b[at + 1] & 0xf6) == 0xf0) {
    final rate = (b[at + 2] >> 2) & 15, size = ((b[at + 3] & 3) << 11) | (b[at + 4] << 3) | (b[at + 5] >> 5);
    if (rate >= _rates.length || size < 7 || at + size > b.length) break;
    at += size;
    frames++;
    micros += _samples * 1e6 / _rates[rate];
  }
  return (bytes: at - from, frames: frames, length: Duration(microseconds: micros.round()));
}

/// Only whole frames, from the first byte to the last: nothing hangs in front of, between or behind them.
bool isSound(Uint8List b) => b.length > 7 && b[0] == 0xff && (b[1] & 0xf6) == 0xf0 && soundOf(b).bytes == b.length;

/// Counts frames in pieces that don't end where a frame ends.
class FrameCounter {
  Uint8List _rest = Uint8List(0);
  int frames = 0, bytes = 0;
  Duration length = Duration.zero;

  /// Returns the whole frames of what came so far and wasn't given back yet, up to [until].
  Uint8List add(List<int> piece, {required Duration until}) {
    final all = Uint8List.fromList([..._rest, ...piece]);
    var at = 0;
    while (length < until) {
      final one = _one(all, at);
      if (one == null || length + one.length > until) break;
      at += one.bytes;
      frames++;
      length += one.length;
    }
    bytes += at;
    _rest = Uint8List.sublistView(all, at);
    return Uint8List.sublistView(all, 0, at);
  }

  static Sound? _one(Uint8List b, int at) {
    if (at + 7 > b.length) return null;
    final size = ((b[at + 3] & 3) << 11) | (b[at + 4] << 3) | (b[at + 5] >> 5);
    if (size < 7 || at + size > b.length) return null;
    final s = soundOf(Uint8List.sublistView(b, at, at + size));
    return s.frames == 1 ? s : null;
  }
}

/// "1:05"
String lengthText(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
