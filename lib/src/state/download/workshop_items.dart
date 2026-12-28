import 'dart:convert' show JsonEncoder, json;
import 'dart:io' show File;
import 'dart:isolate' show Isolate;
import 'dart:typed_data' show Uint8List;

import 'package:bson/bson.dart' show BsonBinary, BsonCodec;
import 'package:dio/dio.dart' show Headers, Options, ResponseType;
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter/foundation.dart' show protected;
import 'package:image/image.dart' as img;
import 'package:tts_mod_vault/src/state/download/download_client.dart'
    show DownloadClient;
import 'package:tts_mod_vault/src/state/download/http_client.dart'
    show describeRequestError;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart' show ModTypeEnum;
import 'package:tts_mod_vault/src/state/provider.dart'
    show logProvider, modsProvider;
import 'package:tts_mod_vault/src/utils.dart' show getPublishedFileDetailsUrl;
import 'package:tts_mod_vault/src/utils/safe_file_writer.dart'
    show replaceFileSafely, writeBytesSafely;

final _workshopId = RegExp(r'^\d+$');

/// Downloads items of the Steam Workshop.
mixin WorkshopItems on DownloadClient {
  // MARK: Workshop details
  @protected
  Future<dynamic> fetchFileDetails(String modId) async {
    final response = await dio.post<String>(
      getPublishedFileDetailsUrl,
      data: {
        'itemcount': '1',
        'publishedfileids[0]': modId,
      },
      cancelToken: actionCancelToken,
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.plain,
      ),
    );
    return json.decode(response.data!)['response']['publishedfiledetails'][0];
  }

  Future<Uint8List> _fetchBytes(String url) async {
    final response = await dio.get<List<int>>(
      url,
      cancelToken: actionCancelToken,
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data!);
  }

  // MARK: DL MOD
  @protected
  Future<String> downloadSingleMod({
    required String modId,
    required String targetDirectory,
    required int currentIndex,
    required int totalCount,
    Map<String, dynamic>? fileDetails,
  }) async {
    // The ID becomes a file name
    if (!_workshopId.hasMatch(modId)) {
      return '"$modId" is not the ID of a Workshop item';
    }

    final baseProgress = currentIndex / totalCount;
    final segmentSize = 1.0 / totalCount;

    // Update progress: 25% - fetching mod info
    state = state.copyWith(progress: baseProgress + (segmentSize * 0.25));

    // If fileDetails not provided, fetch from API
    final Map<String, dynamic> details =
        fileDetails ?? await fetchFileDetails(modId);

    final consumerAppId = details['consumer_app_id'];
    if (consumerAppId != 286160) {
      return 'Consumer app ID does not match. Expected: 286160, Got: $consumerAppId';
    }

    final fileUrl = details['file_url'];
    final previewUrl = details['preview_url'];
    final timeUpdated = details['time_updated'] as int;
    final title = details['title'] as String?;

    // Update progress: 50% - downloading BSON
    state = state.copyWith(progress: baseProgress + (segmentSize * 0.5));

    final bsonResult = await _downloadAndConvertBson(
      fileUrl: fileUrl,
      modId: modId,
      targetDirectory: targetDirectory,
      timeUpdated: timeUpdated,
      title: title,
    );

    if (!bsonResult.startsWith('Mod saved to:')) {
      return bsonResult;
    }

    // Update progress: 75% - downloading image
    state = state.copyWith(progress: baseProgress + (segmentSize * 0.75));

    await _downloadAndResizeImage(
      imageUrl: previewUrl,
      modId: modId,
      targetDirectory: targetDirectory,
    );

    // Add the newly downloaded mod to state
    final jsonFilePath = '$targetDirectory/$modId.json';
    await ref.read(modsProvider.notifier).addSingleMod(
          jsonFilePath,
          ModTypeEnum.mod,
        );

    return bsonResult;
  }

  // MARK: DL BSON
  Future<String> _downloadAndConvertBson({
    required dynamic fileUrl,
    required String modId,
    required String targetDirectory,
    required int timeUpdated,
    String? title,
  }) async {
    try {
      if (fileUrl is! String) {
        return "Invalid url: $fileUrl";
      }

      // Deserialise BSON and encode to JSON in a background isolate so the
      // main thread stays responsive. Only primitive/sendable values cross
      // the isolate boundary (Uint8List, String, int).
      final bytes = await _fetchBytes(fileUrl);
      final titleSnapshot = title;
      final timeUpdatedSnapshot = timeUpdated;

      final jsonString = await Isolate.run(() {
        final bsonBinary = BsonBinary.from(bytes);
        final decodedData = BsonCodec.deserialize(bsonBinary);
        decodedData.removeWhere((key, value) => value is BsonBinary);

        if (titleSnapshot != null && titleSnapshot.isNotEmpty) {
          decodedData['SaveName'] = titleSnapshot;
        }

        if (decodedData.containsKey('EpochTime')) {
          decodedData['EpochTime'] = timeUpdatedSnapshot;
        } else {
          final reorderedData = <String, dynamic>{};
          final entries = decodedData.entries.toList();
          if (entries.isNotEmpty) {
            reorderedData[entries.first.key] = entries.first.value;
          }
          reorderedData['EpochTime'] = timeUpdatedSnapshot;
          for (int i = 1; i < entries.length; i++) {
            reorderedData[entries[i].key] = entries[i].value;
          }
          decodedData.clear();
          decodedData.addAll(reorderedData);
        }

        return JsonEncoder.withIndent('  ', (object) {
          if (object is Int64) return object.toString();
          if (object is double && object.isInfinite) return 'Infinity';
          return object;
        }).convert(decodedData);
      });

      if (actionCancelToken.isCancelled) return 'Cancelled by user';

      final filePath = '$targetDirectory/$modId.json';
      final file = File(filePath);

      await replaceFileSafely(file, jsonString);
      return 'Mod saved to: $filePath';
    } catch (e) {
      if (actionCancelToken.isCancelled) return 'Cancelled by user';
      return 'Error for mod json file: ${describeRequestError(e)}';
    }
  }

  // MARK: DL Image
  Future<void> _downloadAndResizeImage({
    required dynamic imageUrl,
    required String modId,
    required String targetDirectory,
  }) async {
    if (imageUrl is! String) {
      return;
    }

    try {
      // Decode, crop-resize to 256×256, and re-encode entirely off the main
      // isolate. Only the raw bytes cross the isolate boundary.
      final bytes = await _fetchBytes(imageUrl);
      final pngBytes = await Isolate.run(() {
        final original = img.decodeImage(bytes);
        if (original == null) throw Exception('Failed to decode image');
        final resized = img.copyResizeCropSquare(
          original,
          size: 256,
          interpolation: img.Interpolation.cubic,
        );
        return img.encodePng(resized, level: 0);
      });

      final finalPath = '$targetDirectory/$modId.png';
      await writeBytesSafely(File(finalPath), pngBytes);
    } catch (e) {
      ref
          .read(logProvider.notifier)
          .addWarning('The preview image of mod $modId could not be stored: '
              '${describeRequestError(e)}');
    }
  }
}
