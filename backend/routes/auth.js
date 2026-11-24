import { Router } from 'express';
import bcrypt from 'bcryptjs';
import { body } from 'express-validator';
import { rateLimit } from 'express-rate-limit';
import { query } from '../config/db.js';
import { auth, email, password, text, valid, fail } from '../common.js';

/** Assemble authentication routes with the server's CSRF generator. Receives that
 * function and returns a router. Session regeneration rotates both identity and token. */
export default function authRoutes(generateToken) {
  const router = Router();
  // Failed attempts consume a bounded IP budget; successful logins are removed.
  const limit = rateLimit({ windowMs: 15 * 60 * 1000, limit: 10, skipSuccessfulRequests: true,
    standardHeaders: 'draft-8', legacyHeaders: false, message: { error: 'Too many attempts. Try again in 15 minutes.' } });
  const profile = [text('name', 100), text('address', 500), body('phone').matches(/^\+?[0-9 ()-]{7,20}$/).withMessage('Enter a valid phone number')];

  // Registration accepts no role; the database default always creates a customer.
  router.post('/register', limit, ...profile, email, password,
    body('confirmPassword').custom((value, { req }) => value === req.body.password).withMessage('Passwords must match'), valid,
    async (req, res) => {
      const { name, email, password, address, phone } = req.body;
      const hash = await bcrypt.hash(password, 12); // Salted adaptive hashing protects stored credentials.
      await query('INSERT INTO users(name,email,password_hash,address,phone) VALUES(?,?,?,?,?)', [name, email, hash, address, phone]);
      res.status(201).json({ message: 'Account created. Please log in.' });
    });
  // Generic errors reveal neither account existence nor password details.
  router.post('/login', limit, email, body('password').isString().isLength({ min: 1, max: 72 }), valid, async (req, res) => {
    const [user] = await query('SELECT * FROM users WHERE email=?', [req.body.email]);
    const hash = user?.password_hash || '$2b$12$KIXxTKxA8fMwnE.Y57Mp4uET8IkGbNUKWj6tUt1p3xlf8O2JOUzjW';
    const correct = await bcrypt.compare(req.body.password, hash); // Dummy comparison reduces account timing differences.
    if (!user || !correct) fail(401, 'Invalid email or password.');
    await new Promise((resolve, reject) => req.session.regenerate(error => error ? reject(error) : resolve()));
    req.session.userId = user.id;
    req.session.version = user.session_version;
    const csrfToken = generateToken(req); // New session gets a new token; old tokens cannot authenticate writes.
    res.json({ csrfToken });
  });
  // Identity is always restored from the session and a fresh database lookup.
  router.get('/me', auth, (req, res) => res.json({ user: req.user }));
  router.post('/logout', async (req, res) => {
    await new Promise((resolve, reject) => req.session.destroy(error => error ? reject(error) : resolve()));
    res.clearCookie('nova.sid', { httpOnly: true, sameSite: 'lax', secure: process.env.NODE_ENV === 'production' });
    res.json({ message: 'You are logged out.' });
  });
  // Profile writes are scoped to the session user, never to a body-supplied owner.
  router.patch('/profile', auth, ...profile, valid, async (req, res) => {
    await query('UPDATE users SET name=?,address=?,phone=? WHERE id=?', [req.body.name, req.body.address, req.body.phone, req.user.id]);
    res.json({ message: 'Profile updated.' });
  });
  router.patch('/password', auth, limit, password,
    body('oldPassword').isString().isLength({ min: 1, max: 72 }),
    body('confirmPassword').custom((value, { req }) => value === req.body.password).withMessage('Passwords must match'), valid,
    async (req, res) => {
      const [user] = await query('SELECT password_hash FROM users WHERE id=?', [req.user.id]);
      if (!await bcrypt.compare(req.body.oldPassword, user.password_hash)) fail(422, 'Current password is incorrect.');
      // Versioning revokes every old session, including this browser, after a password change.
      await query('UPDATE users SET password_hash=?,session_version=session_version+1 WHERE id=?', [await bcrypt.hash(req.body.password, 12), req.user.id]);
      await new Promise((resolve, reject) => req.session.destroy(error => error ? reject(error) : resolve()));
      res.clearCookie('nova.sid');
      res.json({ message: 'Password changed. Please log in again.' });
    });
  return router;
}
