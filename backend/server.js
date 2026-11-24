import 'dotenv/config';
import express from 'express';
import session from 'express-session';
import MySQLStoreFactory from 'express-mysql-session';
import helmet from 'helmet';
import { csrfSync } from 'csrf-sync';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { pool, query } from './config/db.js';
import authRoutes from './routes/auth.js';
import shopRoutes from './routes/shop.js';
import adminRoutes from './routes/admin.js';

// Reject placeholder secrets before accepting traffic; local cookies still use HttpOnly.
if (!process.env.SESSION_SECRET || process.env.SESSION_SECRET.length < 32 || process.env.SESSION_SECRET.startsWith('REPLACE')) throw new Error('Configure a random SESSION_SECRET of at least 32 characters.');
const app = express();
const production = process.env.NODE_ENV === 'production';
app.disable('x-powered-by');
if (process.env.TRUST_PROXY === '1') app.set('trust proxy', 1); // Trust only an explicitly configured reverse proxy.
// Flutter CanvasKit requires WebAssembly and its generated bootstrap uses inline setup.
app.use(helmet({ contentSecurityPolicy: { directives: {
  defaultSrc: ["'self'"], scriptSrc: ["'self'", "'unsafe-inline'", "'wasm-unsafe-eval'"],
  styleSrc: ["'self'", "'unsafe-inline'"], imgSrc: ["'self'", 'data:', 'blob:'],
  connectSrc: ["'self'"], workerSrc: ["'self'", 'blob:'], fontSrc: ["'self'", 'data:'],
  objectSrc: ["'none'"], baseUri: ["'self'"], frameAncestors: ["'none'"], upgradeInsecureRequests: production ? [] : null,
} }, strictTransportSecurity: production }));
app.use(express.json({ limit: '64kb' })); // Bound JSON input and reject malformed bodies centrally.
const MySQLStore = MySQLStoreFactory(session);
const store = new MySQLStore({ createDatabaseTable: false, clearExpired: true }, pool);
app.use(session({ name: 'nova.sid', secret: process.env.SESSION_SECRET, store,
  resave: false, saveUninitialized: false,
  cookie: { httpOnly: true, sameSite: 'lax', secure: production, maxAge: 2 * 60 * 60 * 1000 },
}));
const { generateToken, csrfSynchronisedProtection } = csrfSync({ getTokenFromRequest: req => req.headers['x-csrf-token'] });
app.use('/api', (req, res, next) => { res.set('Cache-Control', 'no-store'); next(); }); // Authentication data must not be cached.
app.get('/api/session', (req, res) => res.json({ csrfToken: generateToken(req) })); // Bootstraps anonymous and restored browser sessions.
app.use('/api', csrfSynchronisedProtection); // Every unsafe method, including login, requires a synchronizer token.
app.use('/api/auth', authRoutes(generateToken));
app.use('/api', shopRoutes);
app.use('/api/admin', adminRoutes);
app.use('/api', (req, res) => res.status(404).json({ error: 'API endpoint not found.' }));
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../frontend/build/web');
app.use(express.static(root)); // API and compiled frontend share cookies and one origin.
app.get('/{*route}', (req, res, next) => res.sendFile(path.join(root, 'index.html'), error => error && next(error))); // Flutter handles deep links after refresh.
// Public errors explain recoverable failures; logs retain a code without leaking query text or credentials.
app.use((error, req, res, next) => {
  const status = error.code === 'EBADCSRFTOKEN' ? 403 : error.code === 'ER_DUP_ENTRY' ? 409 : error.status || 500;
  if (status >= 500) console.error('Request failed:', error.code || error.name);
  res.status(status).json({ error: error.code === 'EBADCSRFTOKEN' ? 'Security token expired. Refresh and try again.' : error.code === 'ER_DUP_ENTRY' ? 'That record already exists.' : status >= 500 ? 'The service could not complete your request.' : error.message });
});
await query('SELECT 1'); // Fail fast rather than starting a storefront without its required database.
const server = app.listen(Number(process.env.PORT || 3000), '127.0.0.1', () => console.log(`NOVA Store: http://localhost:${process.env.PORT || 3000}`));
/** Close owned resources on termination. No input or return value; stops the server,
 * session cleanup timer and pool so repeatable local demonstrations shut down cleanly. */
async function stop() { server.close(); await store.close(); await pool.end(); }
process.on('SIGTERM', stop);
process.on('SIGINT', stop);
