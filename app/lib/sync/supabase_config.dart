/// Default Supabase configuration for the 爱记账 client.
///
/// The URL and publishable (anon) key are safe to ship in a client app: access
/// is enforced by Row Level Security on the server. Never put a secret /
/// service_role key here — builds can override these values with
/// `--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`.
class SupabaseDefaultConfig {
  SupabaseDefaultConfig._();

  static const String url = 'https://fcillijucgumbwshikzt.supabase.co';
  static const String anonKey =
      'sb_publishable_0zHQp2KVV53c_Y5kfbnSIQ_4SXKEBMu';
}