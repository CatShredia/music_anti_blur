import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../overrides/override_models.dart';
import 'admin_api.dart';
import 'folder_parser.dart';

typedef PartRange = ({int number, int offset, int length});

/// Делит файл на части multipart-загрузки (последняя может быть короче).
List<PartRange> planParts(int size, int partSize) {
  final out = <PartRange>[];
  var number = 1;
  for (var offset = 0; offset < size; offset += partSize) {
    out.add((number: number++, offset: offset, length: min(partSize, size - offset)));
  }
  return out;
}

String audioContentType(String fileName) => switch (extensionOf(fileName)) {
      'mp3' => 'audio/mpeg',
      'm4a' || 'mp4' || 'aac' => 'audio/mp4',
      'flac' => 'audio/flac',
      'wav' => 'audio/wav',
      'ogg' => 'audio/ogg',
      'opus' => 'audio/opus',
      _ => 'application/octet-stream',
    };

class UploadCancelled implements Exception {}

/// Вызовы API, нужные загрузке исходника (выделены ради тестов с фейком).
abstract class UploadApi {
  Future<InitiatePrivateUpload> initiate({
    required String trackId,
    required String fileName,
    required int sizeBytes,
    required String contentType,
    required String checksumSha256,
    CancelToken? cancelToken,
  });

  Future<List<UploadPartUrl>> partUrls(
    String trackId,
    String generationId,
    List<int> partNumbers, {
    CancelToken? cancelToken,
  });

  Future<String> putPart(String url, List<int> bytes, {CancelToken? cancelToken});

  Future<void> complete(
    String trackId,
    String generationId,
    List<({int partNumber, String eTag})> parts, {
    CancelToken? cancelToken,
  });

  Future<PrivateUploadStatus> status(String trackId, String generationId, {CancelToken? cancelToken});

  /// Без токена: отмену на сервере нужно довести до конца даже после отмены загрузки.
  Future<void> cancel(String trackId, String generationId);
}

class ApiUploadApi implements UploadApi {
  ApiUploadApi(this.api);

  final ApiClient api;

  @override
  Future<InitiatePrivateUpload> initiate({
    required String trackId,
    required String fileName,
    required int sizeBytes,
    required String contentType,
    required String checksumSha256,
    CancelToken? cancelToken,
  }) =>
      api.adminInitiateUpload(
        trackId: trackId,
        fileName: fileName,
        sizeBytes: sizeBytes,
        contentType: contentType,
        checksumSha256: checksumSha256,
        cancelToken: cancelToken,
      );

  @override
  Future<List<UploadPartUrl>> partUrls(
    String trackId,
    String generationId,
    List<int> partNumbers, {
    CancelToken? cancelToken,
  }) =>
      api.adminUploadParts(
        trackId: trackId,
        generationId: generationId,
        partNumbers: partNumbers,
        cancelToken: cancelToken,
      );

  @override
  Future<String> putPart(String url, List<int> bytes, {CancelToken? cancelToken}) =>
      api.putPresignedPart(url, bytes, cancelToken: cancelToken);

  @override
  Future<void> complete(
    String trackId,
    String generationId,
    List<({int partNumber, String eTag})> parts, {
    CancelToken? cancelToken,
  }) =>
      api.adminCompleteUpload(trackId: trackId, generationId: generationId, parts: parts, cancelToken: cancelToken);

  @override
  Future<PrivateUploadStatus> status(String trackId, String generationId, {CancelToken? cancelToken}) =>
      api.adminUploadStatus(trackId: trackId, generationId: generationId, cancelToken: cancelToken);

  @override
  Future<void> cancel(String trackId, String generationId) =>
      api.adminCancelUpload(trackId: trackId, generationId: generationId);
}

/// Загружает исходник одного трека. Интерфейс нужен, чтобы раннер импорта тестировался с фейком.
abstract class TrackUploader {
  Future<PrivateUploadStatus> upload({
    required String trackId,
    required String fileName,
    required Uint8List bytes,
    void Function(String status, double progress)? onProgress,
    CancelToken? cancelToken,
  });
}

/// Загрузка исходника трека в каталог из браузера: файл целиком в памяти (до 100 МБ), части по presigned URL.
///
/// Отмена через [CancelToken] обрывает текущие запросы (в том числе PUT частей), отменяет генерацию
/// на сервере и бросает [UploadCancelled].
class SourceUploader implements TrackUploader {
  SourceUploader(
    UploadApi api, {
    this.concurrency = 3,
    this.partRetries = 3,
    this.pollInterval = const Duration(seconds: 2),
  }) : _api = api;

  factory SourceUploader.forClient(ApiClient client, {int concurrency = 3}) =>
      SourceUploader(ApiUploadApi(client), concurrency: concurrency);

  final UploadApi _api;
  final int concurrency;
  final int partRetries;
  final Duration pollInterval;
  static const maxBytes = 104857600;

  @override
  Future<PrivateUploadStatus> upload({
    required String trackId,
    required String fileName,
    required Uint8List bytes,
    void Function(String status, double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw ApiException(400, 'file_too_large', 'File is too large.');
    }
    final token = cancelToken ?? CancelToken();
    if (token.isCancelled) {
      throw UploadCancelled();
    }
    onProgress?.call('хеш', 0);
    final checksum = sha256.convert(bytes).toString();
    InitiatePrivateUpload initiated;
    try {
      initiated = await _api.initiate(
        trackId: trackId,
        fileName: fileName,
        sizeBytes: bytes.length,
        contentType: audioContentType(fileName),
        checksumSha256: checksum,
        cancelToken: token,
      );
    } catch (e) {
      if (token.isCancelled) {
        throw UploadCancelled();
      }
      rethrow;
    }

    try {
      return await _transfer(trackId, initiated, bytes, token, onProgress);
    } catch (e) {
      // Любой сбой или отмена: не оставляем генерацию в `uploading` на сервере.
      try {
        await _api.cancel(trackId, initiated.generationId);
      } catch (_) {}
      if (token.isCancelled && e is! UploadCancelled) {
        throw UploadCancelled();
      }
      rethrow;
    }
  }

  Future<PrivateUploadStatus> _transfer(
    String trackId,
    InitiatePrivateUpload initiated,
    Uint8List bytes,
    CancelToken token,
    void Function(String status, double progress)? onProgress,
  ) async {
    final plan = planParts(bytes.length, initiated.partSizeBytes);
    final etags = <int, String>{};
    var cursor = 0;
    Object? failure;

    Future<void> worker() async {
      while (failure == null && !token.isCancelled) {
        if (cursor >= plan.length) {
          return;
        }
        final part = plan[cursor++];
        try {
          etags[part.number] = await _putPart(trackId, initiated.generationId, part, bytes, token);
          onProgress?.call('загрузка', etags.length / plan.length);
        } catch (e) {
          failure ??= e;
          return;
        }
      }
    }

    await Future.wait([for (var i = 0; i < min(concurrency, plan.length); i++) worker()]);

    if (token.isCancelled) {
      throw UploadCancelled();
    }
    if (failure != null) {
      throw failure!;
    }

    onProgress?.call('завершение', 1);
    await _api.complete(
      trackId,
      initiated.generationId,
      [for (final p in plan) (partNumber: p.number, eTag: etags[p.number]!)],
      cancelToken: token,
    );

    onProgress?.call('обработка', 1);
    while (true) {
      final status = await _api.status(trackId, initiated.generationId, cancelToken: token);
      if (status.isReady || status.isFailed) {
        return status;
      }
      if (token.isCancelled) {
        throw UploadCancelled();
      }
      // Пауза прерывается отменой, чтобы остановка срабатывала сразу.
      await Future.any<void>([
        Future<void>.delayed(pollInterval),
        token.whenCancel.then<void>((_) {}),
      ]);
      if (token.isCancelled) {
        throw UploadCancelled();
      }
    }
  }

  Future<String> _putPart(
    String trackId,
    String generationId,
    PartRange part,
    Uint8List bytes,
    CancelToken token,
  ) async {
    Object? last;
    for (var attempt = 0; attempt < partRetries; attempt++) {
      if (token.isCancelled) {
        throw UploadCancelled();
      }
      try {
        // Presigned URL короткоживущий: на повторе запрашиваем новый.
        final urls = await _api.partUrls(trackId, generationId, [part.number], cancelToken: token);
        return await _api.putPart(
          urls.first.url,
          Uint8List.sublistView(bytes, part.offset, part.offset + part.length),
          cancelToken: token,
        );
      } catch (e) {
        if (token.isCancelled) {
          throw UploadCancelled();
        }
        last = e;
        await Future<void>.delayed(Duration(milliseconds: 300 * (attempt + 1)));
      }
    }
    throw last!;
  }
}
