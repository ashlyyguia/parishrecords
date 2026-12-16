import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../widgets/notification_bell.dart';
import '../../widgets/shell_top_bar.dart';

class FinanceShell extends ConsumerWidget {
  final Widget child;
  const FinanceShell({super.key, required this.child});

  static const _items = [
    _NavItem(
      'Dashboard',
      Icons.account_balance_wallet_outlined,
      '/finance/dashboard',
    ),
    _NavItem(
      'Donations',
      Icons.volunteer_activism_outlined,
      '/finance/donations',
    ),
    _NavItem('Cert. Fees', Icons.description_outlined, '/finance/certificate-fees'),
    _NavItem('Reports', Icons.summarize_outlined, '/finance/reports'),
    _NavItem('Profile', Icons.person_outline, '/finance/profile'),
  ];

  static int _indexFromLocation(String location) {
    if (location.startsWith('/finance/notifications')) return -1;
    for (int i = 0; i < _items.length; i++) {
      if (location.startsWith(_items[i].route)) return i;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = GoRouterState.of(context).uri.toString();
    final idx = _indexFromLocation(location);
    final title = idx >= 0 ? _items[idx].label : 'Notifications';
    final width = MediaQuery.of(context).size.width;
    final isWide = width >= 1024;

    void goSafe(String route) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) context.go(route);
      });
    }

    Widget wrapContent(Widget child) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final pad = w < 480 ? 12.0 : (w < 768 ? 14.0 : 16.0);
          final content = Padding(padding: EdgeInsets.all(pad), child: child);

          if (w >= 1400) {
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: content,
              ),
            );
          }

          return content;
        },
      );
    }

  Widget navList({required void Function() onNavigate}) {
      return ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: _items.length,
        itemBuilder: (context, i) {
          final item = _items[i];
          final selected = i == idx;
          return ListTile(
            selected: selected,
            leading: Icon(item.icon),
            title: Text(item.label),
            onTap: () {
              onNavigate();
              goSafe(item.route);
            },
          );
        },
      );
    }

    if (isWide) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              SizedBox(
                width: width >= 1280 ? 270 : 240,
                child: _Sidebar(
                  selectedIndex: idx,
                  onSelect: (i) => goSafe(_items[i].route),
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  children: [
                    ShellTopBar(title: title),
                    Expanded(child: wrapContent(child)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: const [NotificationBell(), SizedBox(width: 8)],
        leading: Builder(
          builder: (context) => IconButton(
            icon: const Icon(Icons.menu),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.account_balance_outlined,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Finance',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: navList(
                  onNavigate: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
      body: wrapContent(child),
    );
  }
}

class _Sidebar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  const _Sidebar({
    required this.selectedIndex,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Material(
      color: colorScheme.surface,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  Icon(
                    Icons.account_balance_outlined,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Finance',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: FinanceShell._items.length,
                itemBuilder: (context, i) {
                  final item = FinanceShell._items[i];
                  final selected = i == selectedIndex;
                  return ListTile(
                    selected: selected,
                    leading: Icon(item.icon),
                    title: Text(item.label),
                    onTap: () => onSelect(i),
                  );
                },
              ),
            ),
            const Divider(height: 1),
          ],
        ),
      ),
    );
  }
}

class _NavItem {
  final String label;
  final IconData icon;
  final String route;
  const _NavItem(this.label, this.icon, this.route);
}
