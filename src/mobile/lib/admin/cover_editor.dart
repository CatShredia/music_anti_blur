import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crop_your_image/crop_your_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../api/api_client.dart';
import 'admin_api.dart';
import 'admin_common.dart';
import 'admin_dialogs.dart';
import 'folder_parser.dart';

/// Ограничения обложки (D6).
const coverMaxSide = 3000;
const coverMaxBytes = 5 * 1024 * 1024;
const coverJpegQuality = 90;

/// Сторона квадрата после ограничения: не больше [coverMaxSide].
int coverTargetSide(int width, int height, {int maxSide = coverMaxSide}) => math.min(math.max(width, height), maxSide);

/// Результат кропа (PNG/JPEG) -> JPEG качества 90, сторона не больше 3000 px. Бросает [FormatException] для не-картинки.
Uint8List prepareCoverJpeg(Uint8List cropped, {int maxSide = coverMaxSide}) {
  final decoded = img.decodeImage(cropped);
  if (decoded == null) {
    throw const FormatException('Не удалось прочитать изображение');
  }
  var image = decoded;
  final side = coverTargetSide(image.width, image.height, maxSide: maxSide);
  if (image.width > side || image.height > side) {
    image = img.copyResize(image, width: image.width >= image.height ? side : null, height: image.height > image.width ? side : null);
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: coverJpegQuality));
}

/// Диалог кадрирования 1:1. Возвращает обрезанные байты (как отдал кроппер) или `null` при отмене.
Future<Uint8List?> showCropDialog(BuildContext context, Uint8List source, {String title = 'Кадрирование обложки (1:1)'}) {
  return showDialog<Uint8List>(context: context, builder: (_) => _CropDialog(source: source, title: title));
}

class _CropDialog extends StatefulWidget {
  const _CropDialog({required this.source, required this.title});

  final Uint8List source;
  final String title;

  @override
  State<_CropDialog> createState() => _CropDialogState();
}

class _CropDialogState extends State<_CropDialog> {
  final _controller = CropController();
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 480,
        height: 420,
        child: Crop(
          image: widget.source,
          controller: _controller,
          aspectRatio: 1,
          baseColor: Theme.of(context).colorScheme.surface,
          maskColor: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.5),
          onCropped: (result) {
            if (!mounted) return;
            switch (result) {
              case CropSuccess(:final croppedImage):
                Navigator.pop(context, croppedImage);
              case CropFailure():
                setState(() => _busy = false);
                adminToast(context, 'Не удалось обрезать изображение');
            }
          },
        ),
      ),
      actions: [
        TextButton(autofocus: true, onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
        FilledButton(
          onPressed: _busy
              ? null
              : () {
                  setState(() => _busy = true);
                  _controller.crop();
                },
          child: const Text('Обрезать'),
        ),
      ],
    );
  }
}

/// Кадрирование и подтверждение: возвращает готовый JPEG только после «Обрезать» и «Подтвердить», иначе `null`.
/// [confirmTitle] по умолчанию «Загрузить обложку для “Альбом”?». [crop] подменяется в тестах.
Future<Uint8List?> editCover(
  BuildContext context, {
  required Uint8List source,
  required String albumTitle,
  Future<Uint8List?> Function(BuildContext, Uint8List)? crop,
  String confirmLabel = 'Загрузить',
}) async {
  final cropped = await (crop ?? showCropDialog)(context, source);
  if (cropped == null || !context.mounted) return null;
  Uint8List jpeg;
  try {
    jpeg = prepareCoverJpeg(cropped);
  } catch (e) {
    adminToast(context, 'Обложка: $e');
    return null;
  }
  if (jpeg.length > coverMaxBytes) {
    adminToast(context, 'Обложка после кадрирования больше 5 МБ');
    return null;
  }
  final ok = await confirmAction(
    context,
    title: 'Загрузить обложку для “$albumTitle”?',
    confirmLabel: confirmLabel,
    extra: Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Center(child: Image.memory(jpeg, width: 160, height: 160, fit: BoxFit.cover)),
    ),
  );
  return ok ? jpeg : null;
}

/// Выбор файла -> [editCover]. `null`: ничего не выбрано или отмена на любом шаге.
Future<Uint8List?> pickAndEditCover(BuildContext context, {required String albumTitle, String confirmLabel = 'Загрузить'}) async {
  final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png'], withData: true);
  final bytes = picked?.files.firstOrNull?.bytes;
  if (bytes == null || !context.mounted) return null;
  return editCover(context, source: bytes, albumTitle: albumTitle, confirmLabel: confirmLabel);
}

/// Для карточки импорта: подменяет обложку альбома обрезанным JPEG. Отправка уйдёт при запуске импорта.
PickedFile coverAsPickedFile(Uint8List jpeg) => PickedFile(path: 'cover.jpg', size: jpeg.length, read: () async => jpeg);

/// Экран альбома: выбор, кадрирование, подтверждение и только потом отправка.
Future<bool> uploadAlbumCover(BuildContext context, ApiClient api, {required String albumId, required String albumTitle}) async {
  final jpeg = await pickAndEditCover(context, albumTitle: albumTitle);
  if (jpeg == null || !context.mounted) return false;
  return adminGuard(
    context,
    () => api.adminUploadCover(albumId: albumId, bytes: jpeg, fileName: 'cover.jpg', contentType: 'image/jpeg'),
  );
}
