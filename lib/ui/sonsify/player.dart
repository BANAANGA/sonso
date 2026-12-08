import 'package:material_ui/material_ui.dart';

import '../../sonos/models.dart';
import '../../sonos/sonos_controller.dart';
import '../group_sheet.dart';
import '../music_widgets.dart';
import '../sound_sheet.dart';
import '../speakers_info_page.dart';

/// The room the music-first interface is controlling. Holds a speaker uuid;
/// [resolve] finds its current group, even after regrouping.
class ActiveRoom extends ValueNotifier<String?> {
  ActiveRoom() : super(null);

  SonosGroup? resolve(SonosController c) {
    final groups = c.groups;
    if (groups.isEmpty) return null;
    final id = value;
    if (id != null) {
      for (final g in groups) {
        if (g.coordinatorUuid == id) return g;
      }
      for (final g in groups) {
        if (g.members.any((m) => m.uuid == id)) return g;
      }
    }
    // Prefer a room playing music, then any playing room (TV), then the first.
    bool music(SonosGroup g) =>
        isPlaying(c.stateOf(g)) &&
        (c.stateOf(g).track?.kind ?? TrackKind.music) == TrackKind.music;
    return groups.firstWhere(
      music,
      orElse: () => groups.firstWhere(
        (g) => isPlaying(c.stateOf(g)),
        orElse: () => groups.first,
      ),
    );
  }
}

bool isPlaying(GroupState s) =>
    s.playState == PlayState.playing || s.playState == PlayState.transitioning;

IconData trackIcon(TrackInfo? t, {bool playing = false}) => switch (t?.kind) {
  TrackKind.tv => Icons.tv,
  TrackKind.lineIn => Icons.input,
  _ => playing ? Icons.graphic_eq : Icons.music_note,
};

String trackTitle(TrackInfo? t) =>
    t?.title.isNotEmpty == true ? t!.title : 'Nothing playing';

/// Volume of a group: the speaker's own volume for a single room, otherwise
/// the group volume (which keeps the balance between speakers).
class GroupVolumeSlider extends StatelessWidget {
  const GroupVolumeSlider({
    super.key,
    required this.controller,
    required this.group,
  });
  final SonosController controller;
  final SonosGroup group;

  @override
  Widget build(BuildContext context) {
    final s = controller.stateOf(group);
    final single = group.members.length == 1;
    final solo = group.coordinator;
    final value = single
        ? (s.volumes[solo.uuid] ?? s.groupVolume)
        : s.groupVolume;
    return Row(
      children: [
        const Icon(Icons.volume_down, size: 20),
        Expanded(
          child: Slider(
            value: value.clamp(0, 100).toDouble(),
            max: 100,
            label: '$value',
            onChangeStart: single
                ? null
                : (_) => controller.beginGroupVolumeChange(group),
            onChanged: (v) => single
                ? controller.setSpeakerVolume(group, solo, v.round())
                : controller.setGroupVolume(group, v.round()),
          ),
        ),
        const Icon(Icons.volume_up, size: 20),
      ],
    );
  }
}

/// Compact player above the navigation bar: what plays, where, play/pause.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({
    super.key,
    required this.controller,
    required this.group,
    required this.onOpen,
    required this.onPickRoom,
  });
  final SonosController controller;
  final SonosGroup group;
  final VoidCallback onOpen;
  final VoidCallback onPickRoom;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = controller.stateOf(group);
    final playing = isPlaying(s);
    final t = s.track;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                CoverArt(
                  url: t?.artUrl,
                  icon: trackIcon(t, playing: playing),
                  size: 44,
                  radius: 4,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        [
                          trackTitle(t),
                          if (t?.artist.isNotEmpty == true) t!.artist,
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(
                            group.members.length > 1
                                ? Icons.speaker_group
                                : Icons.speaker,
                            size: 14,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              group.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Choose a room',
                  icon: const Icon(Icons.speaker_group_outlined),
                  onPressed: onPickRoom,
                ),
                IconButton(
                  tooltip: playing ? 'Pause' : 'Play',
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                  iconSize: 30,
                  onPressed: () => controller.togglePlay(group),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lets the user pick which room to control, set its volume, and group rooms.
Future<void> showRoomPicker(
  BuildContext context,
  SonosController controller,
  ActiveRoom active,
) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => ListenableBuilder(
      listenable: Listenable.merge([controller, active]),
      builder: (sheet, _) {
        final theme = Theme.of(sheet);
        final current = active.resolve(controller);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    'Play on',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                for (final g in controller.groups) ...[
                  _RoomTile(
                    controller: controller,
                    group: g,
                    selected: g.coordinatorUuid == current?.coordinatorUuid,
                    onTap: () => active.value = g.coordinatorUuid,
                  ),
                  if (g.coordinatorUuid == current?.coordinatorUuid)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: GroupVolumeSlider(
                        controller: controller,
                        group: g,
                      ),
                    ),
                ],
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (current != null)
                        OutlinedButton.icon(
                          onPressed: controller.busy
                              ? null
                              : () =>
                                    showGroupSheet(sheet, controller, current),
                          icon: const Icon(Icons.speaker_group_outlined),
                          label: const Text('Group rooms'),
                        ),
                      if (current != null)
                        OutlinedButton.icon(
                          onPressed: () =>
                              showSoundSheet(sheet, controller, current),
                          icon: const Icon(Icons.tune),
                          label: const Text('Sound'),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(sheet).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                SpeakersInfoPage(controller: controller),
                          ),
                        ),
                        icon: const Icon(Icons.info_outline),
                        label: const Text('Speaker info'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _RoomTile extends StatelessWidget {
  const _RoomTile({
    required this.controller,
    required this.group,
    required this.selected,
    required this.onTap,
  });
  final SonosController controller;
  final SonosGroup group;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = controller.stateOf(group);
    final playing = isPlaying(s);
    final color = selected ? theme.colorScheme.primary : null;
    return ListTile(
      selected: selected,
      leading: Icon(
        group.members.length > 1 ? Icons.speaker_group : Icons.speaker,
        color: color,
      ),
      title: Text(
        group.label,
        style: TextStyle(color: color, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        playing
            ? trackTitle(s.track)
            : s.playState == PlayState.paused && s.track != null
            ? 'Paused · ${trackTitle(s.track)}'
            : 'Not playing',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: playing
          ? Icon(Icons.graphic_eq, color: theme.colorScheme.primary)
          : null,
      onTap: onTap,
    );
  }
}

/// Full-screen player: big artwork, controls, volume and the room.
class NowPlayingPage extends StatelessWidget {
  const NowPlayingPage({
    super.key,
    required this.controller,
    required this.active,
  });
  final SonosController controller;
  final ActiveRoom active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([controller, active]),
      builder: (context, _) {
        final g = active.resolve(controller);
        if (g == null) {
          return const Scaffold(body: Center(child: Text('No speakers')));
        }
        final s = controller.stateOf(g);
        final t = s.track;
        final playing = isPlaying(s);
        final canSkip = t?.canSkip != false;
        return Scaffold(
          body: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.alphaBlend(
                    theme.colorScheme.primary.withAlpha(70),
                    theme.colorScheme.surface,
                  ),
                  theme.colorScheme.surface,
                ],
                stops: const [0, 0.7],
              ),
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Close',
                          icon: const Icon(Icons.keyboard_arrow_down),
                          iconSize: 32,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                'PLAYING ON',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  letterSpacing: 1.5,
                                ),
                              ),
                              Text(
                                g.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Sound & settings',
                          icon: const Icon(Icons.tune),
                          onPressed: () =>
                              showSoundSheet(context, controller, g),
                        ),
                      ],
                    ),
                    Expanded(
                      child: Center(
                        child: LayoutBuilder(
                          builder: (context, box) {
                            final size = [
                              box.maxWidth,
                              box.maxHeight - 16,
                              420.0,
                            ].reduce((a, b) => a < b ? a : b);
                            return CoverArt(
                              url: t?.artUrl,
                              icon: trackIcon(t, playing: playing),
                              size: size,
                              radius: 8,
                            );
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        trackTitle(t),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        [
                          if (t?.artist.isNotEmpty == true) t!.artist,
                          if (t?.album.isNotEmpty == true) t!.album,
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          tooltip: 'Previous',
                          iconSize: 40,
                          icon: const Icon(Icons.skip_previous),
                          onPressed: canSkip
                              ? () => controller.previous(g)
                              : null,
                        ),
                        IconButton.filled(
                          tooltip: playing ? 'Pause' : 'Play',
                          iconSize: 44,
                          style: IconButton.styleFrom(
                            backgroundColor: theme.colorScheme.onSurface,
                            foregroundColor: theme.colorScheme.surface,
                            minimumSize: const Size.square(72),
                          ),
                          icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                          onPressed: () => controller.togglePlay(g),
                        ),
                        IconButton(
                          tooltip: 'Next',
                          iconSize: 40,
                          icon: const Icon(Icons.skip_next),
                          onPressed: canSkip ? () => controller.next(g) : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    GroupVolumeSlider(controller: controller, group: g),
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: () =>
                              showRoomPicker(context, controller, active),
                          icon: Icon(
                            g.members.length > 1
                                ? Icons.speaker_group
                                : Icons.speaker,
                          ),
                          label: Text(g.label),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Group rooms',
                          icon: const Icon(Icons.speaker_group_outlined),
                          onPressed: controller.busy
                              ? null
                              : () => showGroupSheet(context, controller, g),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
