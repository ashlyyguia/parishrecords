import '../services/requests_repository.dart';

/// The filters on the admin and staff Requests pages. Applied in the app to
/// the requests already loaded; the date range is also sent to Firestore by
/// `RequestsRepository.listPage`.
class RequestFilter {
  const RequestFilter({
    this.query = '',
    this.status = 'all',
    this.type = 'all',
    this.from,
    this.to,
  });

  final String query;
  final String status;
  final String type;
  final DateTime? from;
  final DateTime? to;

  RequestFilter copyWith({
    String? query,
    String? status,
    String? type,
    DateTime? from,
    DateTime? to,
    bool clearFrom = false,
    bool clearTo = false,
  }) {
    return RequestFilter(
      query: query ?? this.query,
      status: status ?? this.status,
      type: type ?? this.type,
      from: clearFrom ? null : (from ?? this.from),
      to: clearTo ? null : (to ?? this.to),
    );
  }

  bool get hasDateRange => from != null || to != null;

  bool get isActive =>
      query.trim().isNotEmpty ||
      status != 'all' ||
      type != 'all' ||
      hasDateRange;

  /// `requested_at`, falling back to `created_at`, as local time.
  static DateTime? requestDate(Map<String, dynamic> request) {
    for (final key in const ['requested_at', 'created_at']) {
      final raw = (request[key] ?? '').toString().trim();
      if (raw.isEmpty) continue;
      final parsed = DateTime.tryParse(raw);
      if (parsed != null) return parsed.toLocal();
    }
    return null;
  }

  bool matches(Map<String, dynamic> request) {
    final q = query.trim().toLowerCase();
    final rawType = (request['request_type'] ?? '').toString().trim().toLowerCase();

    if (q.isNotEmpty) {
      final fields = [
        RequestsRepository.personOnCertificate(request),
        RequestsRepository.submittedByName(request),
        rawType,
        RequestsRepository.certificateTypeLabel(rawType),
      ];
      if (!fields.any((f) => f.toLowerCase().contains(q))) return false;
    }

    if (status != 'all') {
      final s = (request['status'] ?? 'pending').toString().trim().toLowerCase();
      if ((s.isEmpty ? 'pending' : s) != status) return false;
    }

    if (type != 'all') {
      final ok = type == 'death'
          ? (rawType == 'death' || rawType == 'funeral')
          : rawType == type;
      if (!ok) return false;
    }

    if (hasDateRange) {
      final d = requestDate(request);
      if (d == null) return false;
      final f = from;
      final t = to;
      if (f != null && d.isBefore(DateTime(f.year, f.month, f.day))) {
        return false;
      }
      if (t != null && !d.isBefore(DateTime(t.year, t.month, t.day + 1))) {
        return false;
      }
    }
    return true;
  }

  List<Map<String, dynamic>> apply(List<Map<String, dynamic>> requests) =>
      requests.where(matches).toList();
}
