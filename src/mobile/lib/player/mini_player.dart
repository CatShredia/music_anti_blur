import 'dart:async';

import 'package:flutter/material.dart';

import '../catalog/catalog_screens.dart';
import '../overrides/override_models.dart';
import '../theme.dart';
import 'cover_color.dart';
import 'player_controller.dart';
import 'player_nav.dart';

class PlayerNoticeHost extends StatefulWidget {
  const PlayerNoticeHost({
    super.key,
    required this.player,
    required this.messengerKey,
    required this.child,
  });

  final PlayerController player;
  final GlobalKey<ScaffoldMessengerState> messengerKey;
  final Widget child;

  @override
  State<PlayerNoticeHost> createState() => _PlayerNoticeHostState();
}

class _PlayerNoticeHostState extends State<PlayerNoticeHost> {
  int _seen = 0;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_onPlayer);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(widget.player.restoreIfNeeded());
    });
  }

  @override
  void dispose() {
    widget.player.removeListener(_onPlayer);
    super.dispose();
  }

  void _onPlayer() {
    final player = widget.player;
    if (player.noticeEpoch == _seen || player.notice == null) {
      return;
    }
    _seen = player.noticeEpoch;
    final text = player.notice!;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.messengerKey.currentState?.showSnackBar(SnackBar(content: Text(text)));
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({super.key});

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.maybeOf(context);
    if (player == null) {
      return const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final track = player.track;
        final idle = !player.hasLastTrack;
        final title = idle
            ? 'Ничего не играет'
            : (track?.title ?? player.labelFor(player.queue.current!).title);
        final subtitle = idle
            ? 'Синхронизируется между устройствами'
            : player.followingRemote
                ? (player.playing ? 'Играет на другом устройстве' : 'На другом устройстве')
                : sourceLabel(player.resolvedSource ?? player.queue.current?.sourcePreference ?? 'auto');
        final totalMs = player.duration.inMilliseconds;
        return MiniPlayerView(
          title: title,
          subtitle: subtitle,
          coverUrl: idle ? null : player.coverUrl,
          idle: idle,
          playing: player.playing,
          progress: totalMs <= 0 ? 0 : (player.position.inMilliseconds / totalMs).clamp(0.0, 1.0),
          canTogglePlay: player.canTogglePlay,
          canSkipNext: !idle && player.canSkipNext,
          canSkipPrevious: !idle && player.canSkipPrevious,
          playTooltip: idle
              ? 'Нет трека'
              : player.followingRemote
                  ? 'Управляется на другом устройстве'
                  : (player.playing ? 'Пауза' : 'Play'),
          onOpen: () => openPlayer(context),
          onTogglePlay: () => player.togglePlay(),
          onNext: () => _run(context, player.next),
          onPrevious: () => _run(context, player.previous),
        );
      },
    );
  }

  static Future<void> _run(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }
}

/// Плавающий мини-плеер: радиус 8, отступы 8, высота 64, прогресс 2 px снизу.
/// Фон берётся из цвета обложки (с контрастом >= 4.5 к тексту), без обложки это `surface`.
/// Свайп влево/вправо переключает трек, тап открывает плеер.
class MiniPlayerView extends StatelessWidget {
  const MiniPlayerView({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onOpen,
    required this.onTogglePlay,
    required this.onNext,
    required this.onPrevious,
    this.coverUrl,
    this.idle = false,
    this.playing = false,
    this.progress = 0,
    this.canTogglePlay = true,
    this.canSkipNext = true,
    this.canSkipPrevious = true,
    this.playTooltip = 'Play',
  });

  final String title;
  final String subtitle;
  final String? coverUrl;
  final bool idle;
  final bool playing;
  final double progress;
  final bool canTogglePlay;
  final bool canSkipNext;
  final bool canSkipPrevious;
  final String playTooltip;
  final VoidCallback onOpen;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;
  final VoidCallback onPrevious;

  static const _swipeVelocity = 250.0;

  void _onDragEnd(DragEndDetails details) {
    final v = details.primaryVelocity ?? 0;
    if (v <= -_swipeVelocity && canSkipNext) {
      onNext();
    } else if (v >= _swipeVelocity && canSkipPrevious) {
      onPrevious();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CoverColorBuilder(
      coverUrl: coverUrl,
      builder: (context, cover) {
        final base = cover == null ? context.vize.surface : adjustForContrast(cover, scheme.onSurface);
        final secondary = context.vize.textSecondary;
        return Padding(
          padding: const EdgeInsets.all(8),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragEnd: _onDragEnd,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 400),
              height: 64,
              decoration: BoxDecoration(
                color: base,
                borderRadius: BorderRadius.circular(VizeRadii.card),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: InkWell(
                      onTap: onOpen,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 4, 0),
                        child: Row(
                          children: [
                            Hero(
                              tag: playerCoverHeroTag,
                              child: CatalogCover(
                                coverUrl: coverUrl,
                                height: 40,
                                width: 40,
                                icon: idle ? Icons.music_note_outlined : Icons.album_outlined,
                                iconSize: 22,
                                radius: VizeRadii.cover,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontSize: 14, color: scheme.onSurface),
                                  ),
                                  Text(
                                    subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.labelMedium?.copyWith(color: secondary),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: playTooltip,
                              onPressed: canTogglePlay ? onTogglePlay : null,
                              icon: Icon(
                                playing ? Icons.pause : Icons.play_arrow,
                                color: canTogglePlay ? scheme.onSurface : secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 2,
                    child: Stack(
                      children: [
                        Positioned.fill(child: ColoredBox(color: scheme.onSurface.withValues(alpha: 0.25))),
                        FractionallySizedBox(
                          widthFactor: progress.clamp(0.0, 1.0),
                          child: ColoredBox(color: scheme.onSurface),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
