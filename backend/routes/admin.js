import { Router } from 'express';
import { body } from 'express-validator';
import { query, transaction } from '../config/db.js';
import { auth, admin, id, text, valid, fail } from '../common.js';

const router = Router();
router.use(auth, admin); // A hidden button is never a substitute for server-side role checks.
const productRules = [text('name', 120), text('description', 4000),
  body('category_id').isInt({ min: 1 }).toInt(), body('price').isDecimal({ decimal_digits: '0,2' }).bail().isFloat({ min: 0.01, max: 999999.99 }),
  body('stock').isInt({ min: 0, max: 100000 }).toInt(), body('active').isBoolean().toBoolean(),
  body('images').isArray({ min: 2, max: 6 }).withMessage('Provide 2-6 local images'),
  body('images.*').isString().matches(/^assets\/assets\/products\/[a-z0-9_-]+\.png$/).withMessage('Choose a supplied local product image')];

/** Save a validated product and replace its ordered gallery atomically. Inputs are
 * request data and an optional existing id; returns product id. Archiving products
 * preserves foreign keys and historical orders while CRUD changes remain real SQL writes. */
async function saveProduct(data, productId) {
  return transaction(async connection => {
    const [category] = await query('SELECT id FROM categories WHERE id=?', [data.category_id], connection);
    if (!category) fail(422, 'Select an existing category.');
    // Check the allowlist against actual seed images so a valid-looking missing path is rejected.
    const images = ['headphones', 'headphones_side', 'speaker', 'speaker_side', 'keyboard', 'keyboard_side', 'mouse', 'mouse_side', 'controller', 'controller_side', 'hub', 'hub_side', 'camera', 'camera_side', 'lamp', 'lamp_side'];
    if (data.images.some(image => !images.includes(image.split('/').pop().replace('.png', '')))) fail(422, 'Unknown local image.');
    const values = [data.category_id, data.name, data.description, data.price, data.stock, data.active];
    if (productId) {
      const [existing] = await query('SELECT id FROM products WHERE id=? FOR UPDATE', [productId], connection);
      if (!existing) fail(404, 'Product not found.');
      await query('UPDATE products SET category_id=?,name=?,description=?,price=?,stock=?,active=? WHERE id=?', [...values, productId], connection);
    } else {
      const result = await query('INSERT INTO products(category_id,name,description,price,stock,active) VALUES(?,?,?,?,?,?)', values, connection);
      productId = result.insertId;
    }
    await query('DELETE FROM product_images WHERE product_id=?', [productId], connection);
    for (const [position, image] of data.images.entries()) await query('INSERT INTO product_images(product_id,path,position) VALUES(?,?,?)', [productId, image, position], connection);
    return productId;
  });
}

// Read endpoints return real administrative records without password hashes or session data.
router.get('/products', async (req, res) => {
  const products = await query('SELECT * FROM products ORDER BY id');
  for (const product of products) product.images = (await query('SELECT path FROM product_images WHERE product_id=? ORDER BY position,id', [product.id])).map(image => image.path);
  res.json(products);
});
router.post('/products', ...productRules, valid, async (req, res) => res.status(201).json({ id: await saveProduct(req.body) }));
router.put('/products/:id', id, ...productRules, valid, async (req, res) => res.json({ id: await saveProduct(req.body, req.params.id) }));
router.delete('/products/:id', id, valid, async (req, res) => {
  const result = await query('UPDATE products SET active=0 WHERE id=?', [req.params.id]);
  if (!result.affectedRows) fail(404, 'Product not found.');
  res.json({ message: 'Product archived.' });
});
router.get('/users', async (req, res) => res.json(await query('SELECT id,name,email,role,created_at FROM users ORDER BY id DESC')));
router.get('/orders', async (req, res) => res.json(await query('SELECT o.*,u.email FROM orders o JOIN users u ON u.id=o.user_id ORDER BY o.id DESC')));
router.get('/orders/:id', id, valid, async (req, res) => {
  const [order] = await query('SELECT * FROM orders WHERE id=?', [req.params.id]);
  if (!order) fail(404, 'Order not found.');
  order.items = await query('SELECT * FROM order_items WHERE order_id=?', [order.id]);
  res.json(order);
});
router.patch('/orders/:id', id, body('status').isIn(['processing', 'shipped', 'delivered', 'cancelled']), valid, async (req, res) => {
  await transaction(async connection => {
    const [order] = await query('SELECT * FROM orders WHERE id=? FOR UPDATE', [req.params.id], connection);
    if (!order) fail(404, 'Order not found.');
    // Terminal states cannot be reversed; this prevents repeated cancellation restocks.
    const allowed = { pending: ['processing', 'cancelled'], processing: ['shipped', 'cancelled'], shipped: ['delivered'], delivered: [], cancelled: [] };
    if (!allowed[order.status].includes(req.body.status)) fail(409, 'Invalid order status transition.');
    if (req.body.status === 'cancelled') {
      const items = await query('SELECT product_id,quantity FROM order_items WHERE order_id=? ORDER BY product_id', [order.id], connection);
      for (const item of items) await query('UPDATE products SET stock=stock+? WHERE id=?', [item.quantity, item.product_id], connection);
      // Coupon uses remain consumed after cancellation to prevent redemption cycling.
    }
    await query('UPDATE orders SET status=? WHERE id=?', [req.body.status, order.id], connection);
  });
  res.json({ message: 'Order status updated.' });
});
router.get('/coupons', async (req, res) => res.json(await query('SELECT * FROM coupons ORDER BY id')));
const couponRules = [body('code').isString().trim().toUpperCase().matches(/^[A-Z0-9_-]{3,40}$/),
  body('kind').isIn(['percent', 'fixed']), body('value').isFloat({ min: 0.01, max: 999999 }).custom((value, { req }) => req.body.kind !== 'percent' || Number(value) <= 100).withMessage('Percentage must not exceed 100'),
  body('minimum_total').isFloat({ min: 0, max: 999999 }), body('usage_limit').isInt({ min: 1, max: 1000000 }).toInt(),
  body('per_user_limit').isInt({ min: 1, max: 1000 }).toInt(), body('active').isBoolean().toBoolean(),
  body('starts_at').isISO8601(), body('ends_at').isISO8601().custom((value, { req }) => new Date(value) > new Date(req.body.starts_at)).withMessage('End date must follow start date')];

/** Build database parameters from a validated coupon body. Receives data, returns
 * an ordered array with UTC dates; keeps insert/update validation and money fields consistent. */
function couponValues(data) { return [data.code, data.kind, data.value, data.minimum_total, data.usage_limit, data.per_user_limit, data.active, new Date(data.starts_at), new Date(data.ends_at)]; }
router.post('/coupons', ...couponRules, valid, async (req, res) => {
  const result = await query('INSERT INTO coupons(code,kind,value,minimum_total,usage_limit,per_user_limit,active,starts_at,ends_at) VALUES(?,?,?,?,?,?,?,?,?)', couponValues(req.body));
  res.status(201).json({ id: result.insertId });
});
router.put('/coupons/:id', id, ...couponRules, valid, async (req, res) => {
  const result = await query('UPDATE coupons SET code=?,kind=?,value=?,minimum_total=?,usage_limit=?,per_user_limit=?,active=?,starts_at=?,ends_at=? WHERE id=?', [...couponValues(req.body), req.params.id]);
  if (!result.affectedRows) fail(404, 'Coupon not found.');
  res.json({ message: 'Coupon updated.' });
});
router.delete('/coupons/:id', id, valid, async (req, res) => {
  const result = await query('UPDATE coupons SET active=0 WHERE id=?', [req.params.id]);
  if (!result.affectedRows) fail(404, 'Coupon not found.');
  res.json({ message: 'Coupon deactivated.' });
});
router.post('/categories', text('name', 80), valid, async (req, res) => {
  const result = await query('INSERT INTO categories(name) VALUES(?)', [req.body.name]);
  res.status(201).json({ id: result.insertId });
});
router.patch('/categories/:id', id, text('name', 80), valid, async (req, res) => {
  const result = await query('UPDATE categories SET name=? WHERE id=?', [req.body.name, req.params.id]);
  if (!result.affectedRows) fail(404, 'Category not found.');
  res.json({ message: 'Category renamed.' });
});
export default router;
