class FeatureFlags {
  static bool useWebAdminPortal = true;

  static bool useWebVendorPortal = true;

  static bool enforceProofOfDelivery = true;

  static bool enableCartAddons = true;

  static bool enableAppWideVoice = true;

  static bool useAiProxy = true;

  /// TEMPORARY. While the `tezrider-ai` Edge Function is not deployed, the
  /// app may read a Groq key from `app_settings` and call Groq directly.
  /// That exposes the key to signed-in users. Set this to false as soon as
  /// the function is deployed with the GROQ_API_KEY secret, then delete the
  /// `groq_api_key` row from app_settings and rotate the key.
  static bool allowClientAiKeyFallback = true;

  static String webPortalUrl = 'http://localhost:8080';
  static String adminWebPortalUrl = 'http://localhost:8080/web_admin_portal';
  static String vendorWebPortalUrl = 'http://localhost:8080/web_vendor_portal';
}