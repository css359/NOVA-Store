import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'api.dart';
import 'widgets.dart';
import 'screens/catalog.dart';
import 'screens/customer.dart';
import 'screens/admin.dart';

/// Starts the web app; no inputs or return. Path URLs match the assignment and
/// Express serves index.html when a browser directly opens or refreshes a route.
void main() {
  usePathUrlStrategy();
  runApp(const NovaApp());
}

/// Owns theme and path routing; no external state framework is needed because
/// pages own local forms/futures and Api owns the currently restored safe identity.
class NovaApp extends StatelessWidget {
  const NovaApp({super.key});

  /// Builds this widget from its context and current page state.
  /// Receives BuildContext and returns the visible widget tree; shared layout,
  /// validation, loading and action groups support the responsive store requirements.
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'NOVA Store',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: 'NovaSans',
      brightness: Brightness.dark,
      scaffoldBackgroundColor: navy,
      colorScheme: ColorScheme.fromSeed(
        seedColor: cyan,
        brightness: Brightness.dark,
        primary: cyan,
        surface: panel,
      ),
      cardTheme: const CardThemeData(color: panel, margin: EdgeInsets.zero, elevation: 0),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: panel,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        ),
      ),
    ),
    onGenerateRoute: (settings) => MaterialPageRoute(
      settings: settings,
      builder: (_) => SessionPage(route: settings.name ?? '/'),
    ),
  );
}

/// Receives the browser path and restores authentication before resolving pages.
/// Backend checks independently enforce ownership and roles on every protected API.
class SessionPage extends StatefulWidget {
  final String route;
  const SessionPage({super.key, required this.route});

  /// Creates this page's local state object when Flutter mounts the widget.
  /// Receives no arguments; returns State. Local ownership keeps forms and loading
  /// state isolated while supporting the required interactive page lifecycle.
  @override
  State<SessionPage> createState() => _SessionPageState();
}

class _SessionPageState extends State<SessionPage> {
  late final Future<void> ready = Api.restore();

  /// Builds this widget from its context and current page state.
  /// Receives BuildContext and returns the visible widget tree; shared layout,
  /// validation, loading and action groups support the responsive store requirements.
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Load(
      future: ready,
      builder: (_) {
        final uri = Uri.parse(widget.route);
        final path = uri.path;
        final protected = [
          '/cart',
          '/checkout',
          '/account',
          '/orders',
          '/wishlist',
          '/admin',
          '/order-success',
        ].any((prefix) => path == prefix || path.startsWith('$prefix/'));
        if (protected && Api.user == null)
          return const AuthPage(
            register: false,
            notice: 'Please log in to access your account, cart and checkout.',
          );
        if (path == '/login' || path == '/register')
          return AuthPage(register: path == '/register', notice: uri.queryParameters['message']);
        if (path == '/admin')
          return Api.user?['role'] == 'admin'
              ? const AdminPage()
              : const Frame(
                  title: 'Access restricted',
                  child: Text('Administrator access is required.'),
                );
        if (path == '/account') return const AccountPage();
        if (path == '/cart' || path == '/checkout') return CartPage(checkout: path == '/checkout');
        if (path == '/orders' || path.startsWith('/orders/') || path == '/order-success')
          return OrdersPage(
            id: path.startsWith('/orders/') ? path.split('/').last : uri.queryParameters['id'],
            success: path == '/order-success',
          );
        if (path.startsWith('/product/')) return ProductPage(id: path.split('/').last);
        if (path == '/' ||
            path == '/search' ||
            path == '/wishlist' ||
            path.startsWith('/category/'))
          return CatalogPage(uri: uri);
        if (path == '/faq')
          return const Frame(
            title: 'A little clarity.',
            subtitle: 'NOVA Store / frequently asked questions',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  title: Text('How do I pay?'),
                  subtitle: Text(
                    'Orders use a Cash on Delivery simulation. No card details or online payments are collected.',
                  ),
                ),
                ListTile(
                  title: Text('Where are orders shipped?'),
                  subtitle: Text(
                    'This university demonstration stores your shipping address but does not arrange real delivery.',
                  ),
                ),
                ListTile(
                  title: Text('How do coupons work?'),
                  subtitle: Text(
                    'NOVA10 gives 10% off eligible carts of 100 SAR or more. SAVE50 gives 50 SAR off carts of 300 SAR or more, subject to availability and usage limits.',
                  ),
                ),
                ListTile(
                  title: Text('How are recommendations chosen?'),
                  subtitle: Text(
                    'Shared non-cancelled orders reveal products bought together. With no purchase evidence, we show items from the same category.',
                  ),
                ),
                ListTile(
                  title: Text('What does review sentiment mean?'),
                  subtitle: Text(
                    'An English word lexicon scores review text as positive, neutral or negative. It may miss sarcasm and context; your star rating is independent.',
                  ),
                ),
              ],
            ),
          );
        return Frame(
          title: 'Page not found',
          child: TextButton(
            onPressed: () => go(context, '/'),
            child: const Text('Return to the store'),
          ),
        );
      },
    ),
  );
}
