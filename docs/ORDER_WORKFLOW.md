# Order-to-Delivery Workflow (v3)

Customer → Vendor → automatic nearest Rider → Customer. Every status change is
validated in the database; the apps only call RPCs and render results.

## 1. Deploy

1. Supabase Dashboard → SQL Editor → paste and run
   `migrations/order_workflow_v3_migration.sql` (one transaction, additive,
   safe to re-run).
2. Optional: Database → Extensions → enable **pg_cron**, then re-run the
   migration. This adds a 1-minute sweeper that re-dispatches waiting orders.
   Without it, retries still happen whenever a rider sends a GPS heartbeat or
   goes online, and while a customer/vendor has the order open.
3. Each vendor should save a store location once (mobile: Store Settings; or
   simply allow location access when tapping **Mark as Ready** — the device
   location is saved if none exists). Orders cannot be matched to riders
   without a real pickup location.

## 2. Status lifecycle (`orders.order_status`)

| Status | Set by | Customer sees |
|---|---|---|
| `pending` | checkout | Order Placed |
| `accepted` | vendor RPC | Vendor Accepted |
| `preparing` | vendor RPC | Preparing Your Order |
| `ready_for_pickup` | vendor RPC | Ready for Pickup |
| `waiting_for_rider` | dispatcher | Finding a Rider |
| `rider_assigned` | rider accepts offer | Rider Assigned |
| `rider_at_vendor` | rider RPC | Rider Arrived at Vendor |
| `picked_up` → `on_the_way` | rider RPC | Order Picked Up → On the Way |
| `delivered` | OTP verification RPC | Delivered |
| `rejected` / `cancelled` / `delivery_exception` | vendor / customer / rider | shown with reason |

Legacy values (`placed`, `confirmed`, `ready`, `in_transit`) are still read.

## 3. Rider assignment

`tez_assign_nearest_rider` (server-side, row-locked):

- Eligible: role `rider`, approved, not blocked, **online**, available, GPS
  updated in the last 10 min, below the active-order limit, has not already
  declined/missed this order, has no other open offer.
- Ranking: riders within 5 km first, then up to 10 km; Haversine distance
  weighted by active load, small bonus for rating.
- Sends one offer at a time with a 60 s window. Declined/expired offers move
  to the next rider automatically. If nobody qualifies the order stays in
  `waiting_for_rider` and admins are alerted once.
- Unique partial indexes guarantee one open offer per order, one open offer
  per rider, and one accepted rider per order.

Tunable via `app_settings` (`setting_key` → `setting_value`):
`rider_search_radius_km` (5), `rider_search_max_radius_km` (10),
`rider_offer_timeout_seconds` (60), `rider_location_max_age_minutes` (10),
`rider_max_active_orders` (1), `pickup_arrival_radius_km` (1; 0 disables the
"Reached Pickup Location" distance check).

## 4. End-to-end test script

Use three accounts on separate devices/emulators with location enabled
(emulators: set a location in the emulator's extended controls).

1. **Rider**: log in → stays Online. The dashboard warns if GPS is unavailable.
2. **Customer**: add items from one vendor → checkout (use current location or
   pick on the map) → Place Order. The tracking screen opens with
   *Order Placed — Waiting for vendor confirmation*.
3. **Vendor** (web portal or mobile): new order appears with a sound/alert →
   **Accept** → customer timeline updates live to *Vendor Accepted*.
4. Vendor → **Start Preparing** → **Mark as Ready** (allow location).
   Customer sees *Ready for Pickup* then *Finding a Rider*.
5. **Rider**: a request card appears with a countdown, distances and
   estimated earning → **Accept**. Customer sees rider name, phone and the
   delivery OTP; vendor sees *Rider on the way*.
   - Also test **Decline** / letting it expire: the next rider is offered.
6. Rider → **Reached Pickup Location** (within 1 km of the store) →
   **Picked Up Order**. Customer map shows the rider moving with a route ETA.
7. Rider → **Take Delivery Photo & Verify OTP** → enter the customer's OTP.
   Order becomes *Delivered*; rider is available again.
8. Negative checks: vendor cannot Mark Ready before Accept; a wrong OTP is
   rejected with attempts remaining; a customer can cancel only while
   *pending*; a second rider cannot accept an order already taken.

---

# Personal Errands & Custom Requests (v2)

## Deploy
1. Run `migrations/order_workflow_v3_migration.sql` first (the errands migration reuses its helpers).
2. Run `migrations/personal_errands_v2_migration.sql`. It creates the **private** Storage bucket
   `errand-images` (JPG/PNG/WEBP, 5 MB). If your project blocks bucket creation from SQL, create a
   private bucket with that name in Storage and re-run.

## Flow
| Status | Meaning |
|---|---|
| `REQUESTED` | Submitted; customer chooses a rider or auto-selects |
| `AWAITING_RIDER_ACCEPTANCE` | One rider has 60 s to accept; on decline/timeout the next best rider is asked automatically |
| `ACCEPTED` | Rider assigned; price confirmed; customer receives the errand OTP |
| `ON_THE_WAY_TO_PICKUP` → `ITEM_COLLECTED` | Pickup photo required |
| `IN_PROGRESS` → `ON_THE_WAY_TO_DESTINATION` | Task / shopping, then delivery |
| `COMPLETED` | Delivery photo + receipt (shopping) + customer OTP verified on the server |
| `CANCELLED` | Customer (before collection) or admin |

- Riders only see errands offered or assigned to them (no broadcast).
- Charges are recalculated on the server at submission (same formula as the app estimate)
  and marked **Estimated** until a rider accepts (**Confirmed**). The shopping budget is never
  part of commission or rider earnings.
- "Keep waiting" lets the system assign the first rider who becomes available.

## Test script
1. Rider online with GPS. Customer → Personal Errands → Market Shopping → add 2 items and a
   budget → add 2 pictures → choose shop + delivery locations with contacts → Review → Confirm.
2. Rider list appears with distance/ETA → **Choose** a rider (or **Auto-select**).
3. Rider sees the errand card (countdown, items, pictures) → **Decline**: the customer screen
   switches to the next rider automatically (needs a second online rider) or offers *Keep waiting*.
4. Rider **Accept** → customer tracking shows the rider and the errand OTP.
5. Rider: Start Heading to Pickup → pickup photo → Start Errand → Head to Destination →
   completion sheet: delivery photo + receipt + OTP → Completed; rider is available again.
6. Negative checks: completing without a receipt (shopping) or with a wrong OTP is rejected;
   the customer cannot cancel after collection; a non-offered rider cannot accept.
