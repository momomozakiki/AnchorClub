import 'format.dart';
import 'points_api.dart';

typedef MadeCode = ({String id, String qr, DateTime expires, int amount});

/// Asks the server for a one-time code and returns it, or a message saying why there is none.
///
/// When the connection drops after the server made the code, the retry (same [key]) gets the saved
/// answer without the QR, because a code is shown only once. That code is cancelled, never left open.
/// So is a code that comes after the member left ([stillHere] is false): nobody would ever see it.
///
/// With [holdsPoints] the points already left the balance, so the message says where they are.
Future<({MadeCode? code, String? problem})> makeCode({
  required PointsApi api,
  required RequestKey key,
  required int amount,
  required String noteText,
  required Future<PointsResult> Function(int amount, String? note, String key) create,
  required bool Function() stillHere,
  bool holdsPoints = false,
}) async {
  final note = noteText.trim();
  final r = await create(amount, note.isEmpty ? null : note, key.value);
  key.after(r.ok ? null : r.error);
  if (!r.ok) return (code: null, problem: r.message);
  final id = r['code_id'] as String;
  final qr = r['qr'] as String?;
  final expires = DateTime.parse(r['expires_at'] as String).toLocal();
  if (qr == null || !stillHere()) {
    final c = await api.cancel(id);
    final closed = c.ok || c.error == 'cancelled' || c.error == 'expired';
    return (
      code: null,
      problem: !holdsPoints
          ? 'The connection dropped. Please make the code again.'
          : closed
              ? 'The connection dropped. The points are back in your balance; please try again.'
              : 'The connection dropped. Your points are held in a code that can\'t be shown again. '
                  'They come back to your balance after ${_when(expires)}. Look at History before you try again.',
    );
  }
  return (code: (id: id, qr: qr, expires: expires, amount: amount), problem: null);
}

String _when(DateTime t) => formatDay(t) == 'Today' ? formatTime(t) : '${formatDate(t)} ${formatTime(t)}';
