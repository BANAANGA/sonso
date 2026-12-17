import 'package:material_ui/material_ui.dart';

import '../sonos/models.dart';
import '../sonos/sonos_controller.dart';
import 'music_widgets.dart';

/// The room an interface is controlling. Holds a speaker uuid;
/// [resolve] finds its current group, even after regrouping.
class ActiveRoom extends ValueNotifier<String?> {
  ActiveRoom() : super(null);

  SonosGroup? resolve(SonosController c) {
    final found = _find(c);
    c.focusUuid = found?.coordinatorUuid;
    return found;
  }

  SonosGroup? _find(SonosController c) {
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

/// Whether shuffle and repeat can be changed now: not for radio, TV or
/// line-in, and not on speakers that don't support it.
bool canChangePlayMode(SonosController c, SonosGroup g) =>
    c.canShuffle(g) && c.stateOf(g).track?.canSkip != false;

/// Turns shuffle on or off. Lit in the accent colour while on.
class ShuffleButton extends StatelessWidget {
  const ShuffleButton({
    super.key,
    required this.controller,
    required this.group,
    this.iconSize,
    this.compact = false,
    this.rounded = false,
  });
  final SonosController controller;
  final SonosGroup group;
  final double? iconSize;
  final bool compact;
  final bool rounded;

  @override
  Widget build(BuildContext context) {
    final on = controller.stateOf(group).shuffle;
    return _PlayModeButton(
      on: on,
      tooltip: on ? 'Shuffle is on' : 'Shuffle',
      icon: rounded ? Icons.shuffle_rounded : Icons.shuffle,
      iconSize: iconSize,
      compact: compact,
      onPressed: canChangePlayMode(controller, group)
          ? () => controller.setPlayMode(group, shuffle: !on)
          : null,
    );
  }
}

/// Repeats the queue or not. Lit in the accent colour while on.
class RepeatButton extends StatelessWidget {
  const RepeatButton({
    super.key,
    required this.controller,
    required this.group,
    this.iconSize,
    this.compact = false,
    this.rounded = false,
  });
  final SonosController controller;
  final SonosGroup group;
  final double? iconSize;
  final bool compact;
  final bool rounded;

  @override
  Widget build(BuildContext context) {
    final on = controller.stateOf(group).repeat;
    return _PlayModeButton(
      on: on,
      tooltip: on ? 'Repeat is on' : 'Repeat',
      icon: rounded ? Icons.repeat_rounded : Icons.repeat,
      iconSize: iconSize,
      compact: compact,
      onPressed: canChangePlayMode(controller, group)
          ? () => controller.setPlayMode(group, repeat: !on)
          : null,
    );
  }
}

class _PlayModeButton extends StatelessWidget {
  const _PlayModeButton({
    required this.on,
    required this.tooltip,
    required this.icon,
    required this.iconSize,
    required this.compact,
    required this.onPressed,
  });
  final bool on;
  final String tooltip;
  final IconData icon;
  final double? iconSize;
  final bool compact;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      isSelected: on,
      iconSize: iconSize,
      visualDensity: compact ? VisualDensity.compact : null,
      // Dimmed while off, so "on" stands out even where the accent colour
      // is plain white.
      color: on
          ? scheme.primary
          : scheme.onSurfaceVariant.withValues(alpha: 0.7),
      icon: Stack(
        alignment: Alignment.bottomCenter,
        clipBehavior: Clip.none,
        children: [
          Icon(icon),
          // A dot under the icon, so "on" doesn't rely on colour alone.
          if (on)
            Positioned(
              bottom: -5,
              child: Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
      onPressed: onPressed,
    );
  }
}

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
    final muted = controller.groupMuted(group);
    return Row(
      children: [
        IconButton(
          tooltip: muted ? 'Unmute' : 'Mute',
          visualDensity: VisualDensity.compact,
          icon: Icon(muted ? Icons.volume_off : Icons.volume_down, size: 22),
          onPressed: () => controller.toggleMuteGroup(group),
        ),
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
        if (!single)
          IconButton(
            tooltip: 'Same volume for all speakers',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.equalizer, size: 22),
            onPressed: () => syncAndTell(context),
          )
        else
          const Icon(Icons.volume_up, size: 20),
      ],
    );
  }

  void syncAndTell(BuildContext context) {
    controller.syncVolumes(group);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text('All speakers in this group now have the same volume'),
        duration: Duration(seconds: 2),
      ),
    );
  }
}

/// One button that groups every room together, or splits them again when
/// they already are together.
class GroupAllButton extends StatelessWidget {
  const GroupAllButton({super.key, required this.controller, this.color});
  final SonosController controller;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final grouped = controller.allGrouped;
    return IconButton(
      tooltip: grouped ? 'Ungroup all' : 'Group all rooms',
      color: color,
      icon: Icon(grouped ? Icons.call_split : Icons.merge_type),
      onPressed: controller.busy || !controller.canGroupAll
          ? null
          : controller.toggleGroupAll,
    );
  }
}

/// The play queue of [group]; tap a track to jump to it. Reloads when the
/// room or the playing track changes.
class QueueList extends StatefulWidget {
  const QueueList({
    super.key,
    required this.controller,
    required this.group,
    this.shrinkWrap = false,
    this.padding,
  });
  final SonosController controller;
  final SonosGroup group;
  final bool shrinkWrap;
  final EdgeInsets? padding;

  @override
  State<QueueList> createState() => _QueueListState();
}

class _QueueListState extends State<QueueList> {
  List<TrackInfo>? _queue;
  String? _loadedFor;

  String _key() {
    final t = widget.controller.stateOf(widget.group).track;
    return '${widget.group.coordinatorUuid}|${t?.title}|${t?.queueNumber}';
  }

  Future<void> _load() async {
    final key = _key();
    _loadedFor = key;
    final q = await widget.controller.loadQueue(widget.group);
    if (mounted && _loadedFor == key) setState(() => _queue = q);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final key = _key();
        if (key != _loadedFor) {
          final sameRoom =
              _loadedFor?.startsWith(widget.group.coordinatorUuid) ?? false;
          final q = _queue;
          final t = widget.controller.stateOf(widget.group).track;
          // Only reload when the queue may have changed: other room, or a
          // track that isn't where the queue says it is.
          final n = t?.queueNumber;
          final consistent =
              sameRoom &&
              q != null &&
              n != null &&
              n <= q.length &&
              q[n - 1].title == t!.title;
          if (consistent) {
            _loadedFor = key;
          } else {
            WidgetsBinding.instance.addPostFrameCallback((_) => _load());
          }
        }
        final q = _queue;
        final theme = Theme.of(context);
        if (q == null) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (q.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('The queue is empty')),
          );
        }
        final current =
            (widget.controller.stateOf(widget.group).track?.queueNumber ?? 0) -
            1;
        return ListView.builder(
          shrinkWrap: widget.shrinkWrap,
          physics: widget.shrinkWrap
              ? const NeverScrollableScrollPhysics()
              : null,
          padding: widget.padding,
          itemCount: q.length,
          itemBuilder: (context, i) {
            final t = q[i];
            final now = i == current;
            final color = now ? theme.colorScheme.primary : null;
            return ListTile(
              dense: true,
              leading: CoverArt(
                url: t.artUrl,
                icon: Icons.music_note,
                size: 40,
              ),
              title: Text(
                t.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontWeight: now ? FontWeight.bold : null,
                ),
              ),
              subtitle: Text(
                t.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: now
                  ? Icon(Icons.graphic_eq, color: color)
                  : Text('${i + 1}', style: theme.textTheme.bodySmall),
              onTap: () => widget.controller.playQueueItem(widget.group, i),
            );
          },
        );
      },
    );
  }
}

/// The play queue of [group] in a bottom sheet; tap a track to jump to it.
void showQueueSheet(
  BuildContext context,
  SonosController controller,
  SonosGroup group,
) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => FractionallySizedBox(
      heightFactor: 0.8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              'Queue',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          Expanded(
            child: QueueList(controller: controller, group: group),
          ),
        ],
      ),
    ),
  );
}
