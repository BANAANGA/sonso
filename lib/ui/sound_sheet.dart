import 'package:material_ui/material_ui.dart';

import '../sonos/models.dart';
import '../sonos/other_players.dart';
import '../sonos/sonos_controller.dart';

/// Bass, treble and loudness for a group (one set of controls for the whole
/// group, plus a set per speaker), and per room: TV settings for soundbars,
/// sub settings, and hardware switches (status light, button lock).
Future<void> showSoundSheet(
  BuildContext context,
  SonosController controller,
  SonosGroup group,
) {
  if (!controller.isSonos(group)) {
    return showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _OtherSoundSheet(controller: controller, group: group),
    );
  }
  controller.loadEq(group.members);
  controller.loadExtras(group.members);
  controller.loadPlayback(group);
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

/// Sound settings of other brands: the bass, on speakers that have it.
class _OtherSoundSheet extends StatefulWidget {
  const _OtherSoundSheet({required this.controller, required this.group});
  final SonosController controller;
  final SonosGroup group;

  @override
  State<_OtherSoundSheet> createState() => _OtherSoundSheetState();
}

class _OtherSoundSheetState extends State<_OtherSoundSheet> {
  Map<SonosSpeaker, BassRange?>? _bass;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final members = widget.group.members;
    final found = await Future.wait(members.map(widget.controller.otherBass));
    if (mounted) setState(() => _bass = Map.fromIterables(members, found));
  }

  @override
  Widget build(BuildContext context) {
    final bass = _bass;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Sound · ${widget.group.label}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            if (bass == null)
              const Center(child: CircularProgressIndicator())
            else if (bass.values.nonNulls.isEmpty)
              Text(
                'Sonso cannot change the sound of this speaker. Use the '
                '${widget.group.coordinator.brand.label} app.',
              )
            else
              for (final MapEntry(key: sp, value: b) in bass.entries)
                if (b != null) ...[
                  Text('${sp.name}: bass ${b.value}'),
                  Slider(
                    value: b.value.toDouble(),
                    min: b.min.toDouble(),
                    max: b.max.toDouble(),
                    divisions: b.max - b.min,
                    label: '${b.value}',
                    onChanged: (v) {
                      setState(
                        () => bass[sp] = (
                          value: v.round(),
                          min: b.min,
                          max: b.max,
                        ),
                      );
                      widget.controller.setOtherBass(sp, v.round());
                    },
                  ),
                ],
          ],
        ),
      ),
    );
  }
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
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _EqControls(
            eq: controller.eq[sp.uuid]!,
            onBass: (v) => controller.setBass(sp, v),
            onTreble: (v) => controller.setTreble(sp, v),
            onLoudness: (v) => controller.setLoudness(sp, v),
          ),
          _RoomExtras(controller: controller, speaker: sp),
        ],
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
                _RoomExtras(controller: controller, speaker: sp),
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
              'Sound & settings · ${group.label}',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _PlaybackControls(controller: controller, group: group),
                    const Divider(height: 24),
                    body,
                  ],
                ),
              ),
            ),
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

/// Sleep timer and crossfade: they belong to the group, not to a speaker.
class _PlaybackControls extends StatelessWidget {
  const _PlaybackControls({required this.controller, required this.group});
  final SonosController controller;
  final SonosGroup group;

  static const _choices = [
    Duration(minutes: 15),
    Duration(minutes: 30),
    Duration(minutes: 45),
    Duration(hours: 1),
    Duration(hours: 2),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final left = controller.sleepLeft(group);
    final fade = controller.crossfade[group.coordinatorUuid];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.bedtime_outlined, size: 20, color: theme.hintColor),
            const SizedBox(width: 8),
            Text('Sleep timer', style: theme.textTheme.titleSmall),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                left == null ? 'Off' : sleepStatus(left, DateTime.now()),
                key: const Key('sleep-status'),
                textAlign: TextAlign.end,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: left == null
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: const Text('Off'),
              selected: left == null,
              onSelected: (_) => controller.setSleepTimer(group, null),
            ),
            for (final d in _choices)
              ActionChip(
                label: Text(sleepChoice(d)),
                onPressed: () => controller.setSleepTimer(group, d),
              ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.compare_arrows),
          title: const Text('Crossfade'),
          subtitle: const Text('Blend the end of a song into the next'),
          value: fade ?? false,
          onChanged: fade == null
              ? null
              : (v) => controller.setCrossfade(group, v),
        ),
      ],
    );
  }
}

/// "15 min", "1 hour", "2 hours".
String sleepChoice(Duration d) => d.inMinutes < 60
    ? '${d.inMinutes} min'
    : '${d.inHours} hour${d.inHours == 1 ? '' : 's'}';

/// "Stops at 23:45 · 23 min left".
String sleepStatus(Duration left, DateTime now) {
  final end = now.add(left);
  final hh = end.hour.toString().padLeft(2, '0');
  final mm = end.minute.toString().padLeft(2, '0');
  final mins = (left.inSeconds / 60).ceil();
  final rest = mins < 60
      ? '$mins min left'
      : '${mins ~/ 60} h ${(mins % 60).toString().padLeft(2, '0')} min left';
  return 'Stops at $hh:$mm · $rest';
}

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

/// TV, sub and hardware settings for one room. Sections only appear when the
/// room's speakers support them.
class _RoomExtras extends StatelessWidget {
  const _RoomExtras({required this.controller, required this.speaker});
  final SonosController controller;
  final SonosSpeaker speaker;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final x = controller.extras[speaker.uuid];
    if (x == null) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: Center(child: LinearProgressIndicator()),
      );
    }
    final ht = x.homeTheater;
    final sub = x.sub;
    final sp = speaker;

    Widget header(String text) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );

    String deviceName(SonosDevice d) => switch (d.role) {
      'Room' => x.devices.length > 1 ? 'Main speaker' : sp.name,
      'Stereo pair' => 'Second speaker',
      _ => d.role,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ht != null) ...[
          header('TV'),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => controller.switchToTv(sp),
              icon: const Icon(Icons.tv),
              label: const Text('Switch to TV audio'),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Night mode'),
            subtitle: const Text('Quieter loud sounds, clearer quiet ones'),
            value: ht.nightMode,
            onChanged: (v) => controller.setNightMode(sp, v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Speech enhancement'),
            subtitle: const Text('Makes voices easier to hear'),
            value: ht.speechEnhance,
            onChanged: (v) => controller.setSpeechEnhance(sp, v),
          ),
          _IntSlider(
            label: 'Lip sync',
            value: ht.audioDelay,
            min: 0,
            max: 5,
            signed: false,
            onChanged: (v) => controller.setAudioDelay(sp, v),
          ),
          Text(
            'Delays the sound when it runs ahead of the picture.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (sub != null) ...[
          header('Sub'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Sub'),
            value: sub.enabled,
            onChanged: (v) => controller.setSubEnabled(sp, v),
          ),
          _IntSlider(
            label: 'Level',
            value: sub.level,
            min: -15,
            max: 15,
            onChanged: sub.enabled
                ? (v) => controller.setSubLevel(sp, v)
                : null,
          ),
        ],
        if (x.devices.isNotEmpty) header('Hardware'),
        for (final d in x.devices) ...[
          if (x.devices.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                deviceName(d.device),
                style: theme.textTheme.titleSmall,
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Status light'),
            value: d.statusLight,
            onChanged: (v) => controller.setStatusLight(d, v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Lock touch controls'),
            subtitle: const Text('Ignore the buttons on the speaker'),
            value: d.buttonsLocked,
            onChanged: (v) => controller.setButtonsLocked(d, v),
          ),
        ],
      ],
    );
  }
}

class _IntSlider extends StatelessWidget {
  const _IntSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.signed = true,
  });
  final String label;
  final int value;
  final int min;
  final int max;
  final bool signed;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final text = signed ? _signed(value) : '$value';
    return Row(
      children: [
        SizedBox(width: 72, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.clamp(min, max).toDouble(),
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: max - min,
            label: text,
            onChanged: onChanged == null ? null : (v) => onChanged!(v.round()),
          ),
        ),
        SizedBox(width: 28, child: Text(text, textAlign: TextAlign.end)),
      ],
    );
  }
}
