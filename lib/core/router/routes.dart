class Routes {
  Routes._();

  // Entry
  static const splash = '/splash';
  static const login = '/login';
  static const verify = '/verify';
  static const setup = '/setup';

  // Bottom navigation: Home, Production, Stock, Sales, More
  static const home = '/home';
  static const production = '/production';
  static const stock = '/stock';
  static const sales = '/sales';
  static const more = '/more';

  // Full-screen pages (opened from More or from buttons)
  static const team = '/team';
  static const suppliers = '/suppliers';
  static const supplierForm = '/suppliers/form';
  static const items = '/items';
  static const itemForm = '/items/form';
  static const recipes = '/recipes';
  static const recipeForm = '/recipes/form';
  static const purchases = '/purchases';
  static const workers = '/workers';
  static const customers = '/customers';
  static const purchaseNew = '/purchases/new';
  static const purchaseDetail = '/purchases/:id';
  static const productionNew = '/production/new';
  static const productionDetail = '/production/:id';
  static const saleNew = '/sales/new';
  static const saleDetail = '/sales/:id';
  static const delivery = '/delivery';
  static const reports = '/reports';

  static String purchase(String id) => '/purchases/$id';
  static String productionRun(String id) => '/production/$id';
  static String sale(String id) => '/sales/$id';
}
