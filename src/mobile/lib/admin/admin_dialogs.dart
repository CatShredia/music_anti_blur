import 'dart:async';

import 'package:flutter/material.dart';

import 'admin_common.dart';

/// Единое подтверждение изменяющего действия (E2).
/// Фокус по умолчанию на «Отмена»; деструктивная кнопка красная (цвет `error` темы).
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  String? details,
  String confirmLabel = 'Подтвердить',
  bool destructive = false,
  Widget? extra,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      return AlertDialog(
        title: Text(title),
        content: details == null && extra == null
            ? null
            : SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [if (details != null) Text(details), ?extra],
                ),
              ),
        actions: [
          TextButton(autofocus: true, onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          FilledButton(
            style: destructive ? FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError) : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return ok ?? false;
}

/// Необратимое действие: кнопка активна, только когда введено [phrase] (название или слово «УДАЛИТЬ»).
Future<bool> confirmTyped(
  BuildContext context, {
  required String title,
  required String phrase,
  String? details,
  String confirmLabel = 'Удалить навсегда',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _TypedDialog(title: title, phrase: phrase, details: details, confirmLabel: confirmLabel),
  );
  return ok ?? false;
}

class _TypedDialog extends StatefulWidget {
  const _TypedDialog({required this.title, required this.phrase, required this.confirmLabel, this.details});

  final String title;
  final String phrase;
  final String? details;
  final String confirmLabel;

  @override
  State<_TypedDialog> createState() => _TypedDialogState();
}

class _TypedDialogState extends State<_TypedDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.details != null) Text(widget.details!),
            const SizedBox(height: 12),
            Text('Действие необратимо. Введите «${widget.phrase}» для подтверждения.'),
            const SizedBox(height: 8),
            TextField(controller: _c, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Подтверждение')),
          ],
        ),
      ),
      actions: [
        TextButton(autofocus: true, onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
          onPressed: _c.text.trim() == widget.phrase ? () => Navigator.pop(context, true) : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// SnackBar «Удалено. Отменить» на 6 секунд; [undo] вызывает restore.
void showUndo(BuildContext context, {required String message, required Future<void> Function() undo, VoidCallback? onUndone}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      duration: const Duration(seconds: 6),
      action: SnackBarAction(
        label: 'Отменить',
        onPressed: () async {
          try {
            await undo();
            messenger.showSnackBar(const SnackBar(content: Text('Восстановлено')));
            onUndone?.call();
          } catch (e) {
            messenger.showSnackBar(SnackBar(content: Text(adminErrorText(e))));
          }
        },
      ),
    ),
  );
}

/// Подтверждение + вызов API + итог. Возвращает `true`, если действие выполнено.
/// [undo] задаёт обратимое удаление: вместо тоста показывается «Удалено. Отменить».
Future<bool> adminMutate(
  BuildContext context, {
  required String title,
  required Future<void> Function() action,
  String? details,
  String confirmLabel = 'Подтвердить',
  bool destructive = false,
  Widget? extra,
  String? doneText,
  Future<void> Function()? undo,
  VoidCallback? onUndone,
}) async {
  if (!await confirmAction(context, title: title, details: details, confirmLabel: confirmLabel, destructive: destructive, extra: extra)) {
    return false;
  }
  if (!context.mounted) return false;
  final ok = await adminGuard(context, action);
  if (ok && context.mounted) {
    if (undo != null) {
      showUndo(context, message: doneText ?? 'Удалено.', undo: undo, onUndone: onUndone);
    } else if (doneText != null) {
      adminToast(context, doneText);
    }
  }
  return ok;
}

/// Итог массового действия.
class BulkResult {
  BulkResult(this.total, this.ok, this.errors);

  final int total;
  final int ok;
  final List<String> errors;

  bool get allOk => errors.isEmpty;

  String get summary => allOk ? 'Готово: $ok из $total' : '$ok из $total, ошибки: ${errors.take(3).join('; ')}${errors.length > 3 ? '…' : ''}';
}

/// Клиентский цикл с параллельностью [parallel] (F3, E5). [label] даёт подпись элемента для ошибки.
Future<BulkResult> runBulk<T>(
  List<T> items,
  Future<void> Function(T item) work, {
  String Function(T item)? label,
  int parallel = 3,
}) async {
  var next = 0;
  var ok = 0;
  final errors = <String>[];
  Future<void> worker() async {
    while (next < items.length) {
      final item = items[next++];
      try {
        await work(item);
        ok++;
      } catch (e) {
        errors.add('${label?.call(item) ?? 'элемент'}: ${adminErrorText(e)}');
      }
    }
  }

  await Future.wait([for (var i = 0; i < parallel && i < items.length; i++) worker()]);
  return BulkResult(items.length, ok, errors);
}
