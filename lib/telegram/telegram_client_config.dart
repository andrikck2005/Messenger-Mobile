/// Telegram API credentials are supplied at build time.
///
/// Obtain api_id and api_hash from https://my.telegram.org and pass them with
/// --dart-define=TELEGRAM_API_ID=... and --dart-define=TELEGRAM_API_HASH=...
class TelegramClientConfig {
  final int apiId;
  final String apiHash;

  const TelegramClientConfig({
    required this.apiId,
    required this.apiHash,
  });

  factory TelegramClientConfig.fromEnvironment() {
    return const TelegramClientConfig(
      apiId: int.fromEnvironment('TELEGRAM_API_ID'),
      apiHash: String.fromEnvironment('TELEGRAM_API_HASH'),
    );
  }

  bool get isConfigured => apiId > 0 && apiHash.trim().isNotEmpty;
}
