import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';

class PinScreen extends StatefulWidget {
  const PinScreen({super.key});

  @override
  State<PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends State<PinScreen> {
  final _password = TextEditingController();
  final _pin = TextEditingController();
  final _pin2 = TextEditingController();
  bool _busy = false;

  Future<void> _save() async {
    if (!RegExp(r'^\d{6}$').hasMatch(_pin.text)) {
      showMessage(context, 'The PIN must be 6 digits.');
      return;
    }
    if (_pin.text != _pin2.text) {
      showMessage(context, 'The two PINs don\'t match.');
      return;
    }
    setState(() => _busy = true);
    final r = await AppScope.apiOf(context).setPin(_password.text, _pin.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (r.ok) {
      showMessage(context, 'Your points PIN is set.');
      Navigator.of(context).pop();
    } else {
      showMessage(context, r.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Points PIN')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          const Text('You need this 6-digit PIN to pay a code or make a Send code. '
              'Your login password confirms it\'s you.'),
          const SizedBox(height: 18),
          TextField(
            key: const Key('pin-password'),
            controller: _password,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Login password'),
          ),
          const SizedBox(height: 14),
          PinField(key: const Key('pin-new'), controller: _pin, label: 'New 6-digit PIN'),
          const SizedBox(height: 14),
          PinField(key: const Key('pin-again'), controller: _pin2, label: 'New PIN again'),
          const SizedBox(height: 20),
          FilledButton(onPressed: _busy ? null : _save, child: const Text('Save PIN')),
        ],
      ),
    );
  }
}
