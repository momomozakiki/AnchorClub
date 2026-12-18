import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../qr_payload.dart';
import 'confirm_screen.dart';

/// Opens the camera and reads AnchorClub points codes only. Anything else
/// (a payment QR from another app, a web link) is ignored, never opened.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, this.scanner});

  /// Tests pass their own stand-in for the camera.
  final Widget Function(void Function(String raw) onCode)? scanner;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  MobileScannerController? _controller;
  bool _handling = false;
  String? _hint;

  Future<void> _onCode(String raw) async {
    if (_handling) return;
    final code = parsePointsQr(raw);
    if (code == null) {
      setState(() => _hint = 'That isn\'t an AnchorClub points code.');
      return;
    }
    _handling = true;
    await _controller?.stop();
    if (!mounted) return;
    await Navigator.of(context).pushReplacement<bool, void>(
      MaterialPageRoute(builder: (_) => ConfirmScreen(code: code)),
    );
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scanner = widget.scanner?.call(_onCode) ??
        MobileScanner(
          controller: _controller ??= MobileScannerController(
            detectionSpeed: DetectionSpeed.noDuplicates,
            formats: const [BarcodeFormat.qrCode],
          ),
          onDetect: (capture) {
            for (final b in capture.barcodes) {
              final raw = b.rawValue;
              if (raw != null) {
                _onCode(raw);
                break;
              }
            }
          },
          errorBuilder: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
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
    return Scaffold(
      appBar: AppBar(title: const Text('Scan a code')),
      body: Column(
        children: [
          Expanded(child: scanner),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              _hint ?? 'Point the camera at the other member\'s AnchorClub code.',
              key: const Key('scan-hint'),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
