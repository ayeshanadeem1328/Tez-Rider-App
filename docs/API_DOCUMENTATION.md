# Tez Rider — API & RPC Documentation (v2)

This document details all new and upgraded database RPCs, REST tables, payloads, and security policies implemented across Tez Rider.

---

## 1. Add-ons & Meal Customizations (Phase 3)

### `validate_and_quote_cart`
- **Purpose**: Recalculates cart subtotals and verifies add-ons server-side before checkout to prevent client tampering.
- **Parameters**:
  - `p_items` (JSONB): Array of item objects containing `product_id`, `quantity`, and `addons` list.
- **Returns**: `JSONB` containing `valid`, `subtotal`, `addons_total`, `delivery_fee`, `tax`, `grand_total`, and `items`.

### `addon_groups` & `addon_options` Tables
- **`addon_groups`**: `id`, `name`, `description`, `vendor_id`, `is_required`, `min_selections`, `max_selections`.
- **`addon_options`**: `id`, `group_id`, `name`, `price`, `is_available`.
- **`order_items`**: Extended with snapshot columns `selected_addons JSONB` and `addons_total NUMERIC`.

---

## 2. Proof of Delivery & Anti-Fraud Security (Phase 2)

### `accept_order_for_delivery`
- **Purpose**: Called by rider when taking possession of the order. Automatically generates a 6-digit OTP, computes its SHA-256 hash, stores it with expiry, and notifies the customer.
- **Parameters**: `p_order_id BIGINT`, `p_rider_id BIGINT`.
- **Returns**: `JSONB` (`success: true, message: "Order accepted. OTP issued."`).

### `verify_order_delivery_otp`
- **Purpose**: Doorstep delivery completion. Verifies that the submitted OTP matches the hashed secret, validates that device photo and GPS coordinates are recorded, checks mock location flags, and marks order `delivered`.
- **Parameters**:
  - `p_order_id` (BIGINT)
  - `p_rider_id` (BIGINT)
  - `p_otp` (TEXT)
  - `p_photo_url` (TEXT)
  - `p_lat` (DOUBLE PRECISION)
  - `p_lng` (DOUBLE PRECISION)
  - `p_device_timestamp` (TEXT)
  - `p_accuracy` (DOUBLE PRECISION, optional)
  - `p_is_mocked` (BOOLEAN, optional)
- **Returns**: `JSONB` with verification status or remaining attempts count.

### `resend_delivery_otp`
- **Purpose**: Rate-limited OTP resend to customer via SMS and in-app alert.
- **Parameters**: `p_order_id BIGINT`.

### `report_delivery_exception`
- **Purpose**: Handles unreachable customers without marking the order delivered. Audits photo and GPS telemetry for manual administrator review.
- **Parameters**: `p_order_id BIGINT`, `p_rider_id BIGINT`, `p_reason TEXT`, `p_photo_url TEXT`, `p_lat DOUBLE PRECISION`, `p_lng DOUBLE PRECISION`.

---

## 3. Administration & Web Portals (Phase 5 & 6)

### `admin_review_vendor`
- **Purpose**: Approve or reject merchant onboarding applications with audit trail logging and vendor notifications.
- **Parameters**: `p_vendor_id BIGINT`, `p_approved BOOLEAN`, `p_reason TEXT`, `p_admin_email TEXT`.

### `admin_toggle_user_block`
- **Purpose**: Suspend or reactivate a customer, rider, or vendor account with audit logging and instant notification.
- **Parameters**: `p_user_id BIGINT`, `p_blocked BOOLEAN`, `p_reason TEXT`, `p_admin_email TEXT`.

### `get_admin_dashboard_metrics`
- **Purpose**: Computes platform gross volume, delivered orders, active fleet, and order distribution on the server side.

### `get_vendor_analytics`
- **Purpose**: Generates kitchen performance metrics, gross revenue, and top 5 best-selling items for a specific vendor.
- **Parameters**: `p_vendor_id BIGINT`.

---

## 4. Backend Security & Rate Limiting (Phase 8)

### `proxy_ai_completion`
- **Purpose**: Proxies Groq AI completion requests inside PostgreSQL, keeping the API key completely hidden from client inspection and enforcing per-user rate limits (30 req/min).
- **Parameters**: `p_prompt TEXT`, `p_system_prompt TEXT`.
