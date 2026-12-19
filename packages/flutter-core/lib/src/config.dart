/// Backend endpoint configuration for local PC testing & production.
///
/// Android Emulator reaches your host PC via `10.0.2.2` (NOT `localhost`).
/// Physical Android phone on same Wi-Fi: pass
///   --dart-define=API_BASE_URL=http://<YOUR_PC_LAN_IP>:8080
class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8080',
  );

  static const String defaultLocale = 'en';
  static const String emergencyNumber = '112';
}
