import 'package:flutter/material.dart';

import '../player/cover_color.dart';
import '../theme.dart';
import 'catalog_screens.dart';
import 'discovery_api.dart';

/// Быстрая плитка «недавнее»: высота 56, обложка слева.
class QuickTile extends StatelessWidget {
  const QuickTile({super.key, required this.title, required this.onTap, this.coverUrl, this.icon = Icons.audiotrack_outlined});

  final String title;
  final String? coverUrl;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.vize.surface,
      borderRadius: BorderRadius.circular(VizeRadii.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 56,
          child: Row(
            children: [
              CatalogCover(coverUrl: coverUrl, height: 56, width: 56, icon: icon, iconSize: 24, radius: 0),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.onSurface),
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// Сетка 2xN из [QuickTile].
class QuickGrid extends StatelessWidget {
  const QuickGrid({super.key, required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      mainAxisExtent: 56,
      children: tiles,
    );
  }
}

/// Раздел с заголовком 24/700 и горизонтальной каруселью карточек.
class CarouselSection extends StatelessWidget {
  const CarouselSection({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 24, bottom: 12),
          child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
        ),
        SizedBox(
          height: 196,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: children.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) => children[i],
          ),
        ),
      ],
    );
  }
}

/// Карточка карусели: обложка 140 (круглая у исполнителя) и подписи.
class CarouselCard extends StatelessWidget {
  const CarouselCard({super.key, required this.title, required this.onTap, this.subtitle, this.coverUrl, this.round = false, this.icon = Icons.album_outlined});

  final String title;
  final String? subtitle;
  final String? coverUrl;
  final bool round;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 140,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(VizeRadii.card),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CatalogCover(
              coverUrl: coverUrl,
              height: 140,
              width: 140,
              icon: icon,
              iconSize: 44,
              radius: round ? 70 : VizeRadii.card,
            ),
            const SizedBox(height: 8),
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 14)),
            if (subtitle != null && subtitle!.isNotEmpty)
              Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// Цвет плитки жанра: детерминирован по id (одна и та же плитка всегда одного цвета),
/// оттенок берётся из хэша, насыщенность и яркость подгоняются под контраст с [text].
Color genreTileColor(String id, Color text) {
  var hash = 0;
  for (final unit in id.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  final base = HSLColor.fromAHSL(1, (hash % 360).toDouble(), 0.5, 0.4).toColor();
  return adjustForContrast(base, text);
}

/// Сетка жанров в 2 колонки, радиус 8.
class GenreGrid extends StatelessWidget {
  const GenreGrid({super.key, required this.genres, required this.onTap});

  final List<GenreListItem> genres;
  final void Function(GenreListItem genre) onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).colorScheme.onSurface;
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      mainAxisExtent: 88,
      children: [
        for (final genre in genres)
          Material(
            key: ValueKey('genre-${genre.id}'),
            color: genreTileColor(genre.id, text),
            borderRadius: BorderRadius.circular(VizeRadii.card),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onTap(genre),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Text(
                    genre.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(color: text),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Строка трека высотой 56: обложка 40 (если есть), название и подпись с многоточием.
class TrackRow extends StatelessWidget {
  const TrackRow({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.coverUrl,
    this.showCover = true,
    this.leading,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final String? coverUrl;
  final bool showCover;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(VizeRadii.card),
      child: SizedBox(
        height: 56,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              ?leading,
              if (showCover) ...[
                CatalogCover(coverUrl: coverUrl, height: 40, width: 40, icon: Icons.audiotrack_outlined, iconSize: 20, radius: VizeRadii.cover),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// Круглая кнопка play в accent.
class PlayCircleButton extends StatelessWidget {
  const PlayCircleButton({super.key, required this.onPressed, this.busy = false, this.size = 56, this.tooltip = 'Играть'});

  final VoidCallback? onPressed;
  final bool busy;
  final double size;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: IconButton.filled(
        tooltip: tooltip,
        onPressed: busy ? null : onPressed,
        iconSize: size * 0.5,
        icon: busy
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.play_arrow),
      ),
    );
  }
}
