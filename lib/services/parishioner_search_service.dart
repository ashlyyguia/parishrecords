import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../config/backend.dart';

/// A registered parishioner account that a donation can be linked to.
class ParishionerMatch {
  const ParishionerMatch({
    required this.id,
    required this.displayName,
    required this.email,
  });

  final String id;
  final String displayName;
  final String email;

  /// Name to show and store; falls back to the email when no name is set.
  String get label => displayName.trim().isNotEmpty ? displayName.trim() : email;
}

typedef ParishionerSearch = Future<List<ParishionerMatch>> Function(
  String query,
);

/// Finance/admin search of parishioner accounts via the backend
/// (`GET /api/finance/parishioners?q=`).
class ParishionerSearchService {
  ParishionerSearchService({
    http.Client? client,
    Future<String?> Function()? idToken,
  })  : _client = client ?? http.Client(),
        _idToken = idToken ??
            (() async => FirebaseAuth.instance.currentUser?.getIdToken());

  final http.Client _client;
  final Future<String?> Function() _idToken;

  static const int minQueryLength = 2;

  Future<List<ParishionerMatch>> search(String query) async {
    final q = query.trim();
    if (q.length < minQueryLength) return const [];

    final token = await _idToken();
    if (token == null || token.isEmpty) {
      throw Exception('Not authenticated');
    }

    final uri = Uri.parse('${BackendConfig.apiBaseUrl}/finance/parishioners')
        .replace(queryParameters: {'q': q});
    final response = await _client
        .get(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw Exception('Search failed (${response.statusCode})');
    }
    return parse(response.body);
  }

  static List<ParishionerMatch> parse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map>()
        .map((m) => ParishionerMatch(
              id: (m['id'] ?? '').toString(),
              displayName: (m['displayName'] ?? '').toString(),
              email: (m['email'] ?? '').toString(),
            ))
        .where((m) => m.id.isNotEmpty)
        .toList();
  }
}
