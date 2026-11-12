import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme.dart';

class BreadcrumbItem {
  const BreadcrumbItem(this.label, [this.route]);

  final String label;

  /// null: звено не кликабельно (обычно последнее).
  final String? route;
}

/// Хлебные крошки «Исполнитель › Альбом». Каждое звено с маршрутом кликабельно,
/// длинные названия обрезаются многоточием.
class Breadcrumbs extends StatelessWidget {
  const Breadcrumbs({super.key, required this.items, this.onNavigate});

  final List<BreadcrumbItem> items;

  /// По умолчанию `context.push(route)`, чтобы кнопка «Назад» возвращала на экран-источник.
  final void Function(BuildContext context, String route)? onNavigate;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const SizedBox.shrink();
    }
    final base = Theme.of(context).textTheme.bodySmall ?? const TextStyle();
    final linkStyle = base.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600);
    final lastStyle = base.copyWith(color: context.vize.textSecondary);
    final children = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final route = item.route;
      if (i > 0) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text('›', style: lastStyle),
        ));
      }
      final text = Text(
        item.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: route == null ? lastStyle : linkStyle,
      );
      children.add(
        Flexible(
          child: route == null
              ? text
              : InkWell(
                  onTap: () => (onNavigate ?? _push)(context, route),
                  child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: text),
                ),
        ),
      );
    }
    return Row(mainAxisSize: MainAxisSize.min, children: children);
  }

  static void _push(BuildContext context, String route) => context.push(route);
}
