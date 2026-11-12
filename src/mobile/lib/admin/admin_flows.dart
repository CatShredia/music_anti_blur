import 'package:flutter/material.dart';

import '../api/api_client.dart';
import 'admin_api.dart';
import 'admin_common.dart';
import 'admin_data.dart';
import 'admin_dialogs.dart';
import 'admin_models.dart';

/// Текст про последствия каскадного удаления (E1).
String cascadeText(Dependents dep, {required bool artist}) {
  if (!dep.any) return 'Объект уйдёт в корзину на 180 дней.';
  final parts = [
    if (artist) 'альбомов: ${dep.albumCount}',
    'треков: ${dep.trackCount}',
  ];
  return 'Будут удалены ${parts.join(' и ')} (в корзину на 180 дней).';
}

/// Диалог удаления с зависимостями. При детях каскад включён и заблокирован: вариант «только объект» недоступен.
Future<bool> confirmCascadeDelete(BuildContext context, {required String title, required Dependents dep, required bool artist}) {
  return confirmAction(
    context,
    title: title,
    details: cascadeText(dep, artist: artist),
    confirmLabel: 'Удалить',
    destructive: true,
    extra: dep.any
        ? const CheckboxListTile(
            key: ValueKey('cascade-locked'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: true,
            onChanged: null,
            title: Text('Каскадное удаление (обязательно)'),
          )
        : null,
  );
}

/// Удаление исполнителя: счётчики, подтверждение, каскад, «Отменить». Всегда `cascade=true`, поэтому 409 `has_dependents` невозможен.
Future<bool> deleteArtistFlow(BuildContext context, ApiClient api, {required String id, required String name, VoidCallback? onChanged}) async {
  Dependents? dep;
  if (!await adminGuard(context, () async => dep = await api.adminArtistDependents(id)) || !context.mounted) return false;
  if (!await confirmCascadeDelete(context, title: 'Удалить исполнителя «$name»?', dep: dep!, artist: true) || !context.mounted) {
    return false;
  }
  final ok = await adminGuard(context, () => api.adminDeleteArtist(id, cascade: true));
  if (ok && context.mounted) {
    onChanged?.call();
    showUndo(context, message: 'Удалено. «$name»', undo: () => api.adminRestoreArtist(id), onUndone: onChanged);
  }
  return ok;
}

Future<bool> deleteAlbumFlow(BuildContext context, ApiClient api, {required String id, required String title, VoidCallback? onChanged}) async {
  Dependents? dep;
  if (!await adminGuard(context, () async => dep = await api.adminAlbumDependents(id)) || !context.mounted) return false;
  if (!await confirmCascadeDelete(context, title: 'Удалить альбом «$title»?', dep: dep!, artist: false) || !context.mounted) {
    return false;
  }
  final ok = await adminGuard(context, () => api.adminDeleteAlbum(id, cascade: true));
  if (ok && context.mounted) {
    onChanged?.call();
    showUndo(context, message: 'Удалено. «$title»', undo: () => api.adminRestoreAlbum(id), onUndone: onChanged);
  }
  return ok;
}

Future<bool> deleteTrackFlow(BuildContext context, ApiClient api, {required String id, required String title, VoidCallback? onChanged}) async {
  if (!await confirmAction(
        context,
        title: 'Удалить трек «$title»?',
        details: 'Трек уйдёт в корзину на 180 дней.',
        confirmLabel: 'Удалить',
        destructive: true,
      ) ||
      !context.mounted) {
    return false;
  }
  final ok = await adminGuard(context, () => api.adminDeleteTrack(id));
  if (ok && context.mounted) {
    onChanged?.call();
    showUndo(context, message: 'Удалено. «$title»', undo: () => api.adminRestoreTrack(id), onUndone: onChanged);
  }
  return ok;
}

/// Форма + подтверждение для создания/правки. [apply] вызывается только после «Подтвердить».
Future<bool> formThenConfirm(
  BuildContext context, {
  required String formTitle,
  required Map<String, String> fields,
  required String confirmTitle,
  required Future<void> Function(Map<String, String> values) apply,
  String? Function(Map<String, String> values)? validate,
  Map<String, AdminFieldSpec> specs = const {},
  String? doneText,
}) async {
  final v = await adminForm(context, title: formTitle, fields: fields, specs: specs);
  if (v == null || !context.mounted) return false;
  if (v.values.first.isEmpty) {
    adminToast(context, 'Название не может быть пустым');
    return false;
  }
  final details = [for (final e in v.entries) '${e.key}: ${e.value.isEmpty ? '—' : e.value}'].join('\n');
  return adminMutate(context, title: confirmTitle, details: details, doneText: doneText, action: () => apply(v));
}

/// Заголовки сводки по трекам: «Удалить N треков».
String pluralTracks(int n) => '$n ${n % 10 == 1 && n % 100 != 11 ? 'трек' : (n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 10 || n % 100 >= 20)) ? 'трека' : 'треков'}';

String qualityLabel(AdminTrackRow t) => t.totalRenditions == 0 ? '—' : '${t.readyRenditions}/${t.totalRenditions}';
