import 'dart:convert';
import 'package:http/http.dart' as http;

import 'crediential_storage_service.dart';

class ApiService {
  final Map<String, String> creds;

  ApiService(this.creds);

  String _basicAuth(String user, String pass) {
    final str = '$user:$pass';
    return 'Basic ${base64Encode(utf8.encode(str))}';
  }

  Future<bool> testWooCommerce() async {
    final url = '${creds['wooUrl']}/wp-json/wc/v3/orders';
    try {
      final res = await http.get(
        Uri.parse(url),
        headers: {
          'Authorization': _basicAuth(creds['wooKey']!, creds['wooSecret']!),
        },
      );
      print('[WooCommerce] Status: ${res.statusCode}, Body: ${res.body}');
      if (res.statusCode != 200) {
        print('[WooCommerce] Credential issue: Key/Secret/URL may be invalid.');
      }
      return res.statusCode == 200;
    } catch (e) {
      print('[WooCommerce] Exception: ${e.toString()}');
      return false;
    }
  }

  Future<bool> testWordPress() async {
    if ((creds['wpUser']?.isEmpty ?? true) ||
        (creds['wpPass']?.isEmpty ?? true)) {
      print(
        '[WordPress] Skipping test: Username or App Password not provided.',
      );
      return true;
    }
    final url = '${creds['wooUrl']}/wp-json/wp/v2/users/me';
    try {
      final res = await http.get(
        Uri.parse(url),
        headers: {
          'Authorization': _basicAuth(creds['wpUser']!, creds['wpPass']!),
        },
      );
      print('[WordPress] Status: ${res.statusCode}, Body: ${res.body}');
      if (res.statusCode != 200) {
        print(
          '[WordPress] Credential issue: Username/App Password/URL may be invalid.',
        );
      }
      return res.statusCode == 200;
    } catch (e) {
      print('[WordPress] Exception: ${e.toString()}');
      return false;
    }
  }

  Future<bool> testGorgias() async {
    if ((creds['gorgiasToken']?.isEmpty ?? true) ||
        (creds['gorgiasSub']?.isEmpty ?? true) ||
        (creds['gorgiasUserName']?.isEmpty ?? true)) {
      print('[Gorgias] Skipping test: Token, Subdomain, or Username not provided.');
      return true;
    }
    final url = 'https://${creds['gorgiasSub']}.gorgias.com/api/tickets';
    try {
      // Gorgias uses Basic Authentication: base64encode(USERNAME:API_KEY)
      final username = creds['gorgiasUserName'] ?? '';
      final apiKey = creds['gorgiasToken'] ?? '';
      final credentials = base64Encode(utf8.encode('$username:$apiKey'));
      
      final res = await http.get(
        Uri.parse(url),
        headers: {
          'Authorization': 'Basic $credentials',
          'Accept': 'application/json',
        },
      );
      print('[Gorgias] Status: ${res.statusCode}, Body: ${res.body}');
      if (res.statusCode != 200) {
        print('[Gorgias] Credential issue: Username/Token/Subdomain may be invalid.');
      }
      return res.statusCode == 200;
    } catch (e) {
      print('[Gorgias] Exception: ${e.toString()}');
      return false;
    }
  }

  // Gorgias API request method with automatic token refresh
  Future<Map<String, dynamic>> makeGorgiasRequest({
    required String endpoint,
    required String method,
    Map<String, String>? queryParams,
    Map<String, dynamic>? body,
    bool isRetry = false,
  }) async {
    // Validate required credentials
    final token = creds['gorgiasToken'];
    final subdomain = creds['gorgiasSub'];
    final username = creds['gorgiasUserName'];
    
    if (token?.isEmpty ?? true) {
      return {
        'success': false,
        'message': 'Gorgias API token is missing. Please configure your Gorgias credentials.',
        'data': null,
      };
    }
    
    if (subdomain?.isEmpty ?? true) {
      return {
        'success': false,
        'message': 'Gorgias subdomain is missing. Please configure your Gorgias credentials.',
        'data': null,
      };
    }
    
    if (username?.isEmpty ?? true) {
      return {
        'success': false,
        'message': 'Gorgias username is missing. Please configure your Gorgias credentials.',
        'data': null,
      };
    }

    try {
      // Build URL
      var url = 'https://${creds['gorgiasSub']}.gorgias.com/api$endpoint';

      // Add query parameters
      if (queryParams != null && queryParams.isNotEmpty) {
        final queryString = queryParams.entries
            .map(
              (e) =>
                  '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}',
            )
            .join('&');
        url += '?$queryString';
      }

      // Prepare headers - Gorgias uses Basic Authentication
      // Format: Authorization: Basic base64encode(USERNAME:API_KEY)
      final username = creds['gorgiasUserName'] ?? '';
      final apiKey = creds['gorgiasToken'] ?? '';
      print('[GorgiasAPI] Username: $username');
      print('[GorgiasAPI] Token: $apiKey');
      print('[GorgiasAPI] Token length: ${apiKey.length}');
      final credentials = base64Encode(utf8.encode('$username:$apiKey'));
      print('[GorgiasAPI] Base64 credentials: $credentials');
      
      final headers = {
        'Authorization': 'Basic $credentials',
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      };

      // Debug logging
      print('[GorgiasAPI] Making request to: $url');
      print('[GorgiasAPI] Headers: $headers');
      print('[GorgiasAPI] Method: ${method.toUpperCase()}');
      
      // Make request
      http.Response response;
      switch (method.toUpperCase()) {
        case 'GET':
          response = await http.get(Uri.parse(url), headers: headers);
          break;
        case 'POST':
          response = await http.post(
            Uri.parse(url),
            headers: headers,
            body: body != null ? json.encode(body) : null,
          );
          break;
        case 'PUT':
          response = await http.put(
            Uri.parse(url),
            headers: headers,
            body: body != null ? json.encode(body) : null,
          );
          break;
        case 'DELETE':
          response = await http.delete(Uri.parse(url), headers: headers);
          break;
        default:
          return {
            'success': false,
            'message': 'Unsupported HTTP method: $method',
            'data': null,
          };
      }

      // Debug response
      print('[GorgiasAPI] Response status: ${response.statusCode}');
      print('[GorgiasAPI] Response body: ${response.body}');
      
      // Parse response
      Map<String, dynamic> responseData;
      try {
        responseData = json.decode(response.body);
      } catch (e) {
        responseData = {'message': response.body};
      }

      // Check status code
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return {
          'success': true,
          'message': 'Request successful',
          'data': responseData,
          'statusCode': response.statusCode,
        };
      } else if (response.statusCode == 401 && !isRetry) {
        // Token expired or invalid, try to refresh credentials
        print('[Gorgias] 401 error detected, attempting to refresh credentials...');
        
        try {
          // Reload credentials from storage
          final credentialStorage = CredentialStorageService();
          final freshCredentials = await credentialStorage.getCredentials();
          
          // Update current credentials
          freshCredentials.forEach((key, value) {
            if (value != null && value.isNotEmpty) {
              creds[key] = value;
            }
          });
          
          print('[Gorgias] Credentials refreshed, retrying request...');
          
          // Retry the request once with fresh credentials
          return await makeGorgiasRequest(
            endpoint: endpoint,
            method: method,
            queryParams: queryParams,
            body: body,
            isRetry: true,
          );
        } catch (refreshError) {
          print('[Gorgias] Failed to refresh credentials: $refreshError');
          return {
            'success': false,
            'message': 'Authentication failed. Please check your Gorgias token and try logging in again.',
            'data': responseData,
            'statusCode': response.statusCode,
          };
        }
      } else {
        return {
          'success': false,
          'message':
              responseData['message'] ??
              'Request failed with status ${response.statusCode}',
          'data': responseData,
          'statusCode': response.statusCode,
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Network error: ${e.toString()}',
        'data': null,
      };
    }
  }
}
