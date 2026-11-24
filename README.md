# NOVA Store

NOVA Store is a responsive electronics shop built with Flutter Web, Node.js, Express, and MySQL. It includes customer accounts, a shopping cart, coupons, Cash on Delivery orders, an admin dashboard, product recommendations, and review sentiment analysis.

## Requirements

- Flutter SDK (Dart 3.12 or compatible)
- Node.js 22+ with npm
- MySQL 8.0.16+ (MySQL 8.4 recommended)
- A modern web browser

## Setup (Windows)

1. Open `database/schema.sql` in MySQL Workbench and execute it to create the database and sample products.
2. In MySQL Workbench, run the following SQL using an administrator connection. Replace the example password with your own:

```sql
CREATE USER 'nova_app'@'127.0.0.1' IDENTIFIED BY 'YOUR_STRONG_PASSWORD';
GRANT SELECT, INSERT, UPDATE, DELETE ON nova_store.* TO 'nova_app'@'127.0.0.1';
```

3. From the `Deliverables` folder, create `backend/.env`:

```powershell
Copy-Item backend\.env.example backend\.env
notepad backend\.env
```

Set `DB_PASSWORD` to the password from step 2. Replace `SESSION_SECRET` with a random secret of at least 32 characters. To generate one in Windows PowerShell:

```powershell
$bytes = New-Object byte[] 48
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$rng.GetBytes($bytes)
$rng.Dispose()
[Convert]::ToBase64String($bytes)
```

4. Install dependencies, build Flutter Web, and start the server:

```powershell
Set-Location backend
npm.cmd ci
Set-Location ..\frontend
flutter pub get
flutter build web --no-web-resources-cdn
Set-Location ..\backend
npm.cmd start
```

Open **http://localhost:3000**. Press **Ctrl+C** to stop the server.

## Administrator Access

Register an account on the website. Then, as a MySQL administrator, run:

```sql
USE nova_store;
UPDATE users SET role = 'admin' WHERE email = 'your-email@example.com';
```

Replace the email with your registered address and refresh the website.

## Main Features

- Product catalog, categories, search, and detailed product pages
- Customer registration, login, profile, and wishlist
- Shopping cart, coupon discounts, and Cash on Delivery checkout
- Order history and order details
- Admin management of products, inventory, orders, users, and coupons
- Purchase-based recommendations and review sentiment analysis
- Password hashing, database-backed sessions, CSRF protection, server-side validation, and role-based access

Demo coupons: `NOVA10` (10% off orders of SAR 100+) and `SAVE50` (SAR 50 off orders of SAR 300+).

## Project Files

- `frontend/` — Flutter Web source and local assets
- `backend/` — Express API and database access
- `database/schema.sql` — Database schema and sample data
- `docs/` — Architecture diagram, ER diagram, and project report

**Note:** Payments are simulated using Cash on Delivery. Keep `backend/.env` private.
