import 'dotenv/config';
import mysql from 'mysql2/promise';

// One bounded pool reuses connections; credentials come only from the environment.
export const pool = mysql.createPool({
  host: process.env.DB_HOST || '127.0.0.1', port: Number(process.env.DB_PORT || 3306),
  user: process.env.DB_USER, password: process.env.DB_PASSWORD,
  database: process.env.DB_NAME || 'nova_store', connectionLimit: 8,
  decimalNumbers: false, timezone: 'Z', charset: 'utf8mb4',
});
// Driver date parsing and MySQL TIMESTAMP conversion must agree on UTC, even when
// the Windows database host uses a different timezone. The initialization query
// is queued before application statements on every newly established connection.
pool.on('connection', connection => connection.query("SET time_zone = '+00:00'"));

/** Execute a prepared statement with bound values on the pool or a transaction.
 * Inputs are SQL, its values, and an optional connection. Returns rows or a write
 * result. Centralizing execution keeps database access consistent and injectable values safe. */
export async function query(sql, values = [], connection = pool) {
  const [rows] = await connection.execute(sql, values); // The driver binds data separately from SQL.
  return rows;
}

/** Run an async callback atomically on a dedicated connection. The callback receives
 * that connection and returns its result; any failure rolls back all writes. This
 * helper supports checkout, inventory, and image updates without partial records. */
export async function transaction(action) {
  const connection = await pool.getConnection(); // A transaction must retain one connection.
  try {
    await connection.beginTransaction();
    const result = await action(connection);
    await connection.commit();
    return result;
  } catch (error) {
    await connection.rollback();
    throw error;
  } finally {
    connection.release(); // Failed requests must not exhaust the bounded pool.
  }
}
