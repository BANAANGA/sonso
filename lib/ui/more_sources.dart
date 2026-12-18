import 'package:material_ui/material_ui.dart';

import '../sonos/library.dart';
import '../sonos/models.dart';
import '../sonos/radio.dart';
import '../sonos/sonos_controller.dart';
import 'music_widgets.dart';

/// Browses the speakers' own library: Sonos playlists, or the indexed music
/// library (Artists, Albums...). Folders open in place; playlists, albums and
/// songs play on [group].
class LibraryBrowser extends StatefulWidget {
  const LibraryBrowser({
    super.key,
    required this.controller,
    required this.group,
    required this.rootId,
    this.browse,
  });
  final SonosController controller;
  final SonosGroup Function() group;

  /// `SQ:` for Sonos playlists, `A:` for the music library.
  final String rootId;

  /// Replaces the speaker lookup (for tests and screenshots).
  final Future<List<LibraryItem>> Function(String objectId)? browse;

  @override
  State<LibraryBrowser> createState() => _LibraryBrowserState();
}

class _LibraryBrowserState extends State<LibraryBrowser> {
  final _trail = <({String id, String title})>[];
  List<LibraryItem>? _items;
  String? _error;

  String get _current => _trail.isEmpty ? widget.rootId : _trail.last.id;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _items = null;
      _error = null;
    });
    final id = _current;
    try {
      final items =
          await (widget.browse?.call(id) ??
              SonosLibrary.browse(widget.group().coordinator.ip, id));
      if (mounted && id == _current) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not read the library: $e');
    }
  }

  void _open(LibraryItem item) {
    _trail.add((id: item.id, title: item.title));
    _load();
  }

  bool _back() {
    if (_trail.isEmpty) return false;
    _trail.removeLast();
    _load();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return PopScope(
      canPop: _trail.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Column(
        children: [
          if (_trail.isNotEmpty)
            ListTile(
              dense: true,
              leading: const Icon(Icons.arrow_back),
              title: Text(_trail.last.title),
              onTap: _back,
            ),
          Expanded(
            child: _error != null
                ? Center(child: Text(_error!))
                : items == null
                ? const Center(child: CircularProgressIndicator())
                : items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        widget.rootId == 'SQ:' && _trail.isEmpty
                            ? 'No Sonos playlists yet.'
                            : 'Nothing here. Add a music folder in the Sonos '
                                  'app to see your own music.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView(
                    children: [
                      for (final i in items)
                        ListTile(
                          leading: CoverArt(
                            url: i.artUrl,
                            icon: i.isContainer
                                ? Icons.folder_outlined
                                : Icons.music_note,
                          ),
                          title: Text(
                            i.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: i.subtitle.isEmpty
                              ? null
                              : Text(
                                  i.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                          trailing: i.playable
                              ? IconButton(
                                  tooltip: 'Play',
                                  icon: const Icon(Icons.play_arrow),
                                  onPressed: () => _play(i),
                                )
                              : const Icon(Icons.chevron_right),
                          onTap: i.isContainer && !i.playable
                              ? () => _open(i)
                              : i.isContainer
                              ? () => _open(i)
                              : () => _play(i),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  void _play(LibraryItem i) => playAndReport(
    context,
    widget.controller,
    i.title,
    () => widget.controller.playLibraryItem(widget.group(), i),
  );
}

/// Search TuneIn's directory and play a station on [group].
class RadioSearchView extends StatefulWidget {
  const RadioSearchView({
    super.key,
    required this.controller,
    required this.group,
    this.api = const TuneInApi(),
  });
  final SonosController controller;
  final SonosGroup Function() group;
  final TuneInApi api;

  @override
  State<RadioSearchView> createState() => _RadioSearchViewState();
}

class _RadioSearchViewState extends State<RadioSearchView> {
  final _text = TextEditingController();
  List<RadioStation>? _results;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _text.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.api.search(q);
      if (mounted) setState(() => _results = r);
    } catch (e) {
      if (mounted) setState(() => _error = 'Search failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            controller: _text,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search radio stations',
              isDense: true,
              prefixIcon: const Icon(Icons.radio),
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: 'Search',
                icon: const Icon(Icons.search),
                onPressed: _search,
              ),
            ),
            onSubmitted: (_) => _search(),
          ),
        ),
        if (_busy) const LinearProgressIndicator(),
        Expanded(
          child: _error != null
              ? Center(child: Text(_error!))
              : results == null
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Search radio stations from all over the world.\n'
                      'Your search words go to TuneIn.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : results.isEmpty
              ? const Center(child: Text('No stations found'))
              : ListView(
                  children: [
                    for (final s in results)
                      ListTile(
                        leading: CoverArt(url: s.imageUrl, icon: Icons.radio),
                        title: Text(
                          s.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          s.details,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => playAndReport(
                          context,
                          widget.controller,
                          s.name,
                          () => widget.controller.playRadio(widget.group(), s),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Type a message and have the speakers read it out loud on [group].
class SpeakView extends StatefulWidget {
  const SpeakView({super.key, required this.controller, required this.group});
  final SonosController controller;
  final SonosGroup Function() group;

  @override
  State<SpeakView> createState() => _SpeakViewState();
}

class _SpeakViewState extends State<SpeakView> {
  final _text = TextEditingController();
  String _lang = 'en';
  bool _busy = false;
  String? _message;

  static const _languages = {
    'en': 'English',
    'nl': 'Nederlands',
    'de': 'Deutsch',
    'fr': 'Français',
    'es': 'Español',
    'it': 'Italiano',
  };

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _say() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final err = await widget.controller.say(widget.group(), t, lang: _lang);
    if (mounted) {
      setState(() {
        _busy = false;
        _message = err ?? 'Done. What was playing resumes.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _text,
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText: 'Dinner is ready!',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            DropdownButton<String>(
              value: _lang,
              items: [
                for (final e in _languages.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _lang = v ?? 'en'),
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed: _busy ? null : _say,
              icon: const Icon(Icons.record_voice_over),
              label: const Text('Say it'),
            ),
          ],
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_message!),
          ),
        const Padding(
          padding: EdgeInsets.only(top: 16),
          child: Text(
            'The words you type are sent to Google Translate to be turned into '
            'speech. Your speakers then play it, and go back to what they were '
            'doing.',
            style: TextStyle(fontSize: 12),
          ),
        ),
      ],
    );
  }
}

/// Android: plays this phone's own sound (YouTube, podcasts, any app) on
/// [group].
class PhoneAudioView extends StatefulWidget {
  const PhoneAudioView({
    super.key,
    required this.controller,
    required this.group,
  });
  final SonosController controller;
  final SonosGroup Function() group;

  @override
  State<PhoneAudioView> createState() => _PhoneAudioViewState();
}

class _PhoneAudioViewState extends State<PhoneAudioView> {
  String? _message;

  Future<void> _start() async {
    setState(() => _message = null);
    final err = await widget.controller.playPhone(widget.group());
    if (mounted) setState(() => _message = err);
  }

  Future<void> _stop() async {
    setState(() => _message = null);
    await widget.controller.stopPhone();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final phone = widget.controller.phoneAudio;
    return ListenableBuilder(
      listenable: phone,
      builder: (context, _) {
        final g = widget.group();
        final here = phone.on && phone.coordinatorUuid == g.coordinatorUuid;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Icon(
              Icons.phone_android,
              size: 48,
              color: here ? theme.colorScheme.primary : theme.hintColor,
            ),
            const SizedBox(height: 12),
            Text(
              here
                  ? 'This phone plays on ${phone.room}'
                  : 'Play this phone on ${g.label}',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'The sound of apps on this phone, such as YouTube or a podcast '
              'app, plays on the speaker. It runs a few seconds behind, so '
              'it suits music better than video. Some apps, such as Netflix, '
              "don't allow it. Turn the phone's own volume down: the speaker "
              'still gets the full sound.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            if (!phone.supported)
              const Text(
                'This needs Android 10 or newer.',
                textAlign: TextAlign.center,
              )
            else if (here)
              FilledButton.tonalIcon(
                onPressed: _stop,
                icon: const Icon(Icons.stop),
                label: const Text('Stop'),
              )
            else
              FilledButton.icon(
                onPressed: phone.starting ? null : _start,
                icon: const Icon(Icons.play_arrow),
                label: Text(
                  phone.on ? 'Play here instead of ${phone.room}' : 'Start',
                ),
              ),
            if (phone.supported && !phone.on) ...[
              const SizedBox(height: 12),
              Text(
                'Android asks to allow recording: Sonso takes the sound '
                'apps play and sends it to the speaker over Wi-Fi. It never '
                'uses the microphone and nothing leaves your network.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (_message != null) ...[
              const SizedBox(height: 12),
              Text(
                _message!,
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
          ],
        );
      },
    );
  }
}
