import 'package:material_ui/material_ui.dart';

import '../settings/room_presets.dart';
import '../sonos/models.dart';
import '../sonos/sonos_controller.dart';

/// Lets the user tick which rooms play together with [group].
Future<void> showGroupSheet(
  BuildContext context,
  SonosController controller,
  SonosGroup group,
) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _GroupSheet(controller: controller, group: group),
  );
}

class _GroupSheet extends StatefulWidget {
  const _GroupSheet({required this.controller, required this.group});
  final SonosController controller;
  final SonosGroup group;

  @override
  State<_GroupSheet> createState() => _GroupSheetState();
}

class _GroupSheetState extends State<_GroupSheet> {
  late final Set<String> _selected = widget.group.members
      .map((m) => m.uuid)
      .toSet();

  String _currentGroupOf(SonosSpeaker sp) {
    final g = widget.controller.groups.firstWhere(
      (g) => g.members.any((m) => m.uuid == sp.uuid),
    );
    return g.members.length == 1 ? 'Playing alone' : 'In ${g.label}';
  }

  Future<void> _save() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _NameDialog(),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final p = widget.controller.presetOf(name.trim(), widget.group, _selected);
    await widget.controller.presets.save(p);
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text('Saved ${p.name}: ${p.summary}')));
  }

  Future<void> _remove(RoomPreset p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${p.name}?'),
        content: Text(p.summary),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) await widget.controller.presets.remove(p);
  }

  @override
  Widget build(BuildContext context) {
    // Speakers of different brands can't play together.
    final speakers = [
      for (final s in widget.controller.allSpeakers)
        if (s.brand == widget.group.coordinator.brand) s,
    ];
    final leader = widget.group.coordinatorUuid;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Play with ${widget.group.coordinator.name}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            ListenableBuilder(
              listenable: widget.controller.presets,
              builder: (context, _) => _Presets(
                presets: [
                  for (final p in widget.controller.presets.list)
                    if (p.rooms.any(
                      (r) => speakers.any((s) => s.uuid == r.uuid),
                    ))
                      p,
                ],
                onApply: (p) {
                  Navigator.pop(context);
                  widget.controller.applyPreset(p);
                },
                onSave: _save,
                onRemove: _remove,
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final sp in speakers)
                    CheckboxListTile(
                      value: _selected.contains(sp.uuid),
                      title: Text(sp.name),
                      subtitle: Text(
                        sp.uuid == leader
                            ? 'Group leader'
                            : _currentGroupOf(sp),
                      ),
                      onChanged: sp.uuid == leader
                          ? null
                          : (v) => setState(
                              () => v!
                                  ? _selected.add(sp.uuid)
                                  : _selected.remove(sp.uuid),
                            ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton(
                  onPressed: () => setState(
                    () => _selected.addAll(speakers.map((s) => s.uuid)),
                  ),
                  child: const Text('All rooms'),
                ),
                TextButton(
                  onPressed: () => setState(
                    () => _selected
                      ..clear()
                      ..add(leader),
                  ),
                  child: const Text('None'),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.controller.setGroupMembers(widget.group, {
                      ..._selected,
                    });
                  },
                  child: const Text('Apply'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Saved presets: tap one to play those rooms together at their volumes.
class _Presets extends StatelessWidget {
  const _Presets({
    required this.presets,
    required this.onApply,
    required this.onSave,
    required this.onRemove,
  });
  final List<RoomPreset> presets;
  final ValueChanged<RoomPreset> onApply;
  final VoidCallback onSave;
  final ValueChanged<RoomPreset> onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Presets', style: theme.textTheme.titleSmall),
              const Spacer(),
              TextButton.icon(
                onPressed: onSave,
                icon: const Icon(Icons.bookmark_add_outlined),
                label: const Text('Save as preset'),
              ),
            ],
          ),
          if (presets.isEmpty)
            Text(
              'Tick rooms and save them, with their volumes, to group them '
              'again with one tap.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in presets)
                  Tooltip(
                    message: '${p.summary}. Long-press to delete.',
                    child: GestureDetector(
                      onLongPress: () => onRemove(p),
                      child: ActionChip(
                        avatar: const Icon(Icons.speaker_group_outlined),
                        label: Text(p.name),
                        onPressed: () => onApply(p),
                      ),
                    ),
                  ),
              ],
            ),
          const Divider(height: 20),
        ],
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Save as preset'),
    content: TextField(
      controller: _text,
      autofocus: true,
      maxLength: 30,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(
        labelText: 'Name',
        hintText: 'Dinner',
        helperText: 'Saves the ticked rooms and their volumes now',
      ),
      onSubmitted: (v) => Navigator.pop(context, v),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _text.text),
        child: const Text('Save'),
      ),
    ],
  );
}
