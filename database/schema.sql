-- NOVA Store: import once into a new MySQL 8.0.16+ database. No accounts or passwords are seeded.
-- UTF-8 supports international customer names; InnoDB supplies transactions and row locks.
CREATE DATABASE IF NOT EXISTS nova_store CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE nova_store;
SET time_zone = '+00:00';

-- Unique email is enforced even when registrations race. Session versions revoke old logins.
CREATE TABLE users (
 id INT PRIMARY KEY AUTO_INCREMENT,
 name VARCHAR(100) NOT NULL,
 email VARCHAR(254) NOT NULL UNIQUE,
 password_hash VARCHAR(255) NOT NULL,
 address VARCHAR(500) NOT NULL,
 phone VARCHAR(20) NOT NULL,
 role ENUM('customer','admin') NOT NULL DEFAULT 'customer',
 session_version INT NOT NULL DEFAULT 1,
 created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

-- Categories are independent records rather than repeated names in every product.
CREATE TABLE categories (
 id INT PRIMARY KEY AUTO_INCREMENT,
 name VARCHAR(80) NOT NULL UNIQUE
) ENGINE=InnoDB;
CREATE TABLE products (
 id INT PRIMARY KEY AUTO_INCREMENT,
 category_id INT NOT NULL,
 name VARCHAR(120) NOT NULL,
 description TEXT NOT NULL,
 price DECIMAL(10,2) NOT NULL CHECK(price>0),
 stock INT NOT NULL DEFAULT 0 CHECK(stock>=0),
 active BOOLEAN NOT NULL DEFAULT TRUE,
 FOREIGN KEY(category_id) REFERENCES categories(id),
 INDEX catalog_filter(category_id,active),
 INDEX catalog_name(name)
) ENGINE=InnoDB;
-- Multiple ordered images form a one-to-many gallery; product archiving preserves references.
CREATE TABLE product_images (
 id INT PRIMARY KEY AUTO_INCREMENT,
 product_id INT NOT NULL,
 path VARCHAR(255) NOT NULL,
 position INT NOT NULL DEFAULT 0,
 FOREIGN KEY(product_id) REFERENCES products(id),
 INDEX gallery(product_id,position)
) ENGINE=InnoDB;
-- Composite keys allow one cart row, wishlist entry, and review per customer/product pair.
CREATE TABLE cart_items (
 user_id INT NOT NULL,
 product_id INT NOT NULL,
 quantity INT NOT NULL CHECK(quantity BETWEEN 1 AND 999),
 PRIMARY KEY(user_id,product_id),
 FOREIGN KEY(user_id) REFERENCES users(id),
 FOREIGN KEY(product_id) REFERENCES products(id)
) ENGINE=InnoDB;
CREATE TABLE wishlists (
 user_id INT NOT NULL,
 product_id INT NOT NULL,
 PRIMARY KEY(user_id,product_id),
 FOREIGN KEY(user_id) REFERENCES users(id),
 FOREIGN KEY(product_id) REFERENCES products(id)
) ENGINE=InnoDB;
CREATE TABLE reviews (
 id INT PRIMARY KEY AUTO_INCREMENT,
 user_id INT NOT NULL,
 product_id INT NOT NULL,
 rating INT NOT NULL CHECK(rating BETWEEN 1 AND 5),
 content TEXT NOT NULL,
 sentiment_score INT NOT NULL,
 sentiment_label ENUM('Positive','Neutral','Negative') NOT NULL,
 created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
 UNIQUE(user_id,product_id),
 FOREIGN KEY(user_id) REFERENCES users(id),
 FOREIGN KEY(product_id) REFERENCES products(id)
) ENGINE=InnoDB;
-- Coupons retain a usage counter protected by FOR UPDATE during checkout.
CREATE TABLE coupons (
 id INT PRIMARY KEY AUTO_INCREMENT,
 code VARCHAR(40) NOT NULL UNIQUE,
 kind ENUM('percent','fixed') NOT NULL,
 value DECIMAL(10,2) NOT NULL CHECK(value>0),
 minimum_total DECIMAL(10,2) NOT NULL DEFAULT 0 CHECK(minimum_total>=0),
 usage_limit INT NOT NULL CHECK(usage_limit>0),
 per_user_limit INT NOT NULL DEFAULT 1 CHECK(per_user_limit>0),
 used_count INT NOT NULL DEFAULT 0 CHECK(used_count>=0),
 active BOOLEAN NOT NULL DEFAULT TRUE,
 starts_at DATETIME NOT NULL,
 ends_at DATETIME NOT NULL,
 CHECK(ends_at>starts_at),
 CHECK(kind<>'percent' OR value<=100)
) ENGINE=InnoDB;
-- Order amounts and addresses are historical snapshots. A per-user UUID prevents duplicate placement.
CREATE TABLE orders (
 id INT PRIMARY KEY AUTO_INCREMENT,
 user_id INT NOT NULL,
 request_key CHAR(36) NOT NULL,
 subtotal DECIMAL(12,2) NOT NULL CHECK(subtotal>=0),
 discount DECIMAL(12,2) NOT NULL,
 total DECIMAL(12,2) NOT NULL,
 coupon_id INT NULL,
 address VARCHAR(500) NOT NULL,
 payment ENUM('COD') NOT NULL DEFAULT 'COD',
 status ENUM('pending','processing','shipped','delivered','cancelled') NOT NULL DEFAULT 'pending',
 created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
 CHECK(discount>=0 AND discount<=subtotal),
 CHECK(total=subtotal-discount),
 UNIQUE(user_id,request_key),
 FOREIGN KEY(user_id) REFERENCES users(id),
 FOREIGN KEY(coupon_id) REFERENCES coupons(id),
 INDEX order_history(user_id,created_at),
 INDEX coupon_uses(user_id,coupon_id)
) ENGINE=InnoDB;
-- Intentional name/price snapshots prevent later catalog edits from changing an invoice.
CREATE TABLE order_items (
 id INT PRIMARY KEY AUTO_INCREMENT,
 order_id INT NOT NULL,
 product_id INT NOT NULL,
 product_name VARCHAR(120) NOT NULL,
 unit_price DECIMAL(10,2) NOT NULL CHECK(unit_price>0),
 quantity INT NOT NULL CHECK(quantity>0),
 UNIQUE(order_id,product_id),
 FOREIGN KEY(order_id) REFERENCES orders(id),
 FOREIGN KEY(product_id) REFERENCES products(id),
 INDEX co_occurrence(product_id,order_id)
) ENGINE=InnoDB;
-- This is the persistent session adapter's documented schema; expired rows are pruned by the store.
CREATE TABLE sessions (
 session_id VARCHAR(128) COLLATE utf8mb4_bin NOT NULL PRIMARY KEY,
 expires INT UNSIGNED NOT NULL,
 data MEDIUMTEXT COLLATE utf8mb4_bin,
 INDEX session_expiry(expires)
) ENGINE=InnoDB;

-- Fictional NOVA products and original local illustrations avoid external asset dependencies.
INSERT INTO categories(name) VALUES('Audio'),('Gaming'),('Computer Accessories'),('Smart Home');
INSERT INTO products(category_id,name,description,price,stock) VALUES
 (1,'NOVA Air Pro','Wireless over-ear headphones with soft memory-foam cushions, active noise cancellation and up to 40 hours of listening. Includes USB-C charging cable and a compact travel case.',449.00,25),
 (1,'NOVA Pulse Mini','Compact wireless speaker with rich room-filling audio, splash-resistant enclosure and 12-hour battery. Pair two speakers for a wider soundstage.',189.00,30),
 (2,'NOVA Type 75','Compact mechanical keyboard with tactile switches, adjustable cyan backlighting, detachable USB-C cable and a durable aluminum top plate.',329.00,20),
 (2,'NOVA Glide','Lightweight gaming mouse with a precise optical sensor, six programmable buttons and comfortable sculpted grip. Wired USB connection for reliable play.',159.00,40),
 (2,'NOVA Orbit Pad','Wireless game controller with responsive triggers, textured grips and USB-C charging. Compatible with browser games supporting the standard Gamepad API.',249.00,18),
 (3,'NOVA Link 7','Seven-port USB-C hub with HDMI, card reader and USB-A connectivity. An aluminum enclosure keeps your desk clean and your everyday accessories connected.',219.00,24),
 (4,'NOVA View','Indoor smart camera with 1080p recording, wide-angle lens and a privacy shutter. Includes a swivel stand and USB power cable.',279.00,16),
 (4,'NOVA Halo','Minimal desk light with adjustable brightness, warm and cool color modes and touch controls. A small footprint brings comfortable lighting to any workspace.',199.00,22);
INSERT INTO product_images(product_id,path,position) VALUES
 (1,'assets/assets/products/headphones.png',0),(1,'assets/assets/products/headphones_side.png',1),
 (2,'assets/assets/products/speaker.png',0),(2,'assets/assets/products/speaker_side.png',1),
 (3,'assets/assets/products/keyboard.png',0),(3,'assets/assets/products/keyboard_side.png',1),
 (4,'assets/assets/products/mouse.png',0),(4,'assets/assets/products/mouse_side.png',1),
 (5,'assets/assets/products/controller.png',0),(5,'assets/assets/products/controller_side.png',1),
 (6,'assets/assets/products/hub.png',0),(6,'assets/assets/products/hub_side.png',1),
 (7,'assets/assets/products/camera.png',0),(7,'assets/assets/products/camera_side.png',1),
 (8,'assets/assets/products/lamp.png',0),(8,'assets/assets/products/lamp_side.png',1);
-- Broad demo dates are explicit and can be changed by the administrator; no fabricated purchases are seeded.
INSERT INTO coupons(code,kind,value,minimum_total,usage_limit,per_user_limit,starts_at,ends_at) VALUES
 ('NOVA10','percent',10,100,1000,2,'2026-01-01','2030-12-31'),
 ('SAVE50','fixed',50,300,500,1,'2026-01-01','2030-12-31');
