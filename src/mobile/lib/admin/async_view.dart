import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../theme.dart';
import 'admin_common.dart';

/// Состояния экрана (E4): skeleton, пусто (иконка, текст, CTA), ошибка (текст, RequestId, «Повторить»).
class AsyncView<T> extends StatelessWidget {
  const AsyncView({
    super.key,
    required this.data,
    required this.builder,
    this.error,
    this.onRetry,
    this.isEmpty,
    this.emptyIcon = Icons.inbox_outlined,
    this.emptyText = 'Здесь пока пусто',
    this.emptyAction,
  });

  /// `null` и нет ошибки: идёт загрузка.
  final T? data;
  final Object? error;
  final Widget Function(T data) builder;
  final VoidCallback? onRetry;
  final bool Function(T data)? isEmpty;
  final IconData emptyIcon;
  final String emptyText;
  final Widget? emptyAction;

  @override
  Widget build(BuildContext context) {
    final d = data;
    if (d == null) {
      return error == null ? const AdminSkeleton() : AdminErrorView(error: error!, onRetry: onRetry);
    }
    if (isEmpty?.call(d) ?? false) {
      return AdminEmptyView(icon: emptyIcon, text: emptyText, action: emptyAction);
    }
    return builder(d);
  }
}

class AdminSkeleton extends StatelessWidget {
  const AdminSkeleton({super.key, this.rows = 6});

  final int rows;

  @override
  Widget build(BuildContext context) {
    final color = context.vize.surface;
    return Semantics(
      label: 'Загрузка',
      child: Column(
        key: const ValueKey('admin-skeleton'),
        children: [
          for (var i = 0; i < rows; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(height: 56, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(VizeRadii.card))),
            ),
        ],
      ),
    );
  }
}

class AdminEmptyView extends StatelessWidget {
  const AdminEmptyView({super.key, required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: context.vize.textSecondary),
            const SizedBox(height: 12),
            Text(text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.vize.textSecondary)),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      );
}

class AdminErrorView extends StatelessWidget {
  const AdminErrorView({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final e = error;
    final rid = e is ApiException ? e.requestId : null;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, size: 48, color: scheme.error),
          const SizedBox(height: 12),
          Text(adminErrorText(error), textAlign: TextAlign.center),
          if (rid != null) ...[
            const SizedBox(height: 4),
            SelectableText('RequestId: $rid', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.vize.textSecondary)),
          ],
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            FilledButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Повторить')),
          ],
        ],
      ),
    );
  }
}
