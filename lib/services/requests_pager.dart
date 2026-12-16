import 'package:flutter/foundation.dart';

import 'requests_repository.dart';

typedef RequestsPageFetcher = Future<RequestsPage> Function({
  DateTime? from,
  DateTime? to,
  Object? cursor,
});

/// Paged request rows for the admin and staff Requests pages. A load that a
/// newer load has replaced is ignored when it finishes.
class RequestsPager extends ChangeNotifier {
  RequestsPager(this._fetch);

  final RequestsPageFetcher _fetch;

  List<Map<String, dynamic>> _rows = const [];
  Object? _cursor;
  bool _hasMore = false;
  bool _loading = false;
  bool _loadingMore = false;
  Object? _error;
  DateTime? _from;
  DateTime? _to;
  int _generation = 0;
  bool _disposed = false;

  List<Map<String, dynamic>> get rows => _rows;
  bool get hasMore => _hasMore;
  bool get loading => _loading;
  bool get loadingMore => _loadingMore;
  Object? get error => _error;

  Future<void> setRange(DateTime? from, DateTime? to) {
    _from = from;
    _to = to;
    _rows = const [];
    _cursor = null;
    _hasMore = false;
    return refresh();
  }

  Future<void> refresh() async {
    final gen = ++_generation;
    _loading = true;
    _loadingMore = false;
    _error = null;
    _notify();
    try {
      final page = await _fetch(from: _from, to: _to, cursor: null);
      if (gen != _generation) return;
      _rows = page.rows;
      _cursor = page.cursor;
      _hasMore = page.hasMore;
    } catch (e) {
      if (gen != _generation) return;
      _rows = const [];
      _cursor = null;
      _hasMore = false;
      _error = e;
    }
    _loading = false;
    _notify();
  }

  /// Returns false when the fetch failed; rows already shown are kept.
  Future<bool> loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return true;
    final gen = _generation;
    _loadingMore = true;
    _notify();
    try {
      final page = await _fetch(from: _from, to: _to, cursor: _cursor);
      if (gen != _generation) return true;
      _rows = [..._rows, ...page.rows];
      _cursor = page.cursor;
      _hasMore = page.hasMore;
      return true;
    } catch (_) {
      return gen != _generation;
    } finally {
      if (gen == _generation) {
        _loadingMore = false;
        _notify();
      }
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
