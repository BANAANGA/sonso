import 'package:material_ui/material_ui.dart';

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
            const SizedBox(height: 8),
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
