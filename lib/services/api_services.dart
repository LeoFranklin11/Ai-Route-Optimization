import 'dart:convert';
import 'package:http/http.dart' as http;

class ApiService {
  static const String baseUrl = "http://10.0.2.2:5000";

  static Future<Map<String, dynamic>> getRoute(
    double lat,
    double lng,
  ) async {
    final response = await http.post(
      Uri.parse("$baseUrl/get-route"),
      headers: {"Content-Type": "application/json"},
      body: jsonEncode({
        "lat": lat,
        "lng": lng,
      }),
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    } else {
      throw Exception("Failed to get route: ${response.statusCode}");
    }
  }
}