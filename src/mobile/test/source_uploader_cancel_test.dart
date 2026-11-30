import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_anti_blur/admin/source_uploader.dart';
import 'package:music_anti_blur/overrides/override_models.dart';

class _Api implements UploadApi {
  _Api({this.hangOnPut = false});

  final bool hangOnPut;
  final cancelled = <String>[];
  var statusCalls = 0;
  var putCancelObserved = false;

  @override
  Future<InitiatePrivateUpload> initiate({
    required String trackId,
    required String fileName,
    required int sizeBytes,
    required String contentType,
    required String checksumSha256,
    CancelToken? cancelToken,
  }) async =>
      InitiatePrivateUpload(generationId: 'gen', partSizeBytes: 4, partCount: 2, expiresAt: DateTime(2100));

  @override
  Future<List<UploadPartUrl>> partUrls(
    String trackId,
    String generationId,
    List<int> partNumbers, {
    CancelToken? cancelToken,
  }) async =>
      [UploadPartUrl(partNumber: partNumbers.first, url: 'u', expiresAt: DateTime(2100))];

  @override
  Future<String> putPart(String url, List<int> bytes, {CancelToken? cancelToken}) async {
    if (hangOnPut) {
      await cancelToken!.whenCancel;
      putCancelObserved = true;
      throw DioException.requestCancelled(requestOptions: RequestOptions(), reason: 'x');
    }
    return 'etag';
  }

  @override
  Future<void> complete(
    String trackId,
    String generationId,
    List<({int partNumber, String eTag})> parts, {
    CancelToken? cancelToken,
  }) async {}

  @override
  Future<PrivateUploadStatus> status(String trackId, String generationId, {CancelToken? cancelToken}) async {
    statusCalls++;
    return PrivateUploadStatus(generationId: generationId, status: 'processing', isActive: true);
  }

  @override
  Future<void> cancel(String trackId, String generationId) async => cancelled.add(generationId);
}

void main() {
  test('cancel during part PUT aborts the request and cancels the generation', () async {
    final api = _Api(hangOnPut: true);
    final token = CancelToken();
    final uploader = SourceUploader(api, partRetries: 1);
    final future = uploader.upload(trackId: 't', fileName: 'a.mp3', bytes: Uint8List(8), cancelToken: token);
    final expectation = expectLater(future, throwsA(isA<UploadCancelled>()));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    token.cancel();
    await expectation;
    expect(api.putCancelObserved, isTrue);
    expect(api.cancelled, ['gen']);
  });

  test('cancel during processing stops polling at once and cancels the generation', () async {
    final api = _Api();
    final token = CancelToken();
    final uploader = SourceUploader(api, pollInterval: const Duration(seconds: 30));
    final future = uploader.upload(trackId: 't', fileName: 'a.mp3', bytes: Uint8List(8), cancelToken: token);
    final expectation = expectLater(future, throwsA(isA<UploadCancelled>()));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(api.statusCalls, 1);
    token.cancel();
    await expectation.timeout(const Duration(seconds: 2));
    expect(api.cancelled, ['gen']);
  });
}
