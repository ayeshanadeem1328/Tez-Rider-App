-- ==============================================================================
-- TEZ RIDER — PHARMACY: NO PRESCRIPTION UPLOAD / REVIEW
-- ------------------------------------------------------------------------------
-- Tez Rider does not collect prescription photos or review them. Medicine
-- orders use the customer's responsibility declaration only
-- (orders/vendor_orders.customer_declaration_accepted + declaration_accepted_at).
--
-- The app no longer creates prescription-gated orders. This releases open
-- orders that were still waiting for a prescription review, so stores can
-- accept them. Finished orders and all history are left untouched, and no
-- table or file is deleted (old prescriptions rows / bucket stay for records).
-- Safe to run more than once.
-- ==============================================================================

-- Open store orders waiting for a prescription → normal pending orders.
UPDATE public.vendor_orders
   SET status = 'pending'
 WHERE lower(COALESCE(status, '')) = 'pending_prescription';

UPDATE public.vendor_orders
   SET requires_prescription = FALSE
 WHERE COALESCE(requires_prescription, FALSE) = TRUE
   AND public.tez_norm_vendor_status(status) IN ('pending', 'accepted', 'preparing', 'ready');

-- Open master orders no longer wait for a prescription decision.
UPDATE public.orders
   SET has_prescription_items = FALSE,
       prescription_status = 'none'
 WHERE (COALESCE(has_prescription_items, FALSE) = TRUE
        OR lower(COALESCE(prescription_status, 'none')) IN ('pending', 'pending_verification'))
   AND public.tez_norm_status(order_status)
       NOT IN ('delivered', 'completed', 'cancelled', 'rejected', 'refunded');
