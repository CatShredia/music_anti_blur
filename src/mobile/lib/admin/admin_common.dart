import 'dart:async';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'package:go_router/go_router.dart';

import '../api/api_client.dart';
import '../catalog/catalog_models.dart';
import 'admin_api.dart';
import 'admin_dialogs.dart';
import 'admin_models.dart';
import '../validation/catalog_rules.dart';
import 'folder_parser.dart';
import 'import_eta.dart';
import 'import_runner.dart';
import 'source_uploader.dart';
import '../theme.dart';
import '../widgets/breadcrumbs.dart';

// ---------------------------------------------------------------- helpers

void adminToast(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

/// Текст ошибки для тостов и экранов.
String adminErrorText(Object e) => describeError(e);

/// Отложенный вызов (поиск без Enter, 300 мс).
class Debouncer {
  Debouncer([this.delay = const Duration(milliseconds: 300)]);

  final Duration delay;
  Timer? _timer;

  void run(void Function() action) {
    _timer?.cancel();
    _timer = Timer(delay, action);
  }

  void dispose() => _timer?.cancel();
}

String adminDate(DateTime? d) => d == null ? '—' : '${d.toLocal()}'.split(' ').first;

/// Сколько осталось до автоочистки корзины.
String purgeCountdown(DateTime purgeAt, [DateTime? now]) {
  final left = purgeAt.difference(now ?? DateTime.now());
  if (left.isNegative) return 'сегодня';
  final days = left.inDays;
  return days == 0 ? 'меньше суток' : '$days дн.';
}

Future<bool> adminGuard(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } catch (e) {
    if (context.mounted) {
      adminToast(context, describeError(e));
    }
    return false;
  }
}

/// Подсказка, валидатор и нормализация значения поля формы.
class AdminFieldSpec {
  const AdminFieldSpec({this.hint, this.validator, this.normalize});

  /// Текст всплывающей подсказки у иконки в поле.
  final String? hint;

  /// Возвращает текст ошибки или `null`.
  final String? Function(String value)? validator;

  /// Применяется к значению перед возвратом из диалога.
  final String Function(String value)? normalize;
}

/// Спецификации по умолчанию, ключ — подпись поля.
final Map<String, AdminFieldSpec> adminDefaultFieldSpecs = {
  'ISRC': AdminFieldSpec(
    hint: CatalogRules.isrcHint,
    validator: (v) => CatalogRules.isrcCode(v) == null ? null : 'Формат: 2 буквы, 3 буквы/цифры, 7 цифр (например RUA1D2400001)',
    normalize: CatalogRules.normalizeIsrc,
  ),
};

/// Форма из текстовых полей. [specs] дополняют [adminDefaultFieldSpecs] (поле «ISRC» получает подсказку и проверку).
Future<Map<String, String>?> adminForm(
  BuildContext context, {
  required String title,
  required Map<String, String> fields,
  Map<String, AdminFieldSpec> specs = const {},
}) {
  return showDialog<Map<String, String>>(
    context: context,
    builder: (_) => _FormDialog(title: title, fields: fields, specs: {...adminDefaultFieldSpecs, ...specs}),
  );
}

/// Форма из текстовых полей. Контроллеры живут в состоянии диалога и освобождаются вместе с ним.
class _FormDialog extends StatefulWidget {
  const _FormDialog({required this.title, required this.fields, required this.specs});

  final String title;
  final Map<String, String> fields;
  final Map<String, AdminFieldSpec> specs;

  @override
  State<_FormDialog> createState() => _FormDialogState();
}

class _FormDialogState extends State<_FormDialog> {
  final _formKey = GlobalKey<FormState>();

  late final Map<String, TextEditingController> _controllers = {
    for (final e in widget.fields.entries) e.key: TextEditingController(text: e.value),
  };

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 360,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in _controllers.entries) _field(e.key, e.value),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
        FilledButton(
          onPressed: () {
            if (!(_formKey.currentState?.validate() ?? true)) {
              return;
            }
            Navigator.pop(context, {
              for (final e in _controllers.entries)
                e.key: widget.specs[e.key]?.normalize?.call(e.value.text.trim()) ?? e.value.text.trim(),
            });
          },
          child: const Text('Сохранить'),
        ),
      ],
    );
  }

  Widget _field(String label, TextEditingController controller) {
    final spec = widget.specs[label];
    final hint = spec?.hint;
    final validator = spec?.validator;
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: hint == null
            ? null
            : Tooltip(
                message: hint,
                triggerMode: TooltipTriggerMode.tap,
                showDuration: const Duration(seconds: 12),
                constraints: const BoxConstraints(maxWidth: 320),
                child: const Icon(Icons.info_outline, size: 20),
              ),
      ),
      validator: validator == null ? null : (v) => validator(v?.trim() ?? ''),
    );
  }
}

Color adminStatusColor(BuildContext context, String status) {
  final scheme = Theme.of(context).colorScheme;
  return switch (status) {
    'ready' => scheme.primary,
    'failed' => scheme.error,
    'processing' || 'pending' => context.vize.warning,
    _ => context.vize.textSecondary,
  };
}

String statusLabel(String status) => switch (status) {
      'ready' => 'Ready',
      'failed' => 'Failed',
      'processing' || 'pending' => 'В работе',
      _ => 'Нет файла',
    };

class StatusBadge extends StatelessWidget {
  const StatusBadge(this.status, {super.key});

  final String status;

  @override
  Widget build(BuildContext context) => Chip(
        label: Text(statusLabel(status)),
        side: BorderSide(color: adminStatusColor(context, status)),
        visualDensity: VisualDensity.compact,
      );
}

/// Страница админки: крошки, заголовок, действия. [crumbs] заменяют кнопки «← …».
class AdminPage extends StatelessWidget {
  const AdminPage({super.key, required this.title, required this.child, this.actions = const [], this.crumbs = const []});

  final String title;
  final Widget child;
  final List<Widget> actions;
  final List<BreadcrumbItem> crumbs;

  @override
  // Переход страницы кладёт в дерево ColoredBox: без своего Material ListTile не показывает заливку и рябь
  // (в debug это ассерт). Material должен быть внутри страницы, поэтому он здесь, а не в оболочке.
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (crumbs.isNotEmpty) Breadcrumbs(items: crumbs, onNavigate: (c, r) => c.go(r)),
              Text(title, style: Theme.of(context).textTheme.headlineSmall),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
              ],
              const SizedBox(height: 16),
              Expanded(child: child),
            ],
          ),
        ),
      );
}

Future<void> pickAndUploadSource(BuildContext context, ApiClient api, String trackId, {String? trackTitle}) async {
  final picked = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: audioExtensions.toList(),
    withData: true,
  );
  final file = picked?.files.firstOrNull;
  if (file == null || file.bytes == null || !context.mounted) {
    return;
  }
  if (file.size > SourceUploader.maxBytes) {
    adminToast(context, 'Файл больше 100 МБ');
    return;
  }
  if (!await confirmAction(
    context,
    title: 'Загрузить файл для трека?',
    details: 'Файл: ${file.name}\nТрек: ${trackTitle ?? trackId}\nСтарый файл будет заменён новым.',
    confirmLabel: 'Загрузить',
  ) || !context.mounted) {
    return;
  }
  final stage = ValueNotifier<(String, double)>(('старт', 0));
  final cancelToken = CancelToken();
  final meter = SpeedMeter();
  final etaThrottle = EtaThrottle();
  final eta = ValueNotifier<String>('оценивается…');
  BuildContext? dialogContext;
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        dialogContext = ctx;
        return AlertDialog(
          title: Text(file.name),
          content: ValueListenableBuilder<(String, double)>(
            valueListenable: stage,
            builder: (_, v, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(v.$1),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: v.$2),
                const SizedBox(height: 8),
                ValueListenableBuilder<String>(valueListenable: eta, builder: (_, e, _) => Text('Осталось: $e')),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: cancelToken.cancel,
              child: const Text('Отменить'),
            ),
          ],
        );
      },
    ),
  );
  String result;
  try {
    final status = await SourceUploader.forClient(api).upload(
      trackId: trackId,
      fileName: file.name,
      bytes: file.bytes!,
      cancelToken: cancelToken,
      onProgress: (s, p) {
        stage.value = (s, p);
        final now = DateTime.now();
        if (s == 'загрузка') {
          meter.add(now, (p * file.size).round());
          final raw = uploadEta(remainingBytes: ((1 - p) * file.size).round(), bytesPerSecond: meter.bytesPerSecond());
          eta.value = formatEta(etaThrottle.update(now, raw));
        } else if (s == 'обработка') {
          eta.value = 'обработка…';
        }
      },
    );
    result = status.isReady ? 'Готово' : 'Ошибка: ${status.errorMessage ?? status.status}';
  } on UploadCancelled {
    result = 'Отменено';
  } catch (e) {
    result = describeError(e);
  }
  // Закрываем именно свой диалог, а не верхний маршрут: пользователь мог уйти с экрана.
  final dialog = dialogContext;
  if (dialog != null && dialog.mounted) {
    Navigator.of(dialog).pop();
  }
  // Диалог ещё анимируется и слушает notifier: освобождаем после его закрытия.
  Future<void>.delayed(const Duration(milliseconds: 400), () {
    stage.dispose();
    eta.dispose();
  });
  if (context.mounted) {
    adminToast(context, result);
  }
}

// ---------------------------------------------------------------- genres

String adminGenresLabel(List<GenreRef> genres) =>
    genres.isEmpty ? 'Жанры' : 'Жанры: ${genres.map((g) => g.name).join(', ')}';

/// Выбор жанров из справочника (до 10). `null` — отмена.
Future<List<String>?> adminPickGenres(BuildContext context, ApiClient api, List<String> selected) {
  return showDialog<List<String>>(
    context: context,
    builder: (_) => _GenrePickerDialog(api: api, selected: selected),
  );
}

class _GenrePickerDialog extends StatefulWidget {
  const _GenrePickerDialog({required this.api, required this.selected});

  final ApiClient api;
  final List<String> selected;

  @override
  State<_GenrePickerDialog> createState() => _GenrePickerDialogState();
}

class _GenrePickerDialogState extends State<_GenrePickerDialog> {
  static const _max = 10;

  late final Set<String> _selected = {...widget.selected};
  List<AdminGenre>? _all;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.api.adminGenres().then((value) {
      if (mounted) setState(() => _all = value);
    }).catchError((Object e) {
      if (mounted) setState(() => _error = describeError(e));
    });
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    return AlertDialog(
      title: Text('Жанры (${_selected.length}/$_max)'),
      content: SizedBox(
        width: 360,
        height: 360,
        child: _error != null
            ? Text(_error!)
            : all == null
                ? const Center(child: CircularProgressIndicator())
                : all.isEmpty
                    ? const Text('Справочник пуст: добавьте жанры в разделе «Жанры».')
                    : ListView(
                        children: [
                          for (final g in all)
                            CheckboxListTile(
                              title: Text(g.name),
                              value: _selected.contains(g.id),
                              onChanged: !_selected.contains(g.id) && _selected.length >= _max
                                  ? null
                                  : (v) => setState(() => v == true ? _selected.add(g.id) : _selected.remove(g.id)),
                            ),
                        ],
                      ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
        FilledButton(onPressed: () => Navigator.pop(context, _selected.toList()), child: const Text('Сохранить')),
      ],
    );
  }
}
