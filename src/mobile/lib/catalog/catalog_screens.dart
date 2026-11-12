import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../api/api_client.dart';
import '../library/library_api.dart';
import '../library/library_screens.dart';
import '../overrides/override_panel.dart';
import '../player/player_controller.dart';
import '../player/player_nav.dart';
import '../theme.dart';
import '../validation/catalog_rules.dart';
import '../widgets/breadcrumbs.dart';
import '../settings/profile_widgets.dart';
import '../widgets.dart';
import 'catalog_models.dart';
import 'discovery_api.dart';
import 'discovery_screens.dart';
import 'home_widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.api});
  final ApiClient api;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<ArtistListItem> _artists = const [];
  List<AlbumListItem> _albums = const [];
  List<PlayHistoryItem> _recent = const [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    PlayerScope.maybeOf(context)?.restoreIfNeeded();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final artists = await widget.api.listArtists(limit: 20);
      final albums = <AlbumListItem>[];
      for (final artist in artists.items.take(3)) {
        final page = await widget.api.listAlbums(artistId: artist.id, limit: 8);
        albums.addAll(page.items);
      }
      var recent = const <PlayHistoryItem>[];
      try {
        final seen = <String>{};
        recent = (await widget.api.playHistory(limit: 12)).items.where((e) => seen.add(e.trackId)).take(5).toList();
      } catch (_) {
        // Недавнее необязательно: главная работает и без него.
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _recent = recent;
        _artists = artists.items;
        _albums = albums;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = e is ApiException ? e.localizedMessage : e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return VizeScaffold(
      tabIndex: 0,
      header: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          children: [
            ProfileAvatarButton(api: widget.api),
            const SizedBox(width: 12),
            const VizeLogo(size: 24),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                      const SizedBox(height: 16),
                      VizePrimaryButton(label: 'Повторить', onPressed: _load),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    children: [
                      QuickGrid(
                        tiles: [
                          QuickTile(
                            icon: Icons.favorite,
                            title: 'Мне нравится',
                            onTap: () => context.push('/liked'),
                          ),
                          for (final item in _recent)
                            QuickTile(
                              title: item.title,
                              coverUrl: item.coverUrl,
                              onTap: () => context.push('/track/${item.trackId}'),
                            ),
                        ],
                      ),
                      if (_artists.isNotEmpty)
                        CarouselSection(
                          title: 'Исполнители',
                          children: [
                            for (final artist in _artists)
                              CarouselCard(
                                title: artist.name,
                                coverUrl: artist.coverUrl,
                                round: true,
                                icon: Icons.person_outline,
                                onTap: () => context.push('/artist/${artist.id}'),
                              ),
                          ],
                        ),
                      if (_albums.isNotEmpty)
                        CarouselSection(
                          title: 'Альбомы',
                          children: [
                            for (final album in _albums)
                              CarouselCard(
                                title: album.title,
                                subtitle: [album.artist.name, if (album.year != null) '${album.year}'].join(' · '),
                                coverUrl: album.coverUrl,
                                onTap: () => context.push('/album/${album.id}'),
                              ),
                          ],
                        ),
                      if (_artists.isEmpty && _albums.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 24),
                          child: Text('Пока пусто', style: TextStyle(color: context.vize.textSecondary)),
                        ),
                    ],
                  ),
                ),
    );
  }
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.api});
  final ApiClient api;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _query = TextEditingController();
  FormFeedback _feedback = FormFeedback.empty;
  List<SearchItem> _items = const [];
  List<SearchHistoryItem> _history = const [];
  List<GenreListItem> _genres = const [];
  bool _busy = false;
  bool _searched = false;

  @override
  void initState() {
    super.initState();
    _loadHistory();
    _loadGenres();
  }

  Future<void> _loadGenres() async {
    try {
      final genres = await widget.api.genres();
      if (mounted) {
        setState(() => _genres = genres);
      }
    } catch (_) {
      // Сетка жанров необязательна.
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    try {
      final items = await widget.api.searchHistory();
      if (mounted) {
        setState(() => _history = items);
      }
    } catch (_) {
      // История необязательна: поиск работает и без неё.
    }
  }

  /// Записывает запрос в историю на сервере; ошибки молча игнорируются.
  Future<void> _record(String query) async {
    try {
      final entry = await widget.api.addSearchHistory(query);
      if (mounted) {
        setState(() => _history = bumpHistory(_history, entry));
      }
    } catch (_) {}
  }

  Future<void> _removeHistory(SearchHistoryItem item) async {
    final before = _history;
    setState(() => _history = before.where((e) => e.id != item.id).toList());
    try {
      await widget.api.removeSearchHistory(item.id);
    } catch (e) {
      if (mounted) {
        setState(() => _history = before);
        showVizeError(context, e);
      }
    }
  }

  Future<void> _clearHistory() async {
    final before = _history;
    setState(() => _history = const []);
    try {
      await widget.api.clearSearchHistory();
    } catch (e) {
      if (mounted) {
        setState(() => _history = before);
        showVizeError(context, e);
      }
    }
  }

  void _searchFromHistory(SearchHistoryItem item) {
    _query.text = item.query;
    _search();
  }

  Future<void> _search() async {
    final codes = CatalogRules.search(_query.text);
    if (codes.isNotEmpty) {
      setState(() {
        _feedback = FormFeedback.client(codes);
        _items = const [];
        _searched = false;
      });
      return;
    }
    setState(() {
      _busy = true;
      _feedback = FormFeedback.empty;
    });
    try {
      final page = await widget.api.search(_query.text.trim());
      if (!mounted) {
        return;
      }
      setState(() {
        _items = page.items;
        _searched = true;
        _busy = false;
      });
      if (page.items.isNotEmpty) {
        _record(_query.text.trim());
      }
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _feedback = FormFeedback.fromError(e);
        _busy = false;
        _searched = true;
      });
    }
  }

  void _open(SearchItem item) {
    final path = switch (item.type) {
      'artist' => '/artist/${item.id}',
      'album' => '/album/${item.id}',
      'track' => '/track/${item.id}',
      'genre' => '/genre/${item.id}',
      _ => null,
    };
    if (path != null) {
      _record(_query.text.trim());
      context.push(path);
    }
  }

  IconData _icon(String type) => switch (type) {
        'artist' => Icons.person_outline,
        'album' => Icons.album_outlined,
        'genre' => Icons.category_outlined,
        _ => Icons.audiotrack_outlined,
      };

  @override
  Widget build(BuildContext context) {
    return VizeScaffold(
      tabIndex: 1,
      header: const VizeHeader(title: 'Поиск'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          if (_feedback.banner != null) VizeFormBanner(message: _feedback.banner!),
          TextField(
            controller: _query,
            maxLength: CatalogRules.queryMax,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() => _feedback = FormFeedback.empty),
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: 'Трек, альбом, исполнитель или жанр',
              counterText: '',
              errorText: _feedback['q'],
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: context.vize.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(VizeRadii.pill),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(VizeRadii.pill),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 16),
          VizePrimaryButton(label: 'Найти', busy: _busy, onPressed: _search),
          const SizedBox(height: 20),
          if (_query.text.trim().isEmpty && _history.isNotEmpty) ...[
            Row(
              children: [
                Expanded(child: Text('История', style: Theme.of(context).textTheme.titleMedium)),
                TextButton(onPressed: _clearHistory, child: const Text('Очистить')),
              ],
            ),
            const SizedBox(height: 8),
            for (final entry in _history)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: VizeCard(
                  onTap: () => _searchFromHistory(entry),
                  child: Row(
                    children: [
                      Icon(Icons.history, color: context.vize.accentMuted),
                      const SizedBox(width: 12),
                      Expanded(child: Text(entry.query, maxLines: 1, overflow: TextOverflow.ellipsis)),
                      IconButton(
                        tooltip: 'Убрать из истории',
                        onPressed: () => _removeHistory(entry),
                        icon: Icon(Icons.close, color: context.vize.accentMuted),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          if (_query.text.trim().isEmpty && !_searched && _genres.isNotEmpty) ...[
            Text('Жанры', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 12),
            GenreGrid(genres: _genres, onTap: (genre) => context.push('/genre/${genre.id}')),
          ],
          if (_searched && _items.isEmpty && _feedback.banner == null)
            Text('Ничего не найдено', style: TextStyle(color: context.vize.accentMuted)),
          ..._items.map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: CatalogTile(
                icon: _icon(item.type),
                title: item.title,
                subtitle: item.subtitle,
                onTap: () => _open(item),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AlbumScreen extends StatefulWidget {
  const AlbumScreen({super.key, required this.api, required this.id});
  final ApiClient api;
  final String id;

  @override
  State<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends State<AlbumScreen> {
  AlbumDetail? _album;
  String? _error;
  bool _busy = false;
  bool _inLibrary = false;
  bool _libraryBusy = false;

  Future<void> _toggleLibrary() async {
    setState(() => _libraryBusy = true);
    try {
      if (_inLibrary) {
        await widget.api.removeAlbumFromLibrary(widget.id);
      } else {
        await widget.api.saveAlbumToLibrary(widget.id);
      }
      if (mounted) {
        setState(() => _inLibrary = !_inLibrary);
      }
    } catch (e) {
      if (mounted) {
        showVizeError(context, e);
      }
    } finally {
      if (mounted) {
        setState(() => _libraryBusy = false);
      }
    }
  }

  Future<void> _shareAlbum() async {
    await Clipboard.setData(ClipboardData(text: widget.api.shareUrl('album', widget.id)));
    if (mounted) {
      showVizeMessage(context, 'Ссылка скопирована');
    }
  }

  @override
  void initState() {
    super.initState();
    widget.api.albumInLibrary(widget.id).then((value) {
      if (mounted) {
        setState(() => _inLibrary = value);
      }
    }).catchError((_) {});
    widget.api.album(widget.id).then((value) {
      if (mounted) {
        setState(() => _album = value);
      }
    }).catchError((e) {
      if (mounted) {
        setState(() => _error = e is ApiException ? e.localizedMessage : e.toString());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final album = _album;
    return VizeScaffold(
      header: VizeHeader(
        title: album?.title ?? 'Альбом',
        trailing: album == null
            ? null
            : IconButton(
                tooltip: 'Скопировать ссылку',
                onPressed: _shareAlbum,
                icon: Icon(Icons.share_outlined, color: context.vize.accentMuted),
              ),
      ),
      body: _error != null
          ? Padding(
              padding: const EdgeInsets.all(20),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            )
          : album == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  children: [
                    Center(
                      child: CatalogCover(
                        coverUrl: album.coverUrl,
                        height: 220,
                        width: 220,
                        radius: VizeRadii.card,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      album.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.displaySmall,
                    ),
                    const SizedBox(height: 4),
                    Breadcrumbs(items: [
                      BreadcrumbItem(album.artist.name, '/artist/${album.artist.id}'),
                      BreadcrumbItem(album.title),
                    ]),
                    if (album.year != null)
                      Text('${album.year}', style: Theme.of(context).textTheme.bodySmall),
                    if (album.genres.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      GenreChips(genres: album.genres),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        IconButton(
                          tooltip: _inLibrary ? 'Убрать из библиотеки' : 'В библиотеку',
                          onPressed: _libraryBusy ? null : _toggleLibrary,
                          icon: Icon(
                            _inLibrary ? Icons.check_circle : Icons.add_circle_outline,
                            color: _inLibrary ? Theme.of(context).colorScheme.primary : context.vize.textSecondary,
                          ),
                        ),
                        IconButton(
                          tooltip: 'В плейлист',
                          onPressed: album.tracks.isEmpty
                              ? null
                              : () => showAddToPlaylistSheet(
                                    context,
                                    widget.api,
                                    album.tracks.map((t) => t.id).toList(),
                                  ),
                          icon: Icon(Icons.playlist_add, color: context.vize.textSecondary),
                        ),
                        const Spacer(),
                        PlayCircleButton(
                          busy: _busy,
                          tooltip: 'Играть альбом',
                          onPressed: album.tracks.isEmpty || PlayerScope.maybeOf(context) == null
                              ? null
                              : () async {
                                  final player = PlayerScope.maybeOf(context);
                                  if (player == null) {
                                    return;
                                  }
                                  setState(() => _busy = true);
                                  try {
                                    await player.playAlbum(album);
                                    if (context.mounted) {
                                      openPlayer(context);
                                    }
                                  } catch (e) {
                                    if (context.mounted) {
                                      showVizeError(context, e);
                                    }
                                  } finally {
                                    if (mounted) {
                                      setState(() => _busy = false);
                                    }
                                  }
                                },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ...album.tracks.map(
                      (track) => TrackRow(
                        showCover: false,
                        leading: SizedBox(
                          width: 32,
                          child: Text('${track.trackNumber}', style: Theme.of(context).textTheme.bodySmall),
                        ),
                        title: track.title,
                        subtitle: formatDuration(track.durationMs),
                        onTap: () => context.push('/track/${track.id}'),
                      ),
                    ),
                  ],
                ),
    );
  }
}

class TrackScreen extends StatefulWidget {
  const TrackScreen({super.key, required this.api, required this.id});
  final ApiClient api;
  final String id;

  @override
  State<TrackScreen> createState() => _TrackScreenState();
}

class _TrackScreenState extends State<TrackScreen> {
  final _overrideKey = GlobalKey<TrackOverridePanelState>();
  TrackDetail? _track;
  String? _error;
  bool _busy = false;
  bool _likeBusy = false;
  PlayerController? _player;
  int _seenRendition = 0;

  @override
  void initState() {
    super.initState();
    widget.api.track(widget.id).then((value) {
      if (mounted) {
        setState(() => _track = value);
      }
    }).catchError((e) {
      if (mounted) {
        setState(() => _error = e is ApiException ? e.localizedMessage : e.toString());
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final player = PlayerScope.maybeOf(context);
    if (!identical(player, _player)) {
      _player?.removeListener(_onPlayer);
      _player = player;
      _player?.addListener(_onPlayer);
    }
  }

  @override
  void dispose() {
    _player?.removeListener(_onPlayer);
    super.dispose();
  }

  void _onPlayer() {
    final player = _player;
    if (player == null || player.renditionEpoch == _seenRendition) {
      return;
    }
    _seenRendition = player.renditionEpoch;
    final ready = player.lastRenditionReady;
    if (ready != null && ready.trackId == widget.id && ready.scope == 'private') {
      _overrideKey.currentState?.reload();
    }
  }

  Future<void> _toggleLike() async {
    final track = _track;
    if (track == null || _likeBusy) {
      return;
    }
    setState(() => _likeBusy = true);
    try {
      if (track.liked) {
        await widget.api.unlikeTrack(track.id);
        if (mounted) {
          setState(() => _track = track.copyWith(liked: false));
        }
      } else {
        await widget.api.likeTrack(track.id);
        if (mounted) {
          setState(() => _track = track.copyWith(liked: true));
        }
      }
    } catch (e) {
      if (mounted) {
        showVizeError(context, e);
      }
    } finally {
      if (mounted) {
        setState(() => _likeBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = _track;
    return VizeScaffold(
      header: VizeHeader(
        title: track?.title ?? 'Трек',
        trailing: track == null
            ? null
            : IconButton(
                tooltip: track.liked ? 'Убрать из «Мне нравится»' : 'Нравится',
                onPressed: _likeBusy ? null : _toggleLike,
                icon: Icon(
                  track.liked ? Icons.favorite : Icons.favorite_border,
                  color: track.liked ? Theme.of(context).colorScheme.error : context.vize.accentMuted,
                ),
              ),
      ),
      body: _error != null
          ? Padding(
              padding: const EdgeInsets.all(20),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            )
          : track == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  children: [
                    CatalogCover(coverUrl: track.coverUrl),
                    const SizedBox(height: 16),
                    Breadcrumbs(items: [
                      BreadcrumbItem(track.artist.name, '/artist/${track.artist.id}'),
                      BreadcrumbItem(track.album.title, '/album/${track.album.id}'),
                    ]),
                    const SizedBox(height: 4),
                    Text(
                      'Трек ${track.trackNumber} · ${formatDuration(track.durationMs)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 20),
                    if (PlayerScope.maybeOf(context) != null)
                      TrackOverridePanel(
                        key: _overrideKey,
                        api: widget.api,
                        bindings: PlayerScope.maybeOf(context)!.bindings,
                        trackId: track.id,
                        catalogDurationMs: track.durationMs,
                      ),
                    const SizedBox(height: 20),
                    if (track.availableQualities.isEmpty)
                      Text(
                        'Каталожный файл ещё не загружен. Можно привязать локальный или дождаться обработки.',
                        style: TextStyle(color: context.vize.accentMuted, fontSize: 14),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final quality in track.availableQualities)
                            VizeChip(label: quality.label, selected: true, onTap: () {}),
                        ],
                      ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: VizePrimaryButton(
                            label: 'Play',
                            busy: _busy,
                            onPressed: PlayerScope.maybeOf(context) == null
                                ? null
                                : () async {
                                    final player = PlayerScope.maybeOf(context);
                                    if (player == null) {
                                      return;
                                    }
                                    setState(() => _busy = true);
                                    try {
                                      await player.playTrack(
                                        track.id,
                                        source: _overrideKey.currentState?.preference ?? 'auto',
                                      );
                                      if (context.mounted) {
                                        openPlayer(context);
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        showVizeError(context, e);
                                      }
                                    } finally {
                                      if (mounted) {
                                        setState(() => _busy = false);
                                      }
                                    }
                                  },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                            onPressed: _likeBusy ? null : _toggleLike,
                            icon: Icon(
                              track.liked ? Icons.favorite : Icons.favorite_border,
                              color: track.liked ? Theme.of(context).colorScheme.error : Theme.of(context).colorScheme.primary,
                            ),
                            label: Text(
                              track.liked ? 'В «Мне нравится»' : 'Нравится',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                      onPressed: () => showAddToPlaylistSheet(context, widget.api, [track.id]),
                      icon: const Icon(Icons.playlist_add),
                      label: const Text('В плейлист'),
                    ),
                  ],
                ),
    );
  }
}

class LikedPlaylistScreen extends StatefulWidget {
  const LikedPlaylistScreen({super.key, required this.api});
  final ApiClient api;

  @override
  State<LikedPlaylistScreen> createState() => _LikedPlaylistScreenState();
}

class _LikedPlaylistScreenState extends State<LikedPlaylistScreen> {
  PlaylistDetail? _playlist;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final playlist = await widget.api.likedPlaylist();
      if (!mounted) {
        return;
      }
      setState(() {
        _playlist = playlist;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = e is ApiException ? e.localizedMessage : e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _playAll({String? startTrackId}) async {
    final playlist = _playlist;
    final player = PlayerScope.maybeOf(context);
    if (playlist == null || playlist.tracks.isEmpty || player == null) {
      return;
    }
    setState(() => _busy = true);
    try {
      await player.playTrackIds(
        playlist.tracks.map((t) => t.id),
        startTrackId: startTrackId,
      );
      if (!mounted) {
        return;
      }
      openPlayer(context);
    } catch (e) {
      if (!mounted) {
        return;
      }
      showVizeError(context, e);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final playlist = _playlist;
    return VizeScaffold(
      header: VizeHeader(title: playlist?.title ?? 'Мне нравится', showBack: true),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                      const SizedBox(height: 16),
                      VizePrimaryButton(label: 'Повторить', onPressed: _load),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    children: [
                      Text(
                        '${playlist?.trackCount ?? 0} треков',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 16),
                      VizePrimaryButton(
                        label: 'Играть',
                        busy: _busy,
                        onPressed: playlist == null || playlist.tracks.isEmpty
                            ? null
                            : () => _playAll(),
                      ),
                      const SizedBox(height: 20),
                      if (playlist == null || playlist.tracks.isEmpty)
                        Text(
                          'Пока пусто. Нажмите сердечко на треке.',
                          style: TextStyle(color: context.vize.accentMuted),
                        )
                      else
                        ...playlist.tracks.map(
                          (track) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: CatalogTile(
                              icon: Icons.favorite,
                              title: track.title,
                              subtitle: '${track.artistName} · ${formatDuration(track.durationMs)}',
                              onTap: () => context.push('/track/${track.id}'),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }
}

class CatalogCover extends StatefulWidget {
  const CatalogCover({
    super.key,
    this.coverUrl,
    this.height = 160,
    this.width,
    this.icon = Icons.album_outlined,
    this.iconSize = 56,
    this.radius,
  });

  final String? coverUrl;
  final double height;
  final double? width;
  final IconData icon;
  final double iconSize;
  final double? radius;

  @override
  State<CatalogCover> createState() => _CatalogCoverState();
}

class _CatalogCoverState extends State<CatalogCover> {
  Widget? _image;

  @override
  void initState() {
    super.initState();
    _rebuildImage();
  }

  @override
  void didUpdateWidget(CatalogCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coverUrl != widget.coverUrl ||
        oldWidget.height != widget.height ||
        oldWidget.width != widget.width ||
        oldWidget.icon != widget.icon ||
        oldWidget.iconSize != widget.iconSize) {
      _rebuildImage();
    }
  }

  void _rebuildImage() {
    final url = widget.coverUrl;
    if (url == null || url.isEmpty) {
      _image = null;
      return;
    }
    _image = Image.network(
      url,
      key: ValueKey<String>(url),
      fit: BoxFit.cover,
      width: widget.width ?? double.infinity,
      height: widget.height,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, _, _) => Icon(widget.icon, size: widget.iconSize, color: context.vize.accentMuted),
    );
  }

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(widget.radius ?? VizeRadii.card);
    return ClipRRect(
      borderRadius: borderRadius,
      child: Container(
        height: widget.height,
        width: widget.width ?? double.infinity,
        decoration: BoxDecoration(
          color: context.vize.surface,
          borderRadius: borderRadius,
          border: Border.all(color: context.vize.stroke),
        ),
        clipBehavior: Clip.antiAlias,
        child: _image ?? Icon(widget.icon, size: widget.iconSize, color: context.vize.accentMuted),
      ),
    );
  }
}

class CatalogTile extends StatelessWidget {
  const CatalogTile({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.coverUrl,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? coverUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return VizeCard(
      onTap: onTap,
      child: Row(
        children: [
          CatalogCover(
            coverUrl: coverUrl,
            height: 48,
            width: 48,
            icon: icon,
            iconSize: 22,
            radius: 12,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
                ],
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: context.vize.accentMuted),
        ],
      ),
    );
  }
}
