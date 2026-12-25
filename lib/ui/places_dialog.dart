import 'package:flutter/material.dart';

import '../tracking/tracker.dart';

typedef NewPlace = ({String name, double radius});

/// The places that give a message on arrival and on leaving.
class PlacesDialog extends StatelessWidget {
  const PlacesDialog(this.tracker, {super.key, required this.onAdd});

  final Tracker tracker;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: tracker,
    builder: (context, _) => AlertDialog(
      title: const Text('Places'),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'You get a message when you arrive or leave, while the app is open.',
              ),
              const SizedBox(height: 8),
              for (final fence in tracker.fences)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(fence.name),
                  subtitle: Text('${fence.radius.round()} m around'),
                  trailing: IconButton(
                    tooltip: 'Remove ${fence.name}',
                    onPressed: () => tracker.removeFence(fence.id),
                    icon: const Icon(Icons.delete_outline),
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
        FilledButton(
          onPressed: () {
            Navigator.pop(context);
            onAdd();
          },
          child: const Text('Add the middle of the map'),
        ),
      ],
    ),
  );
}

class PlaceDialog extends StatefulWidget {
  const PlaceDialog({super.key});

  @override
  State<PlaceDialog> createState() => _PlaceDialogState();
}

class _PlaceDialogState extends State<PlaceDialog> {
  final _name = TextEditingController();
  double _radius = 100;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isNotEmpty) {
      Navigator.pop(context, (name: name, radius: _radius));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New place'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _name,
          autofocus: true,
          maxLength: 40,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _save(),
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        Text('${_radius.round()} m around'),
        Slider(
          value: _radius,
          min: 50,
          max: 1000,
          divisions: 19,
          onChanged: (value) => setState(() => _radius = value),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _name.text.trim().isEmpty ? null : _save,
        child: const Text('Save'),
      ),
    ],
  );
}
