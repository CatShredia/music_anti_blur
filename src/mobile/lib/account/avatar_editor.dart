import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../admin/admin_dialogs.dart';
import '../admin/cover_editor.dart';
import '../api/api_client.dart';
import '../theme.dart';
import '../widgets.dart';
import '../widgets/user_avatar.dart';

/// Ограничения аватара: JPEG, сторона не больше 1024 px, сервер принимает до 5 МБ.
const avatarMaxSide = 1024;
const avatarMaxBytes = 5 * 1024 * 1024;

typedef AvatarPicker = Future<Uint8List?> Function();
typedef AvatarCropper = Future<Uint8List?> Function(BuildContext, Uint8List);

Future<Uint8List?> pickAvatarFile() async {
  final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png'], withData: true);
  return picked?.files.firstOrNull?.bytes;
}

Future<Uint8List?> _cropAvatar(BuildContext context, Uint8List source) =>
    showCropDialog(context, source, title: 'Кадрирование фото (1:1)');

/// Кадрирование 1:1, JPEG до [avatarMaxSide] px и подтверждение. `null` при отмене на любом шаге.
Future<Uint8List?> editAvatar(
  BuildContext context, {
  required Uint8List source,
  AvatarCropper? crop,
}) async {
  final cropped = await (crop ?? _cropAvatar)(context, source);
  if (cropped == null || !context.mounted) return null;
  Uint8List jpeg;
  try {
    jpeg = prepareCoverJpeg(cropped, maxSide: avatarMaxSide);
  } catch (e) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Фото: $e')));
    return null;
  }
  if (jpeg.length > avatarMaxBytes) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Фото после кадрирования больше 5 МБ')));
    return null;
  }
  final ok = await confirmAction(
    context,
    title: 'Установить это фото?',
    confirmLabel: 'Загрузить',
    extra: Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Center(child: ClipOval(child: Image.memory(jpeg, width: 160, height: 160, fit: BoxFit.cover))),
    ),
  );
  return ok ? jpeg : null;
}

/// Выбор файла -> кадрирование -> подтверждение -> отправка. API вызывается только после подтверждения.
/// Возвращает `true`, если аватар загружен.
Future<bool> uploadAvatarFlow(
  BuildContext context,
  ApiClient api, {
  AvatarPicker? pick,
  AvatarCropper? crop,
}) async {
  final source = await (pick ?? pickAvatarFile)();
  if (source == null || !context.mounted) return false;
  final jpeg = await editAvatar(context, source: source, crop: crop);
  if (jpeg == null || !context.mounted) return false;
  try {
    await api.uploadAvatar(jpeg);
    return true;
  } catch (e) {
    if (context.mounted) showVizeError(context, e);
    return false;
  }
}

Future<bool> deleteAvatarFlow(BuildContext context, ApiClient api) async {
  try {
    await api.deleteAvatar();
    return true;
  } catch (e) {
    if (context.mounted) showVizeError(context, e);
    return false;
  }
}

/// Bottom sheet «Загрузить фото / Удалить фото» для аватара профиля.
Future<void> showAvatarMenu(
  BuildContext context,
  ApiClient api, {
  required UserDto user,
  AvatarPicker? pick,
  AvatarCropper? crop,
}) async {
  final hasPhoto = user.avatarUrl != null;
  final action = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: context.vize.bgElevated,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Загрузить фото'),
            onTap: () => Navigator.pop(ctx, 'upload'),
          ),
          if (hasPhoto)
            ListTile(
              leading: Icon(Icons.delete_outline, color: Theme.of(ctx).colorScheme.error),
              title: Text('Удалить фото', style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  if (action == 'upload') {
    await uploadAvatarFlow(context, api, pick: pick, crop: crop);
  } else {
    await deleteAvatarFlow(context, api);
  }
}

/// Аватар пользователя, который сам следит за `api.currentUser`.
class CurrentUserAvatar extends StatelessWidget {
  const CurrentUserAvatar({super.key, required this.api, this.size = 34});
  final ApiClient api;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<UserDto?>(
      valueListenable: api.currentUser,
      builder: (_, u, _) => UserAvatar(name: u?.login ?? u?.email, avatarUrl: u?.avatarUrl, color: u?.avatarColor, size: size),
    );
  }
}
