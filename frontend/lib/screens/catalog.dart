import 'package:flutter/material.dart';
import '../api.dart';
import '../widgets.dart';

/// Catalog, category, search and wishlist share real product cards. Receives the
/// browser URI; preserves query/category state and requests matching database rows.
class CatalogPage extends StatefulWidget {
  final Uri uri;
  const CatalogPage({super.key, required this.uri});

  /// Creates this page's local state object when Flutter mounts the widget.
  /// Receives no arguments; returns State. Local ownership keeps forms and loading
  /// state isolated while supporting the required interactive page lifecycle.
  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  late final search = TextEditingController(text: widget.uri.queryParameters['q'] ?? '');
  late final bool wishlist = widget.uri.path == '/wishlist';
  late final String category = widget.uri.path.startsWith('/category/')
      ? Uri.decodeComponent(widget.uri.pathSegments.last)
      : '';
  late Future<dynamic> products = fetch();
  late final Future<dynamic> categories = Api.call('GET', '/categories');

  /// Chooses a read endpoint using the current URI; no inputs, returns products.
  /// An empty search is explicit and still shows the catalog with a helpful prompt.
  Future<dynamic> fetch() => Api.call(
    'GET',
    wishlist
        ? '/wishlist'
        : '/products?${Uri(queryParameters: {'q': search.text, 'category': category}).query}',
  );

  /// Releases the page's text controllers when navigation removes it.
  /// Receives no arguments and returns nothing; releasing listeners avoids leaks
  /// during repeated form and product navigation in the browser demonstration.
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  /// Builds this widget from its context and current page state.
  /// Receives BuildContext and returns the visible widget tree; shared layout,
  /// validation, loading and action groups support the responsive store requirements.
  @override
  Widget build(BuildContext context) => Frame(
    title: wishlist
        ? 'Your saved favorites.'
        : category.isNotEmpty
        ? category
        : widget.uri.path == '/search'
        ? 'Find your next upgrade.'
        : 'Upgrade your everyday.',
    subtitle: wishlist
        ? 'Good technology is worth coming back to.'
        : 'Thoughtfully selected electronics. Built around your world.',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.uri.path == '/')
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(colors: [Color(0xFF163957), Color(0xFF152040)]),
            ),
            child: split(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'THE NOVA COLLECTION / 2026',
                    style: TextStyle(color: cyan, letterSpacing: 2),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Less noise.\nMore possibility.',
                    style: TextStyle(fontSize: 38, height: 1.15, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Discover audio, gaming and smart home essentials.\nA better setup starts here.',
                  ),
                  const SizedBox(height: 22),
                  FilledButton(
                    onPressed: () => go(context, '/category/Audio'),
                    child: const Text('Explore audio  '),
                  ),
                ],
              ),
              productImage('assets/assets/products/headphones.png', height: 260),
            ),
          ),
        if (!wishlist) ...[
          const SizedBox(height: 28),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: search,
                  decoration: const InputDecoration(
                    hintText: 'Search headphones, keyboards, smart home...',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onSubmitted: (_) =>
                      go(context, '/search?q=${Uri.encodeQueryComponent(search.text)}'),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: () => go(context, '/search?q=${Uri.encodeQueryComponent(search.text)}'),
                child: const Text('Search'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Load(
            future: categories,
            builder: (data) => Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                ChoiceChip(
                  label: const Text('All products'),
                  selected: category.isEmpty,
                  onSelected: (_) => go(context, '/'),
                ),
                for (final c in data)
                  ChoiceChip(
                    label: Text(c['name']),
                    selected: category == c['name'],
                    onSelected: (_) => go(context, '/category/${Uri.encodeComponent(c['name'])}'),
                  ),
              ],
            ),
          ),
          if (widget.uri.path == '/search' && search.text.trim().isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Text('Enter a keyword to narrow your search. Showing all products.'),
            ),
          const SizedBox(height: 24),
        ],
        Load(
          future: products,
          builder: (data) => ProductGrid(
            products: data,
            remove: wishlist
                ? (id) async {
                    await Api.call('DELETE', '/wishlist/$id');
                    setState(() => products = fetch());
                  }
                : null,
          ),
        ),
      ],
    ),
  );
}

/// Product page receives the route id and shows a gallery, stock, review scores
/// and genuine co-occurrence recommendations; no static product records live here.
class ProductPage extends StatefulWidget {
  final String id;
  const ProductPage({super.key, required this.id});

  /// Creates this page's local state object when Flutter mounts the widget.
  /// Receives no arguments; returns State. Local ownership keeps forms and loading
  /// state isolated while supporting the required interactive page lifecycle.
  @override
  State<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<ProductPage> {
  late Future<dynamic> product = Api.call('GET', '/products/${widget.id}');
  late final Future<dynamic> recommendations = Api.call(
    'GET',
    '/products/${widget.id}/recommendations',
  );
  final quantity = TextEditingController(text: '1');
  final review = TextEditingController();
  final form = GlobalKey<FormState>();
  int rating = 5;
  int image = 0;
  bool busy = false;

  /// Releases the page's text controllers when navigation removes it.
  /// Receives no arguments and returns nothing; releasing listeners avoids leaks
  /// during repeated form and product navigation in the browser demonstration.
  @override
  void dispose() {
    quantity.dispose();
    review.dispose();
    super.dispose();
  }

  /// Submits a quantity to the protected cart endpoint. No inputs; updates server
  /// cart or redirects after a real 401. Guests therefore exercise backend protection.
  Future<void> add() async {
    final count = int.tryParse(quantity.text);
    if (count == null || count < 1 || count > 999) {
      feedback(context, 'Enter a quantity between 1 and 999.');
      return;
    }
    setState(() => busy = true);
    await perform(context, () async {
      await Api.call('PUT', '/cart/${widget.id}', {'quantity': count});
      if (mounted) feedback(context, 'Cart updated. View your cart to checkout.');
    });
    if (mounted) setState(() => busy = false);
  }

  /// Builds this widget from its context and current page state.
  /// Receives BuildContext and returns the visible widget tree; shared layout,
  /// validation, loading and action groups support the responsive store requirements.
  @override
  Widget build(BuildContext context) => Frame(
    title: 'Designed for your world.',
    child: Load(
      future: product,
      builder: (p) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          split(
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    productImage(p['images'][image]['path'], height: 340),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 12,
                      children: [
                        for (int i = 0; i < p['images'].length; i++)
                          OutlinedButton(
                            onPressed: () => setState(() => image = i),
                            child: productImage(p['images'][i]['path'], height: 64),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p['category'], style: const TextStyle(color: cyan, letterSpacing: 2)),
                const SizedBox(height: 12),
                Text(p['name'], style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800)),
                const SizedBox(height: 16),
                Text(sar(p['price']), style: const TextStyle(fontSize: 26, color: cyan)),
                const SizedBox(height: 16),
                Text(p['description'], style: const TextStyle(fontSize: 16, height: 1.6)),
                const SizedBox(height: 18),
                Text('${p['stock']} in stock  /  * ${p['rating'] ?? 'No ratings yet'}'),
                const SizedBox(height: 16),
                SizedBox(
                  width: 160,
                  child: TextField(
                    controller: quantity,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Quantity'),
                  ),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    FilledButton(
                      onPressed: busy || p['stock'] == 0 ? null : add,
                      child: Text(busy ? 'Updating...' : 'Add to cart'),
                    ),
                    OutlinedButton(
                      onPressed: () => perform(context, () async {
                        await Api.call('PUT', '/wishlist/${widget.id}');
                        if (mounted) feedback(context, 'Saved to wishlist.');
                      }),
                      child: const Text('Save to wishlist'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 48),
          const Text(
            'The community perspective',
            style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 18),
          if ((p['reviews'] as List).isEmpty)
            const Text('No reviews yet. Be the first to share your experience.'),
          for (final r in p['reviews'])
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${r['name']} / ${r['rating']}/5',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Row(
                        children: [
                          for (int star = 1; star <= 5; star++)
                            Icon(
                              star <= r['rating'] ? Icons.star : Icons.star_outline,
                              size: 18,
                              color: cyan,
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(r['content']),
                      const SizedBox(height: 8),
                      Text(
                        '${r['sentiment_label']} sentiment / score ${r['sentiment_score']}',
                        style: const TextStyle(color: cyan),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (Api.user == null)
            TextButton(
              onPressed: () => go(context, '/login'),
              child: const Text('Log in to write a review'),
            )
          else
            Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 20),
                  const Text('Your review (submitting again updates your existing review)'),
                  Wrap(
                    children: [
                      for (int star = 1; star <= 5; star++)
                        IconButton(
                          tooltip: '$star stars',
                          onPressed: () => setState(() => rating = star),
                          icon: Icon(star <= rating ? Icons.star : Icons.star_outline, color: cyan),
                        ),
                    ],
                  ),
                  field(
                    'Review',
                    review,
                    lines: 3,
                    check: (value) => value.length > 2000 ? 'Use at most 2000 characters.' : null,
                  ),
                  FilledButton(
                    onPressed: () => perform(context, () async {
                      if (!form.currentState!.validate()) return;
                      await Api.call('POST', '/products/${widget.id}/reviews', {
                        'rating': rating,
                        'content': review.text,
                      });
                      if (mounted) {
                        setState(() => product = Api.call('GET', '/products/${widget.id}'));
                        feedback(context, 'Review saved and sentiment analyzed.');
                      }
                    }),
                    child: const Text('Publish review'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 48),
          Load(
            future: recommendations,
            builder: (data) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data['basis'],
                  style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 20),
                ProductGrid(products: data['products']),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
