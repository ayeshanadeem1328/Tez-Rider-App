# Tez Rider — Web Hosting & Deployment Guide

This guide describes how to build, deploy, and host the Tez Rider Flutter Web app, the Web Admin Portal, and the Web Vendor Portal.

---

## 1. Web Portals Directory Structure

- `web_admin_portal/`: Dedicated Admin Control Center (Single-Page App with Tailwind, Lucide, Chart.js, Supabase JS).
- `web_vendor_portal/`: Dedicated Merchant & Kitchen Portal (Single-Page App with live sound chimes, Kanban, menu editor, and add-on management).
- `web/`: Flutter Web client supporting customer browsing, checkout, order tracking, and AI assistant.

---

## 2. Serving Web Portals Locally

You can serve both portals with any lightweight static HTTP server:

```powershell
# Using Python
cd web_admin_portal
python -m http.server 8080

# Or using Node http-server
npx http-server -p 8080 --cors
```

Portal URLs:
- Admin Portal: `http://localhost:8080/web_admin_portal/index.html`
- Vendor Portal: `http://localhost:8080/web_vendor_portal/index.html`

---

## 3. Production Deployment (Vercel, Netlify, Cloudflare Pages)

Both portals can be deployed statically directly to Vercel, Netlify, or Cloudflare Pages.

### Vercel / Netlify Rewrite Rule for Single-Page Routing (`_redirects` / `vercel.json`):
```json
{
  "rewrites": [
    { "source": "/admin/:path*", "destination": "/web_admin_portal/index.html" },
    { "source": "/vendor/:path*", "destination": "/web_vendor_portal/index.html" },
    { "source": "/(.*)", "destination": "/index.html" }
  ]
}
```

---

## 4. Flutter Web Production Build

To build the Flutter Web application for production:

```bash
flutter build web --release --base-href "/"
```

Artifacts will be generated in `build/web/`.

---

## 5. Required Supabase Dashboard Configuration

In your Supabase project dashboard (`https://supabase.com/dashboard/project/arrqsvejrfdbacfwtpcc`):

1. **Authentication -> URL Configuration**:
   - Site URL: `https://your-domain.com`
   - Additional Redirect URLs:
     - `http://localhost:8080/*`
     - `tezrider://login-callback`
     - `https://your-domain.com/web_admin_portal/*`
     - `https://your-domain.com/web_vendor_portal/*`

2. **Storage Buckets**:
   - `delivery_proofs`: Ensure bucket exists (public read or authenticated read).
   - `prescriptions`: Authenticated access.
   - `documents`: Authenticated access.

3. **Database -> SQL Editor**:
   - Run `migrations/master_v2_migration.sql` to execute all additive tables, columns, and RPCs.
