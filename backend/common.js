import { body, param, validationResult } from 'express-validator';
import { query } from './config/db.js';

/** Raise a public, controlled HTTP error. Inputs are status and safe message;
 * throws an error consumed by the global handler so SQL details never reach users. */
export function fail(status, message) { throw Object.assign(new Error(message), { status }); }

/** Convert validation failures into one readable error. Receives Express request,
 * response, and next; continues only for valid input, enforcing every route's contract. */
export function valid(req, res, next) {
  const errors = validationResult(req);
  if (!errors.isEmpty()) return next(Object.assign(new Error(errors.array()[0].msg), { status: 422 }));
  next();
}

/** Build a reusable required text rule. Receives field and maximum length; returns
 * middleware that trims and bounds input for predictable storage and readable errors. */
export const text = (field, max = 255) => body(field).isString().withMessage(`${field} is required`).bail().trim().isLength({ min: 1, max }).withMessage(`${field} must contain 1-${max} characters`);
// Identifiers are validated before any database lookup to avoid coercion surprises.
export const id = param('id').isInt({ min: 1, max: 2147483647 }).withMessage('Invalid identifier').toInt();
// Passwords are bounded in UTF-8 bytes because bcrypt uses only the first 72 bytes.
export const password = body('password').isString().bail().isLength({ min: 10, max: 72 }).withMessage('Password must contain 10-72 characters').bail().custom(value => Buffer.byteLength(value, 'utf8') <= 72).withMessage('Password exceeds 72 UTF-8 bytes');
export const email = body('email').isEmail().withMessage('Enter a valid email address').bail().trim().toLowerCase().isLength({ max: 254 });

/** Reload the current user from MySQL on each protected request. Receives standard
 * middleware arguments; attaches a safe profile or rejects unauthenticated access.
 * Fresh database roles and session versions make promotion and password revocation effective. */
export async function auth(req, res, next) {
  const rows = await query('SELECT id,name,email,address,phone,role,session_version FROM users WHERE id=?', [req.session.userId || 0]);
  if (!rows.length || rows[0].session_version !== req.session.version) return fail(401, 'Please log in to continue.');
  req.user = rows[0];
  next();
}

/** Enforce admin role after authentication. Receives middleware arguments and
 * continues or rejects; this server-side check protects every administrative write. */
export function admin(req, res, next) {
  if (req.user.role !== 'admin') return fail(403, 'Administrator access required.');
  next();
}

/** Convert a DECIMAL string to integer halalas. Receives a stored amount and returns
 * an integer; all checkout arithmetic uses this to avoid floating-point currency drift. */
export function cents(value) { return Math.round(Number(value) * 100); }

/** Format integer halalas as a two-decimal database value. Receives an integer and
 * returns a decimal string, preserving exact SAR snapshots for historical orders. */
export function money(value) { return (value / 100).toFixed(2); }

/** Read the current user's priced cart. Inputs are user id and optional transaction
 * connection; returns joined records. The database supplies every price and stock value. */
export function cart(userId, connection) {
  return query(`SELECT c.product_id,c.quantity,p.name,p.description,p.price,p.stock,p.active,
    (SELECT path FROM product_images WHERE product_id=p.id ORDER BY position,id LIMIT 1) image
    FROM cart_items c JOIN products p ON p.id=c.product_id WHERE c.user_id=? ORDER BY p.id`, [userId], connection);
}

/** Validate a coupon and calculate a bounded discount. Inputs are code, subtotal in
 * halalas, user id and optional transaction connection; returns amount and coupon.
 * Locking during checkout serializes limited redemptions, including per-user limits. */
export async function discount(code, subtotal, userId, connection) {
  if (!code) return { amount: 0, coupon: null };
  const rows = await query(`SELECT * FROM coupons WHERE code=?${connection ? ' FOR UPDATE' : ''}`, [code], connection);
  const coupon = rows[0];
  if (!coupon || !coupon.active || Date.now() < new Date(coupon.starts_at).getTime() || Date.now() > new Date(coupon.ends_at).getTime() || coupon.used_count >= coupon.usage_limit || subtotal < cents(coupon.minimum_total)) fail(422, 'Coupon is inactive, expired, exhausted, or below its minimum spend.');
  const [usage] = await query('SELECT COUNT(*) count FROM orders WHERE user_id=? AND coupon_id=?', [userId, coupon.id], connection);
  if (usage.count >= coupon.per_user_limit) fail(422, 'Your coupon usage limit has been reached.');
  const amount = coupon.kind === 'percent' ? Math.floor(subtotal * Number(coupon.value) / 100) : cents(coupon.value);
  return { amount: Math.min(subtotal, amount), coupon };
}
