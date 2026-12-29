import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/connectivity_provider.dart';

/// Bottom navigation shell: Home, Production, Stock, Sales, More.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(isOnlineProvider).valueOrNull ?? true;

    return Scaffold(
      body: Column(
        children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
            child: online
                ? const SizedBox(width: double.infinity)
                : const _OfflineBanner(),
          ),
          Expanded(
            // The banner already covers the status bar, so the screen below
            // must not leave that space a second time.
            child: MediaQuery.removePadding(
              context: context,
              removeTop: !online,
              child: shell,
            ),
          ),
        ],
      ),
      bottomNavigationBar: _BottomBar(shell: shell),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.shell});
  final StatefulNavigationShell shell;

  static const _items = <(IconData, IconData, String)>[
    (Icons.home_outlined, Icons.home_rounded, 'Home'),
    (
    Icons.precision_manufacturing_outlined,
    Icons.precision_manufacturing,
    'Production'
    ),
    (Icons.inventory_2_outlined, Icons.inventory_2, 'Stock'),
    (Icons.point_of_sale_outlined, Icons.point_of_sale, 'Sales'),
    (Icons.grid_view_outlined, Icons.grid_view_rounded, 'More'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    Color colorFor(Set<WidgetState> states) =>
        states.contains(WidgetState.selected)
            ? scheme.primary
            : scheme.onSurfaceVariant;

    return Material(
      color: scheme.surfaceContainer,
      elevation: 8,
      shadowColor: scheme.shadow.withValues(alpha: 0.4),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: NavigationBarTheme(
        data: NavigationBarThemeData(
          height: 72,
          backgroundColor: Colors.transparent,
          indicatorColor: scheme.primaryContainer,
          iconTheme: WidgetStateProperty.resolveWith(
                (states) => IconThemeData(color: colorFor(states), size: 24),
          ),
          labelTextStyle: WidgetStateProperty.resolveWith(
                (states) => theme.textTheme.labelSmall?.copyWith(
              color: colorFor(states),
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w800
                  : FontWeight.w500,
            ),
          ),
        ),
        child: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: (i) {
            HapticFeedback.selectionClick();
            shell.goBranch(i, initialLocation: i == shell.currentIndex);
          },
          destinations: [
            for (final (icon, selected, label) in _items)
              NavigationDestination(
                icon: Icon(icon),
                selectedIcon: Icon(selected),
                label: label,
              ),
          ],
        ),
      ),
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.errorContainer,
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(18)),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.cloud_off, size: 18, color: scheme.onErrorContainer),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Showing saved data. Posting is disabled until you are online.',
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}