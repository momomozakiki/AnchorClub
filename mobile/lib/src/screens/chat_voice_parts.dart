import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../chat/adts.dart';
import '../chat/chat_hub.dart';
import '../chat/chat_store.dart';
import '../chat/voice.dart';
import '../theme.dart';
import 'chat_parts.dart';

/// Voice messages in chat (docs/chat-voice.md): the bar while recording, the one before sending, and playing.

/// Play or pause, where it is, how long it is, and how fast.
class VoiceRow extends StatelessWidget {
  const VoiceRow(this.hub, this.id, this.file, this.length, {super.key, required this.ink, this.dot = false, this.onPlay});

  final ChatHub hub;

  /// The message's id, or another name for a sound that isn't in a chat.
  final String id;
  final File file;
  final Duration length;
  final Color ink;

  /// Not listened to yet.
  final bool dot;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: hub.player,
        builder: (context, _) {
          final p = hub.player, on = p.isPlaying(id), at = p.at(id), all = max(1, length.inMilliseconds);
          return Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
              key: Key('play-$id'),
              tooltip: '${on ? 'Pause' : 'Play'} voice message, ${lengthText(length)}',
              icon: Icon(on ? Icons.pause_circle_filled : Icons.play_circle_fill, size: 40, color: ink),
              padding: EdgeInsets.zero,
              onPressed: () async {
                if (hub.recorder.chat != null) return showMessage(context, 'Finish your recording first.');
                if (!on) onPlay?.call();
                await tell(context, p.toggle(id, file, length));
              },
            ),
            Flexible(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  height: 48,
                  child: SliderTheme(
                    data: SliderThemeData(
                        trackHeight: 3, activeTrackColor: ink, thumbColor: ink, inactiveTrackColor: ink.withValues(alpha: .35), overlayShape: SliderComponentShape.noOverlay, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7)),
                    child: Slider(
                      key: Key('place-$id'),
                      value: (at.inMilliseconds / all).clamp(0, 1).toDouble(),
                      label: 'Place in the voice message',
                      semanticFormatterCallback: (v) => '${lengthText(length * v)} of ${lengthText(length)}',
                      onChanged: (v) => p.seek(id, length * v),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (dot) ...[
                      Semantics(label: 'Not played yet', child: const CircleAvatar(key: Key('not-played'), radius: 4, backgroundColor: AppColors.red)),
                      const SizedBox(width: 6),
                    ],
                    Flexible(child: Text(at > Duration.zero ? '${lengthText(at)} / ${lengthText(length)}' : lengthText(length), style: TextStyle(fontSize: 12, color: ink))),
                  ]),
                ),
              ]),
            ),
            if (p.id == id)
              TextButton(
                  key: Key('speed-$id'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: EdgeInsets.zero, foregroundColor: ink),
                  onPressed: p.nextSpeed,
                  child: Text('${p.speed == p.speed.roundToDouble() ? p.speed.toInt() : p.speed}x', semanticsLabel: 'Speed ${p.speed}')),
          ]);
        },
      );
}

/// While somebody speaks: how long, how loud, and Cancel, Stop and Send.
class RecordingBar extends StatefulWidget {
  const RecordingBar(this.recorder, {super.key, required this.onSend});

  final VoiceRecorder recorder;
  final VoidCallback onSend;

  @override
  State<RecordingBar> createState() => _RecordingBarState();
}

class _RecordingBarState extends State<RecordingBar> {
  bool _warned = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.recorder,
        builder: (context, _) {
          final r = widget.recorder, soon = r.length >= VoiceRecorder.warnAt;
          if (soon && !_warned) {
            _warned = true;
            HapticFeedback.mediumImpact();
          }
          final left = VoiceRecorder.longest - r.length;
          return Row(children: [
            IconButton(key: const Key('record-cancel'), tooltip: 'Delete this recording', icon: const Icon(Icons.delete_outline, color: AppColors.red), onPressed: r.cancel),
            const Icon(Icons.mic, size: 20, color: AppColors.red),
            const SizedBox(width: 6),
            Semantics(
              liveRegion: soon,
              child: Text(soon ? '${left.inSeconds} s left' : lengthText(r.length), key: const Key('record-time'), style: TextStyle(fontWeight: FontWeight.w700, color: soon ? AppColors.red : AppColors.navy)),
            ),
            const SizedBox(width: 10),
            Expanded(child: ExcludeSemantics(child: LinearProgressIndicator(value: r.level, minHeight: 6, borderRadius: BorderRadius.circular(3), backgroundColor: AppColors.line))),
            IconButton(key: const Key('record-stop'), tooltip: 'Stop, and listen before sending', icon: const Icon(Icons.stop_circle_outlined, color: AppColors.navy), onPressed: r.stop),
            IconButton.filled(key: const Key('record-send'), tooltip: 'Send voice message', icon: const Icon(Icons.send), onPressed: widget.onSend),
          ]);
        },
      );
}

/// What was recorded and not sent, also after a call or a crash.
class DraftBar extends StatelessWidget {
  const DraftBar(this.hub, this.draft, {super.key, required this.onSend});

  final ChatHub hub;
  final VoiceDraft draft;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) => Row(children: [
        IconButton(
            key: const Key('draft-delete'),
            tooltip: 'Delete this recording',
            icon: const Icon(Icons.delete_outline, color: AppColors.red),
            onPressed: () async {
              if (!await askFirst(context, title: 'Delete this recording?', text: 'It hasn\'t been sent.', yes: 'Delete')) return;
              await hub.player.stop();
              hub.store?.dropDraft(draft.id);
              hub.sync?.changed();
            }),
        Expanded(child: VoiceRow(hub, draft.id, draft.file, draft.length, ink: AppColors.navy)),
        IconButton.filled(key: const Key('draft-send'), tooltip: 'Send voice message', icon: const Icon(Icons.send), onPressed: onSend),
      ]);
}
