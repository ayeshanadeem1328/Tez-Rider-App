# Tez Rider app structure (MVC with GetX)

The Flutter app (`lib/`) follows Model–View–Controller with a separate data layer.

| Layer | Folder | Contains | Must not contain |
|---|---|---|---|
| Model | `lib/models/` | Data classes (`ProductModel`, `OrderShare`) and pure rules (`CheckoutMath`) | Flutter widgets, Supabase calls |
| Data / services | `lib/services/` | Supabase queries and RPCs, HTTP (routing, geocoding), pure helpers (`DeliveryPricingService`, `ComplementaryMatcher`) | Widgets, navigation |
| Controller | `lib/controllers/` | Screen state (`Rx` values) and actions (`CheckoutController.placeOrder`) | Layout code, `BuildContext` |
| View | `lib/screens/` | One screen per file: builds the page from section widgets and forwards taps to the controller | Database calls, business rules |
| View parts | `lib/widgets/<feature>/` | Reusable sections and cards (`widgets/checkout/checkout_summary_card.dart`) | Database calls |

Shared app code lives in `lib/core/` (translations, presentation helpers, feature flags), `lib/theme/`, `lib/routes/` and `lib/middleware/`.

## Rules for new or changed screens
1. **Screens stay small.** Aim for under about 300 lines. Split big pages into section widgets under `lib/widgets/<feature>/`.
2. **No database calls in views.** Put them in a service (`lib/services/<feature>_service.dart`) and call it from a controller.
3. **Rules are pure and tested.** Money, distance, eligibility and matching logic goes in a model or service with no Flutter imports, with a test in `test/`.
4. **One controller per screen or feature.** Register it with `Get.put(..., tag:)` in the screen and delete it in `dispose`, or share a permanent one (for example `CartController`).
5. **Database changes** go in `migrations/<topic>_migration.sql`. They must be additive and safe to run more than once.

## Reference example: Checkout
- View: `screens/customer/enhanced_checkout_screen.dart` (layout only)
- Sections: `widgets/checkout/`
  - `checkout_contact_section.dart`
  - `delivery_options_card.dart`
  - `checkout_medicine_section.dart`
  - `checkout_coupon_section.dart`
  - `available_coupons_list.dart`
  - `checkout_speed_section.dart`
  - `checkout_summary_card.dart`
  - `multi_vendor_prompt.dart`
- Controller: `controllers/checkout_controller.dart`
- Data: `services/checkout_service.dart` and `services/delivery_pricing_service.dart`
- Rules: `models/checkout_models.dart` (`CheckoutMath`), tested in `test/checkout_math_test.dart`

## Screens still to convert (largest first)

| Screen | Lines | Notes |
|---|---|---|
| `screens/rider_dashboard.dart` | about 1,750 | controller already exists (`RiderController`); earnings tab moved to `widgets/rider/rider_earnings_tab.dart` (`RiderEarningsTab`, `RiderMetricTile`); home, map and profile tabs still inline |
| `screens/vendor_dashboard.dart` | about 1,340 | Eid/holiday busy mode moved to `widgets/vendor/vendor_tailor_busy_card.dart` (`VendorTailorBusyCard`) |
| `screens/customer_dashboard.dart` | about 1,110 | about 12 database calls in the view |
| `screens/customer/personal_errands_screen.dart` | about 1,100 | |
| `screens/customer/tailoring_screen.dart` | about 1,000 | |
| `screens/customer/order_tracking_screen.dart` | about 1,000 | |
| `screens/vendor/vendor_addons_screen.dart` | | about 19 database calls in the view |
| `screens/chat_rooms_screen.dart` | | about 15 database calls in the view |
