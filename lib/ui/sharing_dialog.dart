import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../live/live.dart';
import '../tracking/location.dart';
import '../tracking/tracker.dart';

class SharingDialog extends StatefulWidget {
  const SharingDialog(this.tracker, {super.key});

  final Tracker tracker;

  @override
  State<SharingDialog> createState() => _SharingDialogState();
}

class _SharingDialogState extends State<SharingDialog> {
  final _code = TextEditingController();
  bool _wrong = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _follow() {
    final code = parseCode(_code.text);
    if (code == null) return setState(() => _wrong = true);
    widget.tracker.follow(code);
    Navigator.pop(context);
  }

  Future<void> _copy(String text) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(const SnackBar(content: Text('Copied')));
  }

  @override
  Widget build(BuildContext context) {
    final tracker = widget.tracker;
    return ListenableBuilder(
      listenable: tracker,
      builder: (context, _) {
        final code = tracker.sender?.share.code;
        final invitation = code == null
            ? null
            : kIsWeb
            ? '${Uri.base.removeFragment().replace(queryParameters: {'follow': code})}'
            : code;
        return AlertDialog(
          title: const Text('Live position'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (invitation == null)
                    FilledButton(
                      onPressed: () {
                        if (!tracker.locating) tracker.locate(deviceLocation);
                        tracker.share();
                      },
                      child: const Text('Share my position'),
                    )
                  else ...[
                    const Text(
                      'Everybody who has this can see where you are, until you stop:',
                    ),
                    const SizedBox(height: 8),
                    SelectableText(invitation),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton(
                          onPressed: () => _copy(invitation),
                          child: const Text('Copy'),
                        ),
                        OutlinedButton(
                          onPressed: tracker.stopSharing,
                          child: const Text('Stop sharing'),
                        ),
                      ],
                    ),
                  ],
                  const Divider(height: 32),
                  TextField(
                    controller: _code,
                    onChanged: (_) => setState(() => _wrong = false),
                    onSubmitted: (_) => _follow(),
                    decoration: InputDecoration(
                      labelText: 'Link or code to follow',
                      border: const OutlineInputBorder(),
                      errorText: _wrong ? 'There is no code in this' : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            FilledButton(onPressed: _follow, child: const Text('Follow')),
          ],
        );
      },
    );
  }
}
