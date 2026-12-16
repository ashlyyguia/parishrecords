import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/notification.dart';
import '../services/notifications_repository.dart';
import 'auth_provider.dart';

/// Provides a singleton instance of [NotificationsRepository].
final notificationsRepositoryProvider = Provider<NotificationsRepository>((
  ref,
) {
  return NotificationsRepository();
});

/// Loads the latest notifications from the backend.
///
/// UI code can use this with `ref.watch(notificationsProvider)` and
/// handle `AsyncValue<List<LocalNotification>>` states.
final notificationsProvider = FutureProvider<List<LocalNotification>>((
  ref,
) async {
  final auth = ref.watch(authProvider);
  if (!auth.initialized || auth.user == null) return [];
  final repo = ref.watch(notificationsRepositoryProvider);
  return repo.listStrict(roleHint: auth.user!.role);
});

/// Derived provider that exposes the unread notifications count
/// based on the latest data from [notificationsProvider].
final unreadNotificationsCountProvider = FutureProvider<int>((ref) async {
  final list = await ref.watch(notificationsProvider.future);
  return list.where((n) => !n.read && !n.archived).length;
});

/// Refreshes [notificationsProvider] every 10 seconds while something that
/// shows the bell badge is on screen. Because the shells (always visible)
/// watch the badge, the inbox list is already loaded and kept fresh by the
/// time the user opens the notifications page, so it renders immediately.
final _notificationsAutoRefreshProvider = Provider.autoDispose<void>((ref) {
  final timer = Timer.periodic(
    const Duration(seconds: 10),
    (_) => ref.invalidate(notificationsProvider),
  );
  ref.onDispose(timer.cancel);
});

/// Unread count for the bell badge, derived from the same list the
/// notifications page shows. It used to run its own separate fetch every
/// 5 seconds, which doubled the Firestore reads and meant opening the page
/// always started a fresh, slow load.
///
/// While a refresh is in flight the previous count is kept, so the badge
/// doesn't flicker.
final unreadNotificationsCountStreamProvider =
    Provider.autoDispose<AsyncValue<int>>((ref) {
      ref.watch(_notificationsAutoRefreshProvider);
      return ref
          .watch(notificationsProvider)
          .whenData((list) => list.where((n) => !n.read && !n.archived).length);
    });

/// Role of the signed-in user (null when signed out). Widgets that only need
/// the role watch this instead of [authProvider], so tests can override it
/// without starting Firebase Auth.
final currentUserRoleProvider = Provider<String?>((ref) {
  return ref.watch(authProvider).user?.role;
});
