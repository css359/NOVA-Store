import 'package:flutter/material.dart';
import 'api.dart';

const navy = Color(0xFF080F20);
const panel = Color(0xFF111D32);
const cyan = Color(0xFF70E5F4);

/// Converts an API amount to readable SAR; input is decimal/numeric, output text.
/// This display helper never supplies authoritative prices to the backend.
String sar(dynamic value) => '${double.tryParse('$value')?.toStringAsFixed(2) ?? '0.00'} SAR';

/// Opens a named path using context; changes browser history for deep-linkable pages.
void go(BuildContext context, String path) => Navigator.of(context).pushNamed(path);

/// Displays a message/error in context; returns nothing, supplying visible feedback.
void feedback(BuildContext context, dynamic message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$message')));

/// Runs an async action in context; catches public errors and navigates rejected
/// guests to login. Returns after completion, avoiding silent failed interactions.
Future<void> perform(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } catch (error) {
    if (!context.mounted) return;
    feedback(context, error);
    if (error is ApiError && error.status == 401)
      go(context, '/login?message=Please%20log%20in%20to%20continue.');
  }
}

/// Reusable header/footer frame receives title/content/intro and renders a
/// scrollable layout; wrapping navigation remains usable on narrow web browsers.
class Frame extends StatelessWidget {
  final String title;
  final Widget child;
  final String? subtitle;
  const Frame({super.key, required this.title, required this.child, this.subtitle});

  /// Builds this widget from its context and current page state.
  /// Receives BuildContext and returns the visible widget tree; shared layout,
  /// validation, loading and action groups support the responsive store requirements.
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SelectionArea(
      child: ListView(
        children: [
          Container(
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFF27354D))),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1240),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 32,
                  runSpacing: 10,
                  children: [
                    TextButton(
                      onPressed: () => go(context, '/'),
                      child: const Text(
                        'NOVA / STORE',
                        style: TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    Wrap(
                      spacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        nav(context, 'Explore', '/'),
                        nav(context, 'Wishlist', '/wishlist'),
                        nav(context, 'Cart', '/cart'),
                        if (Api.user == null) ...[
                          nav(context, 'Log in', '/login'),
                          nav(context, 'Register', '/register'),
                        ] else ...[
                          nav(context, 'Account', '/account'),
                          nav(context, 'Orders', '/orders'),
                          if (Api.user?['role'] == 'admin') nav(context, 'Admin', '/admin'),
                          TextButton(
                            onPressed: () => perform(context, () async {
                              await Api.call('POST', '/auth/logout');
                              Api.user = null;
                              await Api.restore();
                              if (context.mounted)
                                Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
                            }),
                            child: const Text('Log out'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1240),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 24),
                    Text(
                      title,
                      style: Theme.of(
                        context,
                      ).textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          subtitle!,
                          style: const TextStyle(color: Color(0xFFB2C2D9), fontSize: 16),
                        ),
                      ),
                    const SizedBox(height: 28),
                    child,
                    const SizedBox(height: 56),
                  ],
                ),
              ),
            ),
          ),
          Container(
            color: panel,
            padding: const EdgeInsets.all(28),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 24,
              runSpacing: 12,
              children: [
                const Text('NOVA Store\nEveryday technology. Extraordinary possibilities.'),
                Wrap(
                  spacing: 12,
                  children: [
                    nav(context, 'FAQ', '/faq'),
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('ITAP 4371 / COD demonstration / SAR'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  /// Builds a link from label/path in context; returns a consistent navigation button.
  Widget nav(BuildContext context, String label, String route) =>
      TextButton(onPressed: () => go(context, route), child: Text(label));
}

/// Receives a future and renderer; returns loading, error or data content so every
/// remote page communicates its actual state instead of displaying a blank screen.
class Load extends StatelessWidget {
  final Future<dynamic> future;
  final Widget Function(dynamic) builder;
  const Load({super.key, required this.future, required this.builder});

  /// Builds this widget from its context and current page state.
  /// Receives BuildContext and returns the visible widget tree; shared layout,
  /// validation, loading and action groups support the responsive store requirements.
  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done)
        return const Center(
          child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()),
        );
      if (snapshot.hasError)
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${snapshot.error}'),
                if (snapshot.error is ApiError && (snapshot.error as ApiError).status == 401)
                  TextButton(
                    onPressed: () => go(context, '/login'),
                    child: const Text('Log in to continue'),
                  ),
              ],
            ),
          ),
        );
      return builder(snapshot.data);
    },
  );
}

/// Renders an offline local image path at a requested height; returns a contained
/// image with semantic label and fallback icon if an asset is damaged.
Widget productImage(dynamic path, {double height = 200}) => Image.network(
  Uri.base.resolve('/${path ?? ''}').toString(),
  height: height,
  fit: BoxFit.contain,
  semanticLabel: 'NOVA product illustration',
  errorBuilder: (_, error, stack) => SizedBox(
    height: height,
    child: const Icon(Icons.devices, size: 64, color: cyan),
  ),
);

/// Receives real products and optional remove callback; builds responsive cards
/// with image, details, price, stock, rating and working detail navigation.
class ProductGrid extends StatelessWidget {
  final List products;
  final Future<void> Function(dynamic)? remove;
  const ProductGrid({super.key, required this.products, this.remove});

  /// Builds this widget from its context and current page state.
  /// Receives BuildContext and returns the visible widget tree; shared layout,
  /// validation, loading and action groups support the responsive store requirements.
  @override
  Widget build(BuildContext context) {
    if (products.isEmpty)
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Text('No products found. Try another search or category.'),
      );
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth > 1000
            ? 4
            : constraints.maxWidth > 700
            ? 3
            : constraints.maxWidth > 450
            ? 2
            : 1;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: products.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisExtent: 465,
            crossAxisSpacing: 18,
            mainAxisSpacing: 18,
          ),
          itemBuilder: (context, index) {
            final p = products[index];
            return Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => go(context, '/product/${p['id']}'),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      productImage(p['image']),
                      const SizedBox(height: 16),
                      Text(
                        '${p['category']}',
                        style: const TextStyle(color: cyan, fontSize: 12, letterSpacing: 1),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${p['name']}',
                        style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${p['description']}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFFB2C2D9)),
                      ),
                      const Spacer(),
                      Text(
                        sar(p['price']),
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        p['stock'] > 0
                            ? '${p['stock']} in stock  /  * ${p['rating'] ?? 'New'}'
                            : 'Out of stock',
                        style: const TextStyle(color: cyan),
                      ),
                      if (remove != null)
                        TextButton(
                          onPressed: () => perform(context, () => remove!(p['id'])),
                          child: const Text('Remove from wishlist'),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Receives label/controller and optional validation; returns a shared form field
/// that checks required text locally while the API repeats all authoritative checks.
Widget field(
  String label,
  TextEditingController controller, {
  bool secret = false,
  int lines = 1,
  bool required = true,
  String? Function(String)? check,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 16),
  child: TextFormField(
    controller: controller,
    obscureText: secret,
    maxLines: lines,
    maxLength: secret ? 72 : 4000,
    decoration: InputDecoration(labelText: label, counterText: ''),
    validator: (value) {
      final input = value ?? '';
      if (required && input.trim().isEmpty) return '$label is required.';
      return check?.call(input);
    },
  ),
);

/// Takes two widgets and returns columns below 760px or a balanced row above it;
/// product and checkout pages therefore share one simple responsive layout rule.
Widget split(Widget first, Widget second) => LayoutBuilder(
  builder: (context, constraints) => constraints.maxWidth < 760
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, const SizedBox(height: 24), second],
        )
      : Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 36),
            Expanded(child: second),
          ],
        ),
);
