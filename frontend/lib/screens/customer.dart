import 'dart:convert';
import 'package:flutter/material.dart';
import '../api.dart';
import '../widgets.dart';

/// Shared login/registration form receives mode and optional login explanation.
/// Both forms use local validation; the backend repeats checks and hashes passwords.
class AuthPage extends StatefulWidget {
  final bool register;
  final String? notice;
  const AuthPage({super.key, required this.register, this.notice});

  /// Creates this page's local state object when Flutter mounts the widget.
  /// Receives no arguments; returns State. Local ownership keeps forms and loading
  /// state isolated while supporting the required interactive page lifecycle.
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final form = GlobalKey<FormState>();
  final inputs = {
    for (final key in ['name', 'email', 'password', 'confirmPassword', 'address', 'phone'])
      key: TextEditingController(),
  };
  bool busy = false;

  /// Releases the page's text controllers when navigation removes it.
  /// Receives no arguments and returns nothing; releasing listeners avoids leaks
  /// during repeated form and product navigation in the browser demonstration.
  @override
  void dispose() {
    for (final input in inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  /// Validates and sends form fields. No inputs; updates authentication state and
  /// route only after a successful API response, while preserving readable failures.
  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    await perform(context, () async {
      await Api.call(
        'POST',
        '/auth/${widget.register ? 'register' : 'login'}',
        inputs.map((key, controller) => MapEntry(key, controller.text)),
      );
      if (!mounted) return;
      if (widget.register) {
        feedback(context, 'Account created. Please log in.');
        go(context, '/login');
      } else {
        await Api.restore();
        if (mounted) Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
      }
    });
    if (mounted) setState(() => busy = false);
  }

  /// Builds this widget from its context and current page state.
  /// Receives BuildContext and returns the visible widget tree; shared layout,
  /// validation, loading and action groups support the responsive store requirements.
  @override
  Widget build(BuildContext context) => Frame(
    title: widget.register ? 'Make yourself at home.' : 'Welcome back.',
    subtitle: widget.notice ?? 'Your next upgrade is one step closer.',
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.register)
                field(
                  'Full name',
                  inputs['name']!,
                  check: (value) => value.length > 100 ? 'Use at most 100 characters.' : null,
                ),
              field(
                'Email',
                inputs['email']!,
                check: (value) =>
                    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value) && value.length <= 254
                    ? null
                    : 'Enter a valid email address.',
              ),
              field(
                'Password',
                inputs['password']!,
                secret: true,
                check: (value) =>
                    widget.register && (value.length < 10 || utf8.encode(value).length > 72)
                    ? 'Use 10-72 characters, at most 72 UTF-8 bytes.'
                    : null,
              ),
              if (widget.register) ...[
                field(
                  'Confirm password',
                  inputs['confirmPassword']!,
                  secret: true,
                  check: (value) =>
                      value != inputs['password']!.text ? 'Passwords must match.' : null,
                ),
                field(
                  'Address',
                  inputs['address']!,
                  lines: 2,
                  check: (value) => value.length > 500 ? 'Use at most 500 characters.' : null,
                ),
                field(
                  'Phone',
                  inputs['phone']!,
                  check: (value) => RegExp(r'^\+?[0-9 ()-]{7,20}$').hasMatch(value)
                      ? null
                      : 'Enter a valid phone number.',
                ),
              ],
              FilledButton(
                onPressed: busy ? null : submit,
                child: Text(
                  busy
                      ? 'Please wait...'
                      : widget.register
                      ? 'Create account'
                      : 'Log in',
                ),
              ),
              TextButton(
                onPressed: () => go(context, widget.register ? '/login' : '/register'),
                child: Text(
                  widget.register ? 'Already registered? Log in' : 'New to NOVA? Create an account',
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Cart and checkout share current SQL cart contents; receives checkout mode.
/// Quantity controls remain available at checkout as required by the guidelines.
class CartPage extends StatefulWidget {
  final bool checkout;
  const CartPage({super.key, required this.checkout});

  /// Creates this page's local state object when Flutter mounts the widget.
  /// Receives no arguments; returns State. Local ownership keeps forms and loading
  /// state isolated while supporting the required interactive page lifecycle.
  @override
  State<CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<CartPage> {
  late Future<dynamic> items = Api.call('GET', '/cart');
  final coupon = TextEditingController();
  late final address = TextEditingController(text: Api.user?['address'] ?? '');
  final form = GlobalKey<FormState>();
  final requestKey = Api.orderKey();
  Map<String, dynamic>? quote;
  bool busy = false;

  /// Releases the page's text controllers when navigation removes it.
  /// Receives no arguments and returns nothing; releasing listeners avoids leaks
  /// during repeated form and product navigation in the browser demonstration.
  @override
  void dispose() {
    coupon.dispose();
    address.dispose();
    super.dispose();
  }

  /// Refreshes cart and invalidates its displayed quote after any edit. No inputs;
  /// new server reads keep inventory/price changes visible and totals consistent.
  void reload() {
    setState(() {
      items = Api.call('GET', '/cart');
      quote = null;
    });
  }

  /// Requests authoritative totals using only a coupon code. No inputs; updates
  /// displayed summary. Any error clears the old quote to prevent misleading totals.
  Future<void> calculate() async {
    setState(() => quote = null);
    await perform(context, () async {
      final result = await Api.call('POST', '/quote', {'coupon': coupon.text.trim()});
      if (mounted) setState(() => quote = Map<String, dynamic>.from(result));
    });
  }

  /// Places a COD order with address, coupon and retained retry key. No inputs;
  /// server independently recalculates everything and the success route loads its saved record.
  Future<void> checkout() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    await perform(context, () async {
      final order = await Api.call('POST', '/checkout', {
        'address': address.text,
        'payment': 'COD',
        'coupon': coupon.text.trim(),
        'requestKey': requestKey,
      });
      if (mounted) Navigator.of(context).pushReplacementNamed('/order-success?id=${order['id']}');
    });
    if (mounted) setState(() => busy = false);
  }

  /// Builds this widget from its context and current page state.
  /// Receives BuildContext and returns the visible widget tree; shared layout,
  /// validation, loading and action groups support the responsive store requirements.
  @override
  Widget build(BuildContext context) => Frame(
    title: widget.checkout ? 'Your next upgrade, confirmed.' : 'Your shopping cart.',
    subtitle: 'Prices in SAR / Cash on Delivery / Server-verified inventory',
    child: Load(
      future: items,
      builder: (data) {
        if ((data as List).isEmpty)
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Your cart is empty.'),
              TextButton(onPressed: () => go(context, '/'), child: const Text('Explore products')),
            ],
          );
        final subtotal = data.fold<double>(
          0,
          (sum, item) => sum + double.parse('${item['price']}') * (item['quantity'] as int),
        );
        return split(
          Column(
            children: [
              for (final item in data)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          productImage(item['image'], height: 120),
                          Text(
                            item['name'],
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                          ),
                          Text('${sar(item['price'])} each / ${item['stock']} in stock'),
                          if (item['active'] == 0 || item['quantity'] > item['stock'])
                            const Text(
                              'Item unavailable or insufficient stock. Remove or reduce quantity.',
                              style: TextStyle(color: Colors.orangeAccent),
                            ),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              IconButton(
                                tooltip: 'Decrease quantity',
                                onPressed: busy || item['quantity'] <= 1
                                    ? null
                                    : () => perform(context, () async {
                                        await Api.call('PUT', '/cart/${item['product_id']}', {
                                          'quantity': item['quantity'] - 1,
                                        });
                                        if (mounted) reload();
                                      }),
                                icon: const Icon(Icons.remove_circle_outline),
                              ),
                              Text('${item['quantity']}'),
                              IconButton(
                                tooltip: 'Increase quantity',
                                onPressed: busy
                                    ? null
                                    : () => perform(context, () async {
                                        await Api.call('PUT', '/cart/${item['product_id']}', {
                                          'quantity': item['quantity'] + 1,
                                        });
                                        if (mounted) reload();
                                      }),
                                icon: const Icon(Icons.add_circle_outline),
                              ),
                              TextButton(
                                onPressed: busy
                                    ? null
                                    : () => perform(context, () async {
                                        await Api.call('DELETE', '/cart/${item['product_id']}');
                                        if (mounted) reload();
                                      }),
                                child: const Text('Remove'),
                              ),
                            ],
                          ),
                          Text(
                            'Line total: ${sar(double.parse('${item['price']}') * item['quantity'])}',
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Order summary',
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 20),
                    Text('Subtotal: ${sar(quote?['subtotal'] ?? subtotal)}'),
                    const SizedBox(height: 16),
                    TextField(
                      controller: coupon,
                      maxLength: 40,
                      onChanged: (_) => setState(() => quote = null),
                      decoration: const InputDecoration(
                        labelText: 'Coupon code',
                        hintText: 'Try NOVA10',
                        counterText: '',
                      ),
                    ),
                    TextButton(
                      onPressed: busy ? null : calculate,
                      child: const Text('Apply coupon / refresh totals'),
                    ),
                    Text('Discount: ${sar(quote?['discount'] ?? 0)}'),
                    const Divider(height: 32),
                    Text(
                      'Total: ${sar(quote?['total'] ?? subtotal)}',
                      style: const TextStyle(fontSize: 24, color: cyan),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Final prices and coupon eligibility are checked again when placing your order.',
                    ),
                    const SizedBox(height: 24),
                    if (widget.checkout) ...[
                      field(
                        'Shipping address',
                        address,
                        lines: 3,
                        check: (value) => value.length > 500 ? 'Use at most 500 characters.' : null,
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: 'COD',
                        decoration: const InputDecoration(labelText: 'Payment method'),
                        items: const [
                          DropdownMenuItem(
                            value: 'COD',
                            child: Text('Cash on Delivery (simulation)'),
                          ),
                        ],
                        onChanged: busy ? null : (_) {},
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: busy ? null : checkout,
                        child: Text(busy ? 'Placing order...' : 'Place order'),
                      ),
                    ] else
                      FilledButton(
                        onPressed: () => go(context, '/checkout'),
                        child: const Text('Continue to checkout'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Account form shows current profile and a separate password-change form. Takes
/// no data arguments because the authenticated profile comes from session restoration.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  /// Creates this page's local state object when Flutter mounts the widget.
  /// Receives no arguments; returns State. Local ownership keeps forms and loading
  /// state isolated while supporting the required interactive page lifecycle.
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final profileKey = GlobalKey<FormState>();
  final passwordKey = GlobalKey<FormState>();
  late final inputs = {
    for (final key in ['name', 'address', 'phone', 'oldPassword', 'password', 'confirmPassword'])
      key: TextEditingController(text: '${Api.user?[key] ?? ''}'),
  };

  /// Releases the page's text controllers when navigation removes it.
  /// Receives no arguments and returns nothing; releasing listeners avoids leaks
  /// during repeated form and product navigation in the browser demonstration.
  @override
  void dispose() {
    for (final controller in inputs.values) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Builds this widget from its context and current page state.
  /// Receives BuildContext and returns the visible widget tree; shared layout,
  /// validation, loading and action groups support the responsive store requirements.
  @override
  Widget build(BuildContext context) => Frame(
    title: 'Your NOVA account.',
    subtitle: '${Api.user?['email']}',
    child: split(
      Form(
        key: profileKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field(
              'Full name',
              inputs['name']!,
              check: (value) => value.length > 100 ? 'Use at most 100 characters.' : null,
            ),
            field(
              'Address',
              inputs['address']!,
              lines: 3,
              check: (value) => value.length > 500 ? 'Use at most 500 characters.' : null,
            ),
            field(
              'Phone',
              inputs['phone']!,
              check: (value) => RegExp(r'^\+?[0-9 ()-]{7,20}$').hasMatch(value)
                  ? null
                  : 'Enter a valid phone number.',
            ),
            FilledButton(
              onPressed: () => perform(context, () async {
                if (!profileKey.currentState!.validate()) return;
                await Api.call('PATCH', '/auth/profile', {
                  for (final key in ['name', 'address', 'phone']) key: inputs[key]!.text,
                });
                await Api.restore();
                if (mounted) feedback(context, 'Profile updated.');
              }),
              child: const Text('Save profile'),
            ),
            TextButton(
              onPressed: () => go(context, '/orders'),
              child: const Text('View order history'),
            ),
          ],
        ),
      ),
      Form(
        key: passwordKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field('Current password', inputs['oldPassword']!, secret: true),
            field(
              'New password',
              inputs['password']!,
              secret: true,
              check: (value) => value.length < 10 || utf8.encode(value).length > 72
                  ? 'Use 10-72 characters, at most 72 UTF-8 bytes.'
                  : null,
            ),
            field(
              'Confirm new password',
              inputs['confirmPassword']!,
              secret: true,
              check: (value) => value != inputs['password']!.text ? 'Passwords must match.' : null,
            ),
            FilledButton(
              onPressed: () => perform(context, () async {
                if (!passwordKey.currentState!.validate()) return;
                await Api.call('PATCH', '/auth/password', {
                  for (final key in ['oldPassword', 'password', 'confirmPassword'])
                    key: inputs[key]!.text,
                });
                Api.user = null;
                await Api.restore();
                if (mounted)
                  go(context, '/login?message=Password%20changed.%20Please%20log%20in%20again.');
              }),
              child: const Text('Change password'),
            ),
            const SizedBox(height: 16),
            const Text('Changing your password signs out every existing session.'),
          ],
        ),
      ),
    ),
  );
}

/// Receives optional order id and success flag; loads only the current customer's
/// records from owner-scoped endpoints and displays immutable item/price snapshots.
class OrdersPage extends StatefulWidget {
  final String? id;
  final bool success;
  const OrdersPage({super.key, this.id, this.success = false});

  /// Creates this page's local state object when Flutter mounts the widget.
  /// Receives no arguments; returns State. Local ownership keeps forms and loading
  /// state isolated while supporting the required interactive page lifecycle.
  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  late final Future<dynamic> orders = Api.call(
    'GET',
    widget.id == null ? '/orders' : '/orders/${widget.id}',
  );

  /// Builds this widget from its context and current page state.
  /// Receives BuildContext and returns the visible widget tree; shared layout,
  /// validation, loading and action groups support the responsive store requirements.
  @override
  Widget build(BuildContext context) => Frame(
    title: widget.success
        ? 'Thank you. You are all set.'
        : widget.id == null
        ? 'Your order history.'
        : 'Order #${widget.id}',
    subtitle: widget.success
        ? 'Your Cash on Delivery order is saved. Your cart has been cleared.'
        : 'Every upgrade, in one place.',
    child: Load(
      future: orders,
      builder: (data) {
        if (widget.id == null)
          return (data as List).isEmpty
              ? const Text('No orders yet.')
              : Column(
                  children: [
                    for (final order in data)
                      Card(
                        child: ListTile(
                          title: Text('Order #${order['id']} / ${sar(order['total'])}'),
                          subtitle: Text('${order['created_at']} / ${order['status']}'),
                          trailing: const Icon(Icons.arrow_forward),
                          onTap: () => go(context, '/orders/${order['id']}'),
                        ),
                      ),
                  ],
                );
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Order #${data['id']} / ${data['status']}',
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
                Text('Date: ${data['created_at']}'),
                const SizedBox(height: 20),
                for (final item in data['items'])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      '${item['product_name']} x ${item['quantity']} / ${sar(item['unit_price'])} each',
                    ),
                  ),
                const Divider(),
                Text('Subtotal: ${sar(data['subtotal'])}'),
                Text('Discount: ${sar(data['discount'])}'),
                Text(
                  'Total: ${sar(data['total'])}',
                  style: const TextStyle(fontSize: 24, color: cyan),
                ),
                const SizedBox(height: 20),
                Text('Ship to: ${data['address']}'),
                const Text('Payment: Cash on Delivery (simulation)'),
                TextButton(
                  onPressed: () => go(context, '/orders'),
                  child: const Text('All orders'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
