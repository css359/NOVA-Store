import { Router } from 'express';
import { body, query as inputQuery } from 'express-validator';
import Sentiment from 'sentiment';
import { query, transaction } from '../config/db.js';
import { auth, id, text, valid, fail, cart, cents, money, discount } from '../common.js';

const router = Router();
const sentiment = new Sentiment(); // Reuse the AFINN lexicon rather than fabricating review labels.
const quantity = body('quantity').isInt({ min: 1, max: 999 }).withMessage('Quantity must be between 1 and 999').toInt();
const projection = `SELECT p.*,c.name category,
 (SELECT path FROM product_images WHERE product_id=p.id ORDER BY position,id LIMIT 1) image,
 (SELECT ROUND(AVG(rating),1) FROM reviews WHERE product_id=p.id) rating
 FROM products p JOIN categories c ON c.id=p.category_id`;

// Public catalog queries bind search strings and cap result sizes for a small demo catalog.
router.get('/categories', async (req, res) => res.json(await query('SELECT * FROM categories ORDER BY name')));
router.get('/products', inputQuery('q').optional().isString().isLength({ max: 100 }), inputQuery('category').optional().isString().isLength({ max: 80 }), valid, async (req, res) => {
  const q = req.query.q || '';
  const category = req.query.category || '';
  res.json(await query(`${projection} WHERE p.active=1 AND (?='' OR c.name=?) AND (p.name LIKE ? OR p.description LIKE ?) ORDER BY p.id LIMIT 100`, [category, category, `%${q}%`, `%${q}%`]));
});
router.get('/products/:id', id, valid, async (req, res) => {
  const [product] = await query(`${projection} WHERE p.id=? AND p.active=1`, [req.params.id]);
  if (!product) fail(404, 'Product not found.');
  const images = await query('SELECT path FROM product_images WHERE product_id=? ORDER BY position,id', [product.id]);
  const reviews = await query('SELECT r.id,r.rating,r.content,r.sentiment_score,r.sentiment_label,r.created_at,u.name FROM reviews r JOIN users u ON u.id=r.user_id WHERE product_id=? ORDER BY r.id DESC LIMIT 100', [product.id]);
  res.json({ ...product, images, reviews });
});
// Count distinct shared orders, not quantities: buying ten units is still one relationship.
router.get('/products/:id/recommendations', id, valid, async (req, res) => {
  const [current] = await query('SELECT category_id FROM products WHERE id=? AND active=1', [req.params.id]);
  if (!current) fail(404, 'Product not found.');
  const related = await query(`SELECT b.product_id,COUNT(DISTINCT a.order_id) strength
    FROM order_items a JOIN order_items b ON a.order_id=b.order_id AND b.product_id<>a.product_id
    JOIN orders o ON o.id=a.order_id JOIN products p ON p.id=b.product_id
    WHERE a.product_id=? AND o.status<>'cancelled' AND p.active=1 AND p.stock>0
    GROUP BY b.product_id ORDER BY strength DESC,b.product_id LIMIT 4`, [req.params.id]);
  const products = [];
  for (const row of related) {
    const [product] = await query(`${projection} WHERE p.id=?`, [row.product_id]);
    products.push({ ...product, strength: row.strength });
  }
  // Clearly label cold-start results so category matches are never represented as purchase evidence.
  res.json({ basis: products.length ? 'Frequently bought together' : 'More in this category', products: products.length ? products : await query(`${projection} WHERE p.category_id=? AND p.id<>? AND p.active=1 AND p.stock>0 ORDER BY p.id LIMIT 4`, [current.category_id, req.params.id]) });
});
router.post('/products/:id/reviews', auth, id, body('rating').isInt({ min: 1, max: 5 }).toInt(), text('content', 2000), valid, async (req, res) => {
  const [product] = await query('SELECT id FROM products WHERE id=? AND active=1', [req.params.id]);
  if (!product) fail(404, 'Product not found.');
  const score = sentiment.analyze(req.body.content).score;
  const label = score > 0 ? 'Positive' : score < 0 ? 'Negative' : 'Neutral';
  await query(`INSERT INTO reviews(user_id,product_id,rating,content,sentiment_score,sentiment_label)
    VALUES(?,?,?,?,?,?) ON DUPLICATE KEY UPDATE rating=VALUES(rating),content=VALUES(content),sentiment_score=VALUES(sentiment_score),sentiment_label=VALUES(sentiment_label)`, [req.user.id, req.params.id, req.body.rating, req.body.content, score, label]);
  res.status(201).json({ message: 'Review saved.', score, label });
});

// Every route below this point requires an authenticated database-backed identity.
router.use(auth);
router.get('/cart', async (req, res) => res.json(await cart(req.user.id)));
router.put('/cart/:id', id, quantity, valid, async (req, res) => {
  await transaction(async connection => {
    // Lock user first across all cart/checkout mutations so simultaneous tabs cannot lose changes.
    await query('SELECT id FROM users WHERE id=? FOR UPDATE', [req.user.id], connection);
    const [product] = await query('SELECT stock,active FROM products WHERE id=? FOR UPDATE', [req.params.id], connection);
    if (!product || !product.active) fail(404, 'Product is unavailable.');
    if (product.stock < req.body.quantity) fail(409, 'Requested quantity exceeds available stock.');
    await query('INSERT INTO cart_items(user_id,product_id,quantity) VALUES(?,?,?) ON DUPLICATE KEY UPDATE quantity=VALUES(quantity)', [req.user.id, req.params.id, req.body.quantity], connection);
  });
  res.json({ message: 'Cart updated.' });
});
router.delete('/cart/:id', id, valid, async (req, res) => {
  await transaction(async connection => {
    await query('SELECT id FROM users WHERE id=? FOR UPDATE', [req.user.id], connection);
    await query('DELETE FROM cart_items WHERE user_id=? AND product_id=?', [req.user.id, req.params.id], connection);
  });
  res.json({ message: 'Item removed.' });
});
router.get('/wishlist', async (req, res) => res.json(await query(`${projection} JOIN wishlists w ON w.product_id=p.id WHERE w.user_id=? AND p.active=1 ORDER BY p.id`, [req.user.id])));
router.put('/wishlist/:id', id, valid, async (req, res) => {
  const [product] = await query('SELECT id FROM products WHERE id=? AND active=1', [req.params.id]);
  if (!product) fail(404, 'Product not found.');
  await query('INSERT IGNORE INTO wishlists(user_id,product_id) VALUES(?,?)', [req.user.id, req.params.id]);
  res.json({ message: 'Saved to wishlist.' });
});
router.delete('/wishlist/:id', id, valid, async (req, res) => {
  await query('DELETE FROM wishlists WHERE user_id=? AND product_id=?', [req.user.id, req.params.id]);
  res.json({ message: 'Removed from wishlist.' });
});
router.post('/quote', body('coupon').optional().isString().trim().toUpperCase().isLength({ max: 40 }), valid, async (req, res) => {
  const items = await cart(req.user.id);
  const subtotal = items.reduce((sum, item) => sum + cents(item.price) * item.quantity, 0);
  const result = await discount(req.body.coupon || '', subtotal, req.user.id);
  res.json({ subtotal: money(subtotal), discount: money(result.amount), total: money(subtotal - result.amount) });
});
router.post('/checkout', text('address', 500), body('payment').equals('COD').withMessage('Select Cash on Delivery'),
  body('coupon').isString().trim().toUpperCase().isLength({ max: 40 }), body('requestKey').isUUID().withMessage('A valid checkout key is required'), valid, async (req, res) => {
    const result = await transaction(async connection => {
      await query('SELECT id FROM users WHERE id=? FOR UPDATE', [req.user.id], connection);
      // Idempotency is scoped to the customer; a retry returns the original order even after cart clearing.
      const [existing] = await query('SELECT id FROM orders WHERE user_id=? AND request_key=?', [req.user.id, req.body.requestKey], connection);
      if (existing) return existing;
      const items = await cart(req.user.id, connection);
      if (!items.length) fail(422, 'Your cart is empty.');
      let subtotal = 0;
      for (const item of items) {
        const [product] = await query('SELECT price,stock,active,name FROM products WHERE id=? FOR UPDATE', [item.product_id], connection);
        if (!product.active || product.stock < item.quantity) fail(409, `${item.name} has insufficient stock or is unavailable.`);
        item.price = product.price;
        item.name = product.name;
        subtotal += cents(product.price) * item.quantity;
      }
      const { amount, coupon } = await discount(req.body.coupon, subtotal, req.user.id, connection);
      const order = await query('INSERT INTO orders(user_id,request_key,subtotal,discount,total,coupon_id,address,payment) VALUES(?,?,?,?,?,?,?,?)', [req.user.id, req.body.requestKey, money(subtotal), money(amount), money(subtotal - amount), coupon?.id || null, req.body.address, 'COD'], connection);
      for (const item of items) {
        await query('INSERT INTO order_items(order_id,product_id,product_name,unit_price,quantity) VALUES(?,?,?,?,?)', [order.insertId, item.product_id, item.name, item.price, item.quantity], connection);
        await query('UPDATE products SET stock=stock-? WHERE id=?', [item.quantity, item.product_id], connection);
      }
      if (coupon) await query('UPDATE coupons SET used_count=used_count+1 WHERE id=?', [coupon.id], connection);
      await query('DELETE FROM cart_items WHERE user_id=?', [req.user.id], connection);
      return { id: order.insertId };
    });
    res.status(201).json(result);
  });
router.get('/orders', async (req, res) => res.json(await query('SELECT id,created_at,total,status FROM orders WHERE user_id=? ORDER BY id DESC', [req.user.id])));
router.get('/orders/:id', id, valid, async (req, res) => {
  const [order] = await query('SELECT * FROM orders WHERE id=? AND user_id=?', [req.params.id, req.user.id]);
  if (!order) fail(404, 'Order not found.');
  order.items = await query('SELECT product_name,unit_price,quantity FROM order_items WHERE order_id=?', [order.id]);
  res.json(order);
});
export default router;
