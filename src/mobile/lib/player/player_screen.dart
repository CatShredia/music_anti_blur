import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../catalog/catalog_screens.dart';
import '../library/library_screens.dart';
import '../overrides/override_models.dart';
import '../theme.dart';
import '../widgets.dart';
import '../widgets/breadcrumbs.dart';
import 'cover_color.dart';
import 'player_controller.dart';
import 'player_nav.dart';
import 'player_queue.dart';

class _PlayerCover extends StatefulWidget {
  const _PlayerCover({required this.player, required this.size});

  final PlayerController player;
  final double size;

  @override
  State<_PlayerCover> createState() => _PlayerCoverState();
}

class _PlayerCoverState extends State<_PlayerCover> {
  String? _url;

  @override
  void initState() {
    super.initState();
    _url = widget.player.coverUrl ?? widget.player.track?.coverUrl;
    widget.player.addListener(_onPlayer);
  }

  @override
  void didUpdateWidget(_PlayerCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.player, widget.player)) {
      oldWidget.player.removeListener(_onPlayer);
      widget.player.addListener(_onPlayer);
      _url = widget.player.coverUrl ?? widget.player.track?.coverUrl;
    }
  }

  @override
  void dispose() {
    widget.player.removeListener(_onPlayer);
    super.dispose();
  }

  void _onPlayer() {
    final next = widget.player.coverUrl ?? widget.player.track?.coverUrl;
    if (next != _url && mounted) {
      setState(() => _url = next);
    }
  }

  @override
  Widget build(BuildContext context) => Hero(
        tag: playerCoverHeroTag,
        child: CatalogCover(coverUrl: _url, height: widget.size, width: widget.size, radius: VizeRadii.card),
      );
}

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, required this.player});

  final PlayerController player;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  bool _dragging = false;
  double _dragMs = 0;
  bool _draggingVolume = false;
  double _dragVolume = 1;

  PlayerController get player => widget.player;

  @override
  void initState() {
    super.initState();
    player.addListener(_onPlayer);
  }

  @override
  void dispose() {
    player.removeListener(_onPlayer);
    super.dispose();
  }

  void _onPlayer() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _setQuality(String quality) async {
    try {
      await player.setQuality(quality);
    } catch (e) {
      if (mounted) {
        showVizeError(context, e);
      }
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) {
        showVizeError(context, e);
      }
    }
  }

  String get _repeatTooltip => switch (player.queue.repeat) {
        'all' => 'Повтор очереди',
        'one' => 'Повтор трека',
        _ => 'Повтор выключен',
      };

  Widget _topBar(BuildContext context) => SizedBox(
        height: 48,
        child: Row(
          children: [
            IconButton(
              tooltip: 'Свернуть',
              onPressed: () => popOrGo(context, '/home'),
              icon: const Icon(Icons.keyboard_arrow_down, size: 32),
            ),
            Expanded(
              child: Text(
                'Сейчас играет',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            const SizedBox(width: 48),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final track = player.track;
    final maxMs = player.duration.inMilliseconds.toDouble();
    final valueMs = _dragging
        ? _dragMs
        : player.position.inMilliseconds.clamp(0, maxMs.isNaN ? 0 : maxMs.toInt()).toDouble();
    final qualities = track?.availableQualities ?? const [];
    final volume = _draggingVolume ? _dragVolume : player.volume;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final media = MediaQuery.of(context);
    final coverSize = (media.size.width - 48).clamp(120.0, media.size.height * 0.4);
    final coverUrl = player.coverUrl ?? track?.coverUrl;

    return CoverColorBuilder(
      coverUrl: coverUrl,
      builder: (context, cover) {
        final top = cover == null ? context.vize.surface : adjustForContrast(cover, scheme.onSurface);
        return Scaffold(
          backgroundColor: scheme.surface,
          body: AnnotatedRegion<SystemUiOverlayStyle>(
            value: VizeTheme.overlayFor(Theme.of(context).brightness),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 400),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [top, scheme.surface],
                  stops: const [0, 0.78],
                ),
              ),
              child: SafeArea(
                child: track == null && !player.hasQueue
                    ? Column(
                        children: [
                          _topBar(context),
                          Expanded(
                            child: Center(
                              child: Text('Ничего не играет', style: TextStyle(color: context.vize.textSecondary)),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        children: [
                          GestureDetector(
                            key: const Key('player-swipe-zone'),
                            behavior: HitTestBehavior.opaque,
                            onVerticalDragEnd: (details) {
                              if ((details.primaryVelocity ?? 0) > 500) {
                                popOrGo(context, '/home');
                              }
                            },
                            child: Column(
                              children: [
                                _topBar(context),
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 16),
                                  child: Center(child: _PlayerCover(player: player, size: coverSize)),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: ListView(
                              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            track?.title ?? 'Трек',
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: text.headlineSmall?.copyWith(fontSize: 22),
                                          ),
                                          const SizedBox(height: 2),
                                          if (track != null)
                                            Breadcrumbs(items: [
                                              BreadcrumbItem(track.artist.name, '/artist/${track.artist.id}'),
                                              BreadcrumbItem(track.album.title, '/album/${track.album.id}'),
                                            ]),
                                          if (player.resolvedSource != null)
                                            Text(sourceLabel(player.resolvedSource!), style: text.bodySmall),
                                        ],
                                      ),
                                    ),
                                    if (track != null)
                                      IconButton(
                                        tooltip: track.liked ? 'Убрать из «Мне нравится»' : 'Нравится',
                                        onPressed: () => _run(() async {
                                          await player.toggleLikeCurrent();
                                        }),
                                        icon: Icon(
                                          track.liked ? Icons.favorite : Icons.favorite_border,
                                          color: track.liked ? scheme.primary : context.vize.textSecondary,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                Slider(
                                  min: 0,
                                  max: maxMs <= 0 ? 1 : maxMs,
                                  value: maxMs <= 0 ? 0 : valueMs.clamp(0, maxMs),
                                  onChanged: maxMs <= 0 || player.followingRemote
                                      ? null
                                      : (value) => setState(() {
                                            _dragging = true;
                                            _dragMs = value;
                                          }),
                                  onChangeEnd: maxMs <= 0 || player.followingRemote
                                      ? null
                                      : (value) async {
                                          setState(() => _dragging = false);
                                          await player.seek(Duration(milliseconds: value.round()));
                                        },
                                ),
                                Row(
                                  children: [
                                    Text(formatClock(player.position), style: text.bodySmall),
                                    const Spacer(),
                                    Text(formatClock(player.duration), style: text.bodySmall),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    IconButton(
                                      tooltip: player.queue.shuffle ? 'Перемешивание включено' : 'Перемешать',
                                      onPressed: () => _run(player.toggleShuffle),
                                      icon: Icon(
                                        Icons.shuffle,
                                        color: player.queue.shuffle ? scheme.primary : context.vize.textSecondary,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Предыдущий',
                                      onPressed: player.canSkipPrevious ? () => _run(player.previous) : null,
                                      icon: Icon(
                                        Icons.skip_previous,
                                        color: player.canSkipPrevious ? scheme.onSurface : context.vize.textSecondary,
                                        size: 36,
                                      ),
                                    ),
                                    SizedBox(
                                      width: 64,
                                      height: 64,
                                      child: IconButton.filled(
                                        tooltip: player.followingRemote
                                            ? 'Управляется на другом устройстве'
                                            : (player.playing ? 'Пауза' : 'Play'),
                                        onPressed: player.canTogglePlay ? () => _run(player.togglePlay) : null,
                                        iconSize: 32,
                                        icon: Icon(player.playing ? Icons.pause : Icons.play_arrow),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Следующий',
                                      onPressed: player.canSkipNext ? () => _run(player.next) : null,
                                      icon: Icon(
                                        Icons.skip_next,
                                        color: player.canSkipNext ? scheme.onSurface : context.vize.textSecondary,
                                        size: 36,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: _repeatTooltip,
                                      onPressed: () => player.cycleRepeat(),
                                      icon: Icon(
                                        player.queue.repeat == 'one' ? Icons.repeat_one : Icons.repeat,
                                        color: player.queue.repeat == 'off' ? context.vize.textSecondary : scheme.primary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Icon(
                                      volume <= 0 ? Icons.volume_off : Icons.volume_up,
                                      color: context.vize.textSecondary,
                                      size: 22,
                                    ),
                                    Expanded(
                                      child: Slider(
                                        min: 0,
                                        max: 1,
                                        value: volume.clamp(0, 1),
                                        onChanged: (value) {
                                          setState(() {
                                            _draggingVolume = true;
                                            _dragVolume = value;
                                          });
                                          unawaited(player.setVolume(value));
                                        },
                                        onChangeEnd: (value) async {
                                          setState(() => _draggingVolume = false);
                                          await player.setVolume(value);
                                        },
                                      ),
                                    ),
                                    Text('${(volume * 100).round()}%', style: text.bodySmall),
                                  ],
                                ),
                                if (player.followingRemote) ...[
                                  const SizedBox(height: 12),
                                  Text(
                                    player.playing ? 'Играет на другом устройстве' : 'На другом устройстве на паузе',
                                    textAlign: TextAlign.center,
                                    style: text.bodySmall,
                                  ),
                                  const SizedBox(height: 12),
                                  VizePrimaryButton(
                                    label: 'Играть здесь',
                                    onPressed: () => _run(player.playHere),
                                  ),
                                ],
                                if (player.devices.isNotEmpty) ...[
                                  const SizedBox(height: 20),
                                  Text('Устройства', style: text.titleMedium),
                                  const SizedBox(height: 8),
                                  for (final device in player.devices)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 4),
                                      child: Text(
                                        device.deviceId == player.myDeviceId ? 'Это устройство' : 'Другое устройство',
                                        style: text.bodySmall,
                                      ),
                                    ),
                                ],
                                if (player.loading && !player.playing) ...[
                                  const SizedBox(height: 12),
                                  const Center(child: CircularProgressIndicator()),
                                ],
                                const SizedBox(height: 24),
                                Text('Качество', style: text.titleMedium),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    VizeChip(
                                      label: PlayerController.qualityLabel('auto'),
                                      selected: player.followsSettings,
                                      onTap: qualities.isEmpty ? () {} : () => _setQuality('auto'),
                                    ),
                                    for (final quality in qualities)
                                      VizeChip(
                                        label: quality.label,
                                        selected: !player.followsSettings && player.requestedQuality == quality.code,
                                        onTap: () => _setQuality(quality.code),
                                      ),
                                  ],
                                ),
                                if (qualities.length == 1)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 12),
                                    child: Text('Доступно одно качество.', style: text.bodySmall),
                                  ),
                                const SizedBox(height: 28),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Очередь · ${player.queue.items.length}',
                                        style: text.titleMedium,
                                      ),
                                    ),
                                    if (player.queue.items.isNotEmpty)
                                      TextButton.icon(
                                        onPressed: () => showAddToPlaylistSheet(
                                          context,
                                          player.api,
                                          player.queue.items.map((i) => i.trackId).toSet().toList(),
                                        ),
                                        icon: const Icon(Icons.playlist_add),
                                        label: const Text('В плейлист'),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                if (player.queue.items.isEmpty)
                                  Text('Очередь пуста.', style: text.bodySmall)
                                else
                                  for (final item in player.queue.items)
                                    _QueueTile(player: player, item: item, onTap: _run),
                              ],
                            ),
                          ),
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

class _QueueTile extends StatelessWidget {
  const _QueueTile({
    required this.player,
    required this.item,
    required this.onTap,
  });

  final PlayerController player;
  final QueueItem item;
  final Future<void> Function(Future<void> Function() action) onTap;

  @override
  Widget build(BuildContext context) {
    final current = item.itemId == player.queue.currentItemId;
    final label = player.labelFor(item);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: current ? context.vize.surface : context.vize.bgElevated,
        borderRadius: BorderRadius.circular(VizeRadii.card),
        child: InkWell(
          onTap: current ? null : () => onTap(() => player.playQueueItem(item.itemId)),
          borderRadius: BorderRadius.circular(VizeRadii.card),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(
                  current && player.playing ? Icons.volume_up : Icons.audiotrack_outlined,
                  color: current ? Theme.of(context).colorScheme.primary : context.vize.textSecondary,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontWeight: current ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (label.subtitle.isNotEmpty) label.subtitle,
                          sourceLabel(current && player.resolvedSource != null
                              ? player.resolvedSource!
                              : item.sourcePreference),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String formatClock(Duration value) {
  final minutes = value.inMinutes;
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}
