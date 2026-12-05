-- ==============================================================================
-- TEZ RIDER — CHECK: why the rider app does not show the rider's order
-- Read only. Run in SQL Editor (without RLS) and send a screenshot.
-- ==============================================================================
SELECT 'account' AS kind, u.id::TEXT AS id, u.role AS status, u.email AS info,
       (SELECT count(*) FROM public.orders o WHERE o.rider_id = u.id)::TEXT AS extra
  FROM public.users u
 WHERE lower(u.email) = lower('TezRider@gmail.com')
UNION ALL
SELECT 'login', a.id::TEXT, 'auth user', a.email, NULL
  FROM auth.users a
 WHERE lower(a.email) = lower('TezRider@gmail.com')
UNION ALL
SELECT 'order', o.id::TEXT, o.order_status::TEXT,
       'rider_id ' || COALESCE(o.rider_id::TEXT, '-') ||
       CASE WHEN o.rider_arrived_customer_at IS NULL THEN ' · not arrived' ELSE ' · arrived' END,
       CASE WHEN EXISTS (SELECT 1 FROM public.delivery_otps d WHERE d.order_id = o.id AND d.used_at IS NULL)
            THEN 'OTP ready' ELSE 'no OTP' END
  FROM public.orders o
 WHERE o.id = 89
ORDER BY 1, 2;
