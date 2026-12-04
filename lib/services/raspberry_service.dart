import 'package:http/http.dart' as http;

class RaspberryService {
  RaspberryService._();

  static final RaspberryService instance = RaspberryService._();

  // 改成你的樹莓派或 Cloudflare Tunnel 網址，結尾不要加 /
  static const String baseUrl = 'https://example.trycloudflare.com';

  Future<bool> checkHealth() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/health'))
          .timeout(const Duration(seconds: 5));

      return response.statusCode >= 200 &&
          response.statusCode < 300;
    } catch (_) {
      return false;
    }
  }
}
