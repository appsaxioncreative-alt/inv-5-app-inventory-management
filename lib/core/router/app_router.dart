import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/data/auth_repository.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/verify_email_screen.dart';
import '../../features/business/data/business_repository.dart';
import '../../features/business/presentation/business_setup_screen.dart';
import '../../features/customers/presentation/customers_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/items/domain/item.dart';
import '../../features/items/presentation/item_form_screen.dart';
import '../../features/items/presentation/items_screen.dart';
import '../../features/more/more_screen.dart';
import '../../features/production/presentation/production_detail_screen.dart';
import '../../features/production/presentation/production_form_screen.dart';
import '../../features/production/presentation/productions_screen.dart';
import '../../features/purchases/domain/purchase.dart';
import '../../features/purchases/presentation/purchase_detail_screen.dart';
import '../../features/purchases/presentation/purchase_form_screen.dart';
import '../../features/purchases/presentation/purchases_screen.dart';
import '../../features/recipes/domain/recipe.dart';
import '../../features/recipes/presentation/recipe_form_screen.dart';
import '../../features/recipes/presentation/recipes_screen.dart';
import '../../features/reports/reports_screen.dart';
import '../../features/sales/domain/sale.dart';
import '../../features/sales/presentation/sale_detail_screen.dart';
import '../../features/sales/presentation/sale_form_screen.dart';
import '../../features/sales/presentation/sales_screen.dart';
import '../../features/shell/presentation/app_shell.dart';
import '../../features/staff/presentation/staff_list_screen.dart';
import '../../features/stock/presentation/stock_screen.dart';
import '../../features/suppliers/domain/supplier.dart';
import '../../features/suppliers/presentation/supplier_form_screen.dart';
import '../../features/suppliers/presentation/suppliers_screen.dart';
import '../../features/team/presentation/team_screen.dart';
import '../config/app_config.dart';
import 'routes.dart';

/// Re-runs the router redirect whenever auth or the active business changes.
class _RouterRefresh extends ChangeNotifier {
  _RouterRefresh(this._ref) {
    _ref.listen(authStateProvider, (_, __) => notifyListeners());
    _ref.listen(activeBusinessIdProvider, (_, __) => notifyListeners());
  }
  final Ref _ref;

  static const _entryScreens = {
    Routes.login,
    Routes.verify,
    Routes.setup,
    Routes.splash,
  };

  String? redirect(BuildContext context, GoRouterState state) {
    final loc = state.matchedLocation;
    final auth = _ref.read(authStateProvider);

    if (auth.isLoading) return loc == Routes.splash ? null : Routes.splash;

    final user = auth.valueOrNull;
    if (user == null) return loc == Routes.login ? null : Routes.login;

    // Optional gate, see core/config/app_config.dart.
    if (requireEmailVerification && !user.emailVerified) {
      return loc == Routes.verify ? null : Routes.verify;
    }

    final business = _ref.read(activeBusinessIdProvider);
    if (business.isLoading) return loc == Routes.splash ? null : Routes.splash;

    final businessId = business.valueOrNull;
    if (businessId == null) return loc == Routes.setup ? null : Routes.setup;

    // Signed in with a business: keep them out of the entry screens.
    if (_entryScreens.contains(loc)) return Routes.home;
    return null;
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _RouterRefresh(ref);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: Routes.splash,
    refreshListenable: refresh,
    redirect: refresh.redirect,
    routes: [
      GoRoute(
        path: Routes.splash,
        builder: (_, __) =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
      GoRoute(path: Routes.login, builder: (_, __) => const LoginScreen()),
      GoRoute(path: Routes.verify, builder: (_, __) => const VerifyEmailScreen()),
      GoRoute(path: Routes.setup, builder: (_, __) => const BusinessSetupScreen()),

      // ---- Full-screen pages (no bottom bar) ----
      GoRoute(path: Routes.team, builder: (_, __) => const TeamScreen()),
      GoRoute(path: Routes.reports, builder: (_, __) => const ReportsScreen()),
      GoRoute(path: Routes.suppliers, builder: (_, __) => const SuppliersScreen()),
      GoRoute(
        path: Routes.supplierForm,
        builder: (_, state) => SupplierFormScreen(supplier: state.extra as Supplier?),
      ),
      GoRoute(path: Routes.items, builder: (_, __) => const ItemsScreen()),
      GoRoute(
        path: Routes.itemForm,
        builder: (_, state) => ItemFormScreen(item: state.extra as Item?),
      ),
      GoRoute(path: Routes.recipes, builder: (_, __) => const RecipesScreen()),
      GoRoute(path: Routes.workers, builder: (_, __) => const StaffListScreen()),
      GoRoute(path: Routes.customers, builder: (_, __) => const CustomersScreen()),
      GoRoute(
        path: Routes.recipeForm,
        builder: (_, state) => RecipeFormScreen(recipe: state.extra as Recipe?),
      ),
      GoRoute(path: Routes.purchases, builder: (_, __) => const PurchasesScreen()),
      // 'new' must be declared before ':id' so it is not read as an id.
      GoRoute(
        path: Routes.purchaseNew,
        builder: (_, state) => PurchaseFormScreen(draft: state.extra as Purchase?),
      ),
      GoRoute(
        path: Routes.purchaseDetail,
        builder: (_, state) =>
            PurchaseDetailScreen(purchaseId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.productionNew,
        builder: (_, __) => const ProductionFormScreen(),
      ),
      GoRoute(
        path: Routes.productionDetail,
        builder: (_, state) =>
            ProductionDetailScreen(productionId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.saleNew,
        builder: (_, state) => SaleFormScreen(
          channel: (state.extra as String?) ?? SaleChannel.sale,
        ),
      ),
      GoRoute(
        path: Routes.saleDetail,
        builder: (_, state) => SaleDetailScreen(saleId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.delivery,
        builder: (_, __) => const SalesScreen(channel: SaleChannel.delivery),
      ),

      // ---- Bottom navigation ----
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: Routes.home, builder: (_, __) => const HomeScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
                path: Routes.production,
                builder: (_, __) => const ProductionsScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: Routes.stock, builder: (_, __) => const StockScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: Routes.sales, builder: (_, __) => const SalesScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: Routes.more, builder: (_, __) => const MoreScreen()),
          ]),
        ],
      ),
    ],
  );
});
