import 'package:flutter/material.dart';
import '../api.dart';
import '../widgets.dart';

/// Server-authorized admin dashboard reads products, customers, orders, categories
/// and coupons. No inputs; each visible mutation persists through protected APIs.
class AdminPage extends StatefulWidget {
  const AdminPage({super.key});

  /// Creates this page's local state object when Flutter mounts the widget.
  /// Receives no arguments; returns State. Local ownership keeps forms and loading
  /// state isolated while supporting the required interactive page lifecycle.
  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  String section = 'products';
  late Future<dynamic> records = Api.call('GET', '/admin/products');
  List categories = [];

  /// Loads the selected admin section. Optional name changes selection; refreshes
  /// SQL-backed records so successful edits become immediately reviewable.
  void reload([String? name]) {
    setState(() {
      section = name ?? section;
      records = Api.call('GET', section == 'categories' ? '/categories' : '/admin/$section');
    });
  }

  /// Opens a validated product/coupon/category editor. Receives an optional record;
  /// saves to a real API and reloads. A fixed local-image gallery avoids unsafe uploads.
  Future<void> edit([Map<String, dynamic>? record]) async {
    categories = await Api.call('GET', '/categories');
    if (!mounted) return;
    final product = section == 'products';
    final category = section == 'categories';
    final defaults = product
        ? {'name': '', 'description': '', 'price': '1.00', 'stock': '0'}
        : category
        ? {'name': ''}
        : {
            'code': '',
            'value': '10',
            'minimum_total': '0',
            'usage_limit': '100',
            'per_user_limit': '1',
            'starts_at': '2026-01-01T00:00:00Z',
            'ends_at': '2030-12-31T23:59:59Z',
          };
    final controllers = {
      for (final entry in defaults.entries)
        entry.key: TextEditingController(text: '${record?[entry.key] ?? entry.value}'),
    };
    final form = GlobalKey<FormState>();
    int categoryId = record?['category_id'] ?? categories.first['id'];
    bool active = record == null || record['active'] == 1;
    String kind = record?['kind'] ?? 'percent';
    List<String> images = record?['images'] != null
        ? List<String>.from(record!['images'])
        : ['assets/assets/products/headphones.png', 'assets/assets/products/headphones_side.png'];
    bool saving = false;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(
            '${record == null ? 'Add' : 'Edit'} ${category
                ? 'category'
                : product
                ? 'product'
                : 'coupon'}',
          ),
          content: SizedBox(
            width: 580,
            child: SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final entry in controllers.entries)
                      field(
                        entry.key.replaceAll('_', ' '),
                        entry.value,
                        lines: entry.key == 'description' ? 4 : 1,
                        check: (value) {
                          // Numeric and date constraints are checked locally and repeated by Express.
                          if (['price', 'value', 'minimum_total'].contains(entry.key) &&
                              (double.tryParse(value) == null ||
                                  double.parse(value) < (entry.key == 'minimum_total' ? 0 : 0.01)))
                            return 'Enter a valid non-negative amount.';
                          if (['stock', 'usage_limit', 'per_user_limit'].contains(entry.key) &&
                              (int.tryParse(value) == null ||
                                  int.parse(value) < (entry.key == 'stock' ? 0 : 1)))
                            return 'Enter a valid whole number.';
                          if (entry.key.endsWith('_at') && DateTime.tryParse(value) == null)
                            return 'Use an ISO date, for example 2027-01-01T00:00:00Z.';
                          if (entry.key == 'name' && value.length > (category ? 80 : 120))
                            return 'Name is too long.';
                          if (entry.key == 'code' &&
                              !RegExp(r'^[A-Za-z0-9_-]{3,40}$').hasMatch(value))
                            return 'Use 3-40 letters, digits, underscores or hyphens.';
                          return null;
                        },
                      ),
                    if (product) ...[
                      DropdownButtonFormField<int>(
                        initialValue: categoryId,
                        decoration: const InputDecoration(labelText: 'Category'),
                        items: [
                          for (final c in categories)
                            DropdownMenuItem<int>(value: c['id'], child: Text(c['name'])),
                        ],
                        onChanged: (value) => categoryId = value!,
                      ),
                      const SizedBox(height: 16),
                      const Text('Local image gallery (front and alternate view)'),
                      for (int i = 0; i < 2; i++)
                        DropdownButtonFormField<String>(
                          initialValue: images[i],
                          isExpanded: true,
                          items: [
                            for (final asset in [
                              'headphones',
                              'headphones_side',
                              'speaker',
                              'speaker_side',
                              'keyboard',
                              'keyboard_side',
                              'mouse',
                              'mouse_side',
                              'controller',
                              'controller_side',
                              'hub',
                              'hub_side',
                              'camera',
                              'camera_side',
                              'lamp',
                              'lamp_side',
                            ])
                              DropdownMenuItem(
                                value: 'assets/assets/products/$asset.png',
                                child: Text(asset),
                              ),
                          ],
                          onChanged: (value) => images[i] = value!,
                        ),
                    ],
                    if (!product && !category)
                      DropdownButtonFormField<String>(
                        initialValue: kind,
                        decoration: const InputDecoration(labelText: 'Discount type'),
                        items: const [
                          DropdownMenuItem(value: 'percent', child: Text('Percentage')),
                          DropdownMenuItem(value: 'fixed', child: Text('Fixed SAR')),
                        ],
                        onChanged: (value) => kind = value!,
                      ),
                    if (!category)
                      SwitchListTile(
                        title: const Text('Active'),
                        value: active,
                        onChanged: (value) => update(() => active = value),
                      ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!form.currentState!.validate()) return;
                      if (!product &&
                          !category &&
                          (kind == 'percent' && double.parse(controllers['value']!.text) > 100 ||
                              !DateTime.parse(
                                controllers['ends_at']!.text,
                              ).isAfter(DateTime.parse(controllers['starts_at']!.text)))) {
                        feedback(context, 'Check coupon percentage and date range.');
                        return;
                      }
                      update(() => saving = true);
                      try {
                        final data = <String, dynamic>{
                          for (final entry in controllers.entries) entry.key: entry.value.text,
                        };
                        if (product)
                          data.addAll({
                            'category_id': categoryId,
                            'stock': int.parse(data['stock']),
                            'active': active,
                            'images': images,
                          });
                        if (!product && !category)
                          data.addAll({
                            'kind': kind,
                            'active': active,
                            'usage_limit': int.parse(data['usage_limit']),
                            'per_user_limit': int.parse(data['per_user_limit']),
                          });
                        await Api.call(
                          record == null
                              ? 'POST'
                              : category
                              ? 'PATCH'
                              : 'PUT',
                          '/admin/$section${record == null ? '' : '/${record['id']}'}',
                          data,
                        );
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                        if (mounted) reload();
                      } catch (error) {
                        if (context.mounted) {
                          feedback(context, error);
                          update(() => saving = false);
                        }
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save'),
            ),
          ],
        ),
      ),
    );
    for (final controller in controllers.values) {
      controller.dispose();
    }
  }

  /// Shows real order snapshots and permitted transitions. Receives an order row;
  /// updates status through the API, whose transaction enforces transitions/restocking.
  Future<void> order(Map<String, dynamic> row) async {
    final data = await Api.call('GET', '/admin/orders/${row['id']}');
    if (!mounted) return;
    final allowed = <String, List<String>>{
      'pending': ['processing', 'cancelled'],
      'processing': ['shipped', 'cancelled'],
      'shipped': ['delivered'],
      'delivered': [],
      'cancelled': [],
    };
    await showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Order #${row['id']}'),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${data['status']} / ${data['address']}'),
                const SizedBox(height: 16),
                for (final item in data['items'])
                  Text(
                    '${item['product_name']} x ${item['quantity']} / ${sar(item['unit_price'])} each',
                  ),
                const SizedBox(height: 16),
                Text('Total: ${sar(data['total'])}'),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final status in allowed[data['status']]!)
                      FilledButton(
                        onPressed: () => perform(context, () async {
                          await Api.call('PATCH', '/admin/orders/${row['id']}', {'status': status});
                          if (dialogContext.mounted) Navigator.pop(dialogContext);
                          if (mounted) reload();
                        }),
                        child: Text('Mark $status'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
        ],
      ),
    );
  }

  /// Builds this widget from its context and current page state.
  /// Receives BuildContext and returns the visible widget tree; shared layout,
  /// validation, loading and action groups support the responsive store requirements.
  @override
  Widget build(BuildContext context) => Frame(
    title: 'Store control center.',
    subtitle: 'Manage the catalog, inventory, customers, orders and promotions.',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final name in ['products', 'orders', 'users', 'coupons', 'categories'])
              ChoiceChip(
                label: Text(name.toUpperCase()),
                selected: section == name,
                onSelected: (_) => reload(name),
              ),
          ],
        ),
        const SizedBox(height: 24),
        if (['products', 'coupons', 'categories'].contains(section))
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: FilledButton.icon(
              onPressed: () => perform(context, edit),
              icon: const Icon(Icons.add),
              label: Text('Add ${section.substring(0, section.length - 1)}'),
            ),
          ),
        Load(
          future: records,
          builder: (data) => (data as List).isEmpty
              ? const Text('No records yet.')
              : Column(
                  children: [
                    for (final row in data)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 20,
                              runSpacing: 12,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 650),
                                  child: Text(
                                    section == 'products'
                                        ? '#${row['id']} ${row['name']} / ${sar(row['price'])} / stock ${row['stock']} / ${row['active'] == 1 ? 'active' : 'archived'}'
                                        : section == 'orders'
                                        ? '#${row['id']} ${row['email']} / ${sar(row['total'])} / ${row['status']}'
                                        : section == 'users'
                                        ? '#${row['id']} ${row['name']} / ${row['email']} / ${row['role']}'
                                        : section == 'coupons'
                                        ? '${row['code']} / ${row['kind']} ${row['value']} / used ${row['used_count']}/${row['usage_limit']} / ${row['active'] == 1 ? 'active' : 'inactive'}'
                                        : '${row['name']}',
                                  ),
                                ),
                                if (section == 'orders')
                                  TextButton(
                                    onPressed: () => perform(
                                      context,
                                      () => order(Map<String, dynamic>.from(row)),
                                    ),
                                    child: const Text('View / update'),
                                  ),
                                if (['products', 'coupons', 'categories'].contains(section))
                                  Wrap(
                                    children: [
                                      TextButton(
                                        onPressed: () => perform(
                                          context,
                                          () => edit(Map<String, dynamic>.from(row)),
                                        ),
                                        child: const Text('Edit'),
                                      ),
                                      if (section != 'categories')
                                        TextButton(
                                          onPressed: () => perform(context, () async {
                                            await Api.call(
                                              'DELETE',
                                              '/admin/$section/${row['id']}',
                                            );
                                            if (mounted) reload();
                                          }),
                                          child: Text(
                                            section == 'products' ? 'Archive' : 'Deactivate',
                                          ),
                                        ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    ),
  );
}
