/// Build-time configuration. Pass with --dart-define-from-file=env.json
class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Base for relative product image paths, e.g. https://realautomation.in/assets
  static const siteAssetsUrl = String.fromEnvironment('SITE_ASSETS_URL', defaultValue: 'https://realautomation.in/assets');

  static const playStoreUrl = String.fromEnvironment(
    'PLAY_STORE_URL',
    defaultValue: 'https://play.google.com/store/apps/details?id=in.realautomation.consultant',
  );
  static const siteUrl = String.fromEnvironment('SITE_URL', defaultValue: 'https://realautomation.in');
  static const supportPhone = '+917993775414';
  static const supportEmail = 'info@realautomation.in';
  static const privacyUrl = 'https://realautomation.in/privacy.html';

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
