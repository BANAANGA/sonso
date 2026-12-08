import 'package:material_ui/material_ui.dart';

import '../sonos/models.dart';
import '../sonos/sonos_controller.dart';

/// Bass, treble and loudness for a group: one set of controls for the whole
/// group, plus a set per speaker.
Future<void> showSoundSheet(
  BuildContext context,
  SonosController controller,
  SonosGroup group,
) {
  controller.loadEq(group.members);
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) =>
          _SoundSheet(controller: controller, group: group),
    ),
  );
}

class _SoundSheet extends StatelessWidget {
  const _SoundSheet({required this.controller, required this.group});
  final SonosController controller;
  final SonosGroup group;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final members = group.members;
    final loaded = members.where((m) => controller.eq[m.uuid] != null).toList();
    final single = members.length == 1;

    Widget body;
    if (loaded.isEmpty) {
      body = const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (single) {
      final sp = members.first;
      body = _EqControls(
        eq: controller.eq[sp.uuid]!,
        onBass: (v) => controller.setBass(sp, v),
        onTreble: (v) => controller.setTreble(sp, v),
        onLoudness: (v) => controller.setLoudness(sp, v),
      );
    } else {
      // Group controls show the leader's values (or what they all share) and
      // set every speaker in the group to the same value.
      final lead =
          controller.eq[group.coordinatorUuid] ??
          controller.eq[loaded.first.uuid]!;
      bool same(int Function(SpeakerEq) f) =>
          loaded.every((m) => f(controller.eq[m.uuid]!) == f(lead));
      final mixed =
          !same((e) => e.bass) ||
          !same((e) => e.treble) ||
          !same((e) => e.loudness ? 1 : 0);

      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Whole group', style: theme.textTheme.titleSmall),
          if (mixed)
            Text(
              'Speakers have different settings. Moving a group control sets '
              'all speakers to the same value.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          _EqControls(
            eq: lead,
            onBass: (v) => controller.setGroupBass(group, v),
            onTreble: (v) => controller.setGroupTreble(group, v),
            onLoudness: (v) => controller.setGroupLoudness(group, v),
          ),
          const Divider(height: 24),
          Text('Per speaker', style: theme.textTheme.titleSmall),
          for (final sp in members)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(sp.name),
              subtitle: controller.eq[sp.uuid] == null
                  ? const Text('Not available')
                  : Text(_summary(controller.eq[sp.uuid]!)),
              children: [
                if (controller.eq[sp.uuid] != null)
                  _EqControls(
                    eq: controller.eq[sp.uuid]!,
                    onBass: (v) => controller.setBass(sp, v),
                    onTreble: (v) => controller.setTreble(sp, v),
                    onLoudness: (v) => controller.setLoudness(sp, v),
                  ),
              ],
            ),
        ],
      );
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Sound · ${group.label}',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Flexible(child: SingleChildScrollView(child: body)),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: loaded.isEmpty
                      ? null
                      : () => controller.resetEq(loaded),
                  icon: const Icon(Icons.restart_alt),
                  label: Text(single ? 'Reset' : 'Reset all'),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _summary(SpeakerEq e) =>
      'Bass ${_signed(e.bass)} · Treble ${_signed(e.treble)} · '
      'Loudness ${e.loudness ? 'on' : 'off'}';
}

String _signed(int v) => v > 0 ? '+$v' : '$v';

class _EqControls extends StatelessWidget {
  const _EqControls({
    required this.eq,
    required this.onBass,
    required this.onTreble,
    required this.onLoudness,
  });
  final SpeakerEq eq;
  final ValueChanged<int> onBass;
  final ValueChanged<int> onTreble;
  final ValueChanged<bool> onLoudness;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _EqSlider(label: 'Bass', value: eq.bass, onChanged: onBass),
        _EqSlider(label: 'Treble', value: eq.treble, onChanged: onTreble),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Loudness'),
          subtitle: const Text('Boosts bass and treble at low volume'),
          value: eq.loudness,
          onChanged: onLoudness,
        ),
      ],
    );
  }
}

class _EqSlider extends StatelessWidget {
  const _EqSlider({
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 56, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.clamp(-10, 10).toDouble(),
            min: -10,
            max: 10,
            divisions: 20,
            label: _signed(value),
            onChanged: (v) => onChanged(v.round()),
          ),
        ),
        SizedBox(
          width: 28,
          child: Text(_signed(value), textAlign: TextAlign.end),
        ),
      ],
    );
  }
}
