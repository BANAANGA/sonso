import 'package:material_ui/material_ui.dart';

import '../sonos/models.dart';
import '../sonos/other_players.dart';
import '../sonos/sonos_controller.dart';
import 'music_widgets.dart';

/// The music menu a speaker of another brand offers by itself: presets,
/// inputs, and on BluOS the streaming services set up on the player.
/// Shows [otherwise] while a Sonos room is selected.
class SpeakerMusic extends StatelessWidget {
  const SpeakerMusic({
    super.key,
    required this.controller,
    required this.group,
    required this.otherwise,
  });
  final SonosController controller;
  final SonosGroup Function() group;
  final Widget otherwise;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.groups.isEmpty) return otherwise;
        final g = group();
        if (controller.isSonos(g)) return otherwise;
        if (!controller.canBrowse(g)) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Sonso can control ${g.coordinator.name}, but cannot start '
                'music on it. Start something in the '
                '${g.coordinator.brand.label} app.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        return PlayerMusicView(
          key: ValueKey('music:${g.coordinatorUuid}'),
          controller: controller,
          group: group,
        );
      },
    );
  }
}

class PlayerMusicView extends StatefulWidget {
  const PlayerMusicView({
    super.key,
    required this.controller,
    required this.group,
  });
  final SonosController controller;
  final SonosGroup Function() group;

  @override
  State<PlayerMusicView> createState() => _PlayerMusicViewState();
}

/// One level of the menu: a place to browse, or a search in it.
typedef _Level = ({String title, String? key, String? words});

class _PlayerMusicViewState extends State<PlayerMusicView> {
  final _trail = <_Level>[(title: '', key: null, words: null)];
  final _search = TextEditingController();
  List<PlayerMusicItem>? _items;
  String? _searchKey;
  String? _nextKey;
  String? _error;
  bool _more = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final at = _trail.last;
    setState(() {
      _items = null;
      _error = null;
      _searchKey = _nextKey = null;
    });
    try {
      final c = widget.controller;
      final page = at.words != null
          ? await c.searchMenu(widget.group(), at.key!, at.words!)
          : await c.browse(widget.group(), at.key);
      if (!mounted || at != _trail.last) return;
      setState(() {
        _items = page.items;
        _searchKey = page.searchKey;
        _nextKey = page.nextKey;
      });
    } catch (e) {
      if (mounted && at == _trail.last) {
        setState(() => _error = 'Could not open this: $e');
      }
    }
  }

  Future<void> _loadMore() async {
    final at = _trail.last;
    setState(() => _more = true);
    try {
      final page = await widget.controller.browse(widget.group(), _nextKey);
      if (!mounted || at != _trail.last) return;
      setState(() {
        _items = [...?_items, ...page.items];
        _nextKey = page.nextKey;
      });
    } catch (_) {
      // The button stays, to try again.
    } finally {
      if (mounted) setState(() => _more = false);
    }
  }

  void _go(_Level level) {
    _trail.add(level);
    _search.clear();
    _load();
  }

  void _back() {
    _trail.removeLast();
    _search.clear();
    _load();
  }

  void _start(String title, String action) => playAndReport(
    context,
    widget.controller,
    title,
    () => widget.controller.startMenuItem(widget.group(), action),
  );

  Future<void> _do(({String label, String action}) a) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await widget.controller.startMenuItem(widget.group(), a.action);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok ? '${a.label}: done' : widget.controller.error ?? 'Did not work',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final searchKey = _searchKey;
    return PopScope(
      canPop: _trail.length == 1,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            if (_trail.length > 1)
              ListTile(
                dense: true,
                leading: const Icon(Icons.arrow_back),
                title: Text(_trail.last.title),
                onTap: _back,
              ),
            if (searchKey != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    hintText: 'Search here',
                    isDense: true,
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (v) {
                    final words = v.trim();
                    if (words.isEmpty) return;
                    _go((title: '“$words”', key: searchKey, words: words));
                  },
                ),
              ),
            Expanded(
              child: _error != null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          TextButton(
                            onPressed: _load,
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    )
                  : items == null
                  ? const Center(child: CircularProgressIndicator())
                  : items.isEmpty
                  ? const Center(child: Text('Nothing here'))
                  : ListView.builder(
                      itemCount: items.length + (_nextKey == null ? 0 : 1),
                      itemBuilder: (context, i) => i == items.length
                          ? TextButton(
                              onPressed: _more ? null : _loadMore,
                              child: Text(_more ? 'Loading…' : 'Show more'),
                            )
                          : _tile(items[i]),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(PlayerMusicItem i) {
    if (i.isHeading) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(i.title, style: Theme.of(context).textTheme.titleSmall),
      );
    }
    final key = i.browseKey;
    final play = i.play;
    return ListTile(
      leading: CoverArt(
        url: i.artUrl,
        icon: key != null ? Icons.folder_outlined : Icons.music_note,
      ),
      title: Text(i.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: i.subtitle.isEmpty
          ? null
          : Text(i.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (play != null && key != null)
            IconButton(
              tooltip: 'Play',
              icon: const Icon(Icons.play_arrow),
              onPressed: () => _start(i.title, play),
            ),
          if (i.actions.isNotEmpty)
            PopupMenuButton<({String label, String action})>(
              tooltip: 'More',
              itemBuilder: (_) => [
                for (final a in i.actions)
                  PopupMenuItem(value: a, child: Text(a.label)),
              ],
              onSelected: _do,
            ),
          if (play == null) const Icon(Icons.chevron_right),
        ],
      ),
      onTap: key != null
          ? () => _go((title: i.title, key: key, words: null))
          : () => _start(i.title, play!),
    );
  }
}
