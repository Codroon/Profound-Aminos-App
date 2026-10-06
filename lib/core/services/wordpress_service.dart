import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'package:dio/dio.dart';
import '../error/error_handler.dart';
import './crediential_storage_service.dart';
import 'package:woo_management_app/core/utils/app_logger.dart';

/// The WordPress side of the store: product photos go to the media library
/// with the application password. Posts used to live here too; the client
/// doesn't blog, so that screen and these calls are gone.
class WordpressService {
  final Dio _dio = Dio();
  String _baseUrl = '';
  String _wpUser = '';
  String _wpPass = '';

  Future<void> _loadCredentials() async {
    final storage = CredentialStorageService();
    final creds = await storage.getCredentials();
    _baseUrl = creds['wooUrl'] ?? '';
    _wpUser = creds['wpUser'] ?? ''; // WordPress username
    _wpPass = creds['wpPass'] ?? ''; // WordPress application password
  }

  // For WordPress REST API (media upload)
  Map<String, String> _wpAuthHeader() {
    String basicAuth =
        'Basic ${base64Encode(utf8.encode('$_wpUser:$_wpPass'))}';
    return {'Authorization': basicAuth};
  }

  Future<List<String>> uploadImagesToMediaLibrary(List<File> images) async {
    await _loadCredentials();

    if (_baseUrl.isEmpty) throw Exception('WordPress URL not configured');
    if (_wpUser.isEmpty || _wpPass.isEmpty) {
      throw Exception('WordPress credentials not configured');
    }

    final List<String> imageUrls = [];

    for (final file in images) {
      try {
        if (!await file.exists()) {
          log('File does not exist: ${file.path}', name: 'WordpressService');
          continue;
        }

        final fileName = file.path.split('/').last;
        final bytes = await file.readAsBytes();

        String contentType = 'image/jpeg';
        if (fileName.toLowerCase().endsWith('.png')) {
          contentType = 'image/png';
        } else if (fileName.toLowerCase().endsWith('.gif')) {
          contentType = 'image/gif';
        } else if (fileName.toLowerCase().endsWith('.webp')) {
          contentType = 'image/webp';
        }

        log(
          'Uploading: $fileName ($contentType) ${bytes.length} bytes',
          name: 'WordpressService',
        );

        final response = await _dio.post(
          '$_baseUrl/wp-json/wp/v2/media',
          data: bytes,
          options: Options(
            headers: {
              ..._wpAuthHeader(), // ✅ WordPress auth, not WooCommerce
              'Content-Type': contentType,
              'Content-Disposition': 'attachment; filename="$fileName"',
            },
          ),
        );

        log(
          'Upload response status: ${response.statusCode}',
          name: 'WordpressService',
        );

        if (response.statusCode == 201) {
          final responseData = response.data as Map<String, dynamic>;
          final sourceUrl = responseData['source_url'] as String?;
          if (sourceUrl != null) {
            imageUrls.add(sourceUrl);
            log('Uploaded successfully: $sourceUrl', name: 'WordpressService');
          }
        }
      } on DioException catch (e) {
        log(
          'Upload DioException: ${e.response?.statusCode}',
          name: 'WordpressService',
        );
        AppLog.error('WordPress', 'upload → ${e.response?.data}');
        throw ErrorHandler.handleDioError(e);
      } catch (e) {
        log('Upload unexpected error: $e', name: 'WordpressService');
        throw ErrorHandler.handleError(e);
      }
    }

    return imageUrls;
  }
}
