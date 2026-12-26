import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../qr_payload.dart';
import '../theme.dart';

typedef ScannerBuilder = Widget Function(void Function(String raw) onCode);

/// The Scan tab. Opens the camera and reads AnchorClub codes only: points, and rewards for the counter. Anything else
/// (a payment QR from another app, a web link) is ignored, never opened.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, required this.onCode, this.scanner});

  /// Called once, with a code that looks like ours.
  final ValueChanged<String> onCode;

  /// Tests pass their own stand-in for the camera.
  final ScannerBuilder? scanner;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _found = false;
  String? _hint;

  void _onCode(String raw) {
    if (_found || !mounted) return;
    final code = parsePointsQr(raw) ?? (parseRewardQr(raw) == null ? null : raw.trim());
    if (code == null) {
      setState(() => _hint = 'That isn\'t an AnchorClub code.');
      return;
    }
    // The camera can report the same code again before it is off.
    setState(() => _found = true);
    widget.onCode(code);
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ColoredBox(
        color: AppColors.navy,
        child: Stack(fit: StackFit.expand, children: [
          if (!_found) widget.scanner?.call(_onCode) ?? _Camera(onCode: _onCode),
          IgnorePointer(
            child: Padding(
              padding: EdgeInsets.only(top: safe.top, bottom: safe.bottom),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _band(const Text('Scan a code', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)), header: true),
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: AspectRatio(aspectRatio: 1, child: CustomPaint(painter: _FramePainter())),
                    ),
                  ),
                ),
                _band(Text(
                  _hint ?? 'Point the camera at the other member\'s AnchorClub code.',
                  key: const Key('scan-hint'),
                  textAlign: TextAlign.center,
                )),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  /// White words on a dark band, so they stay readable whatever the camera sees.
  Widget _band(Widget child, {bool header = false}) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Semantics(
          header: header,
          liveRegion: !header,
          child: DecoratedBox(
            decoration: BoxDecoration(color: const Color(0xCC10294F), borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: DefaultTextStyle.merge(style: const TextStyle(color: Colors.white), child: child),
            ),
          ),
        ),
      );
}

/// The real camera. It owns its controller, so taking this widget away turns the camera off.
/// It also goes off while the app is in the background.
class _Camera extends StatefulWidget {
  const _Camera({required this.onCode});

  final ValueChanged<String> onCode;

  @override
  State<_Camera> createState() => _CameraState();
}

class _CameraState extends State<_Camera> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  late final AppLifecycleListener _lifecycle;
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    // Done here and not by taking the widget away: a hidden app draws no frames, so nothing would go away.
    // Hidden, not merely inactive: the question for camera permission makes the app inactive too.
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _hidden = true;
        _controller.stop();
      },
      onShow: () {
        _hidden = false;
        if (!_controller.value.isStarting) _controller.start();
      },
    );
    // It may have been still starting when the app was hidden.
    _controller.addListener(() {
      if (_hidden && _controller.value.isRunning) _controller.stop();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MobileScanner(
        controller: _controller,
        onDetect: (capture) {
          for (final b in capture.barcodes) {
            final raw = b.rawValue;
            if (raw != null) {
              widget.onCode(raw);
              break;
            }
          }
        },
        errorBuilder: (context, error) => Center(
          child: Padding(
            padding: const EdgeInsets.all(48),
            child: Text(
              error.errorCode == MobileScannerErrorCode.permissionDenied
                  ? 'AnchorClub needs the camera to scan codes. Please allow it in your phone\'s settings.'
                  : 'The camera couldn\'t start. Please close other camera apps and try again.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ),
      );
}

/// Four white corners that show where to hold the code.
class _FramePainter extends CustomPainter {
  const _FramePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide.clamp(0.0, 240.0);
    final box = Rect.fromCenter(center: size.center(Offset.zero), width: side, height: side);
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4;
    const arm = 44.0, r = 20.0;
    for (final (corner, dx, dy) in [
      (box.topLeft, 1.0, 1.0),
      (box.topRight, -1.0, 1.0),
      (box.bottomLeft, 1.0, -1.0),
      (box.bottomRight, -1.0, -1.0),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(corner.dx, corner.dy + arm * dy)
          ..lineTo(corner.dx, corner.dy + r * dy)
          ..quadraticBezierTo(corner.dx, corner.dy, corner.dx + r * dx, corner.dy)
          ..lineTo(corner.dx + arm * dx, corner.dy),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_FramePainter oldDelegate) => false;
}
