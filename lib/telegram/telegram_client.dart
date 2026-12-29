import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tdlib/tdlib.dart' as td;

import 'telegram_client_config.dart';

/// Owns the process-wide TDLib runtime and one Telegram account client.
///
/// This layer is deliberately independent from the Messenger API and AppState.
/// Telegram chat IDs and updates must never be passed to the native backend.
class TelegramClient {
  final TelegramClientConfig config;
  final FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  td.Tdlib? _runtime;
  td.TdClient? _client;
  StreamSubscription<td.AuthorizationState>? _authorizationSubscription;
  final StreamController<td.AuthorizationState> _authorizationController =
      StreamController<td.AuthorizationState>.broadcast();
  final StreamController<Object> _errorController =
      StreamController<Object>.broadcast();

  Future<void>? _initializing;
  bool _parametersSubmitted = false;

  TelegramClient({required this.config});

  Stream<td.AuthorizationState> get authorizationStates =>
      _authorizationController.stream;

  Stream<td.Update> get updates =>
      _client?.updates ?? const Stream<td.Update>.empty();

  Stream<Object> get errors => _errorController.stream;

  bool get isInitialized => _client != null;
  bool get isAuthorized =>
      _client?.authorizationState is td.AuthorizationStateReady;

  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    if (!config.isConfigured) {
      throw StateError(
        'Telegram API credentials are missing. Configure '
        'TELEGRAM_API_ID and TELEGRAM_API_HASH at build time.',
      );
    }

    final supportDirectory = await getApplicationSupportDirectory();
    final telegramDirectory = Directory(
      '${supportDirectory.path}/telegram',
    );
    final databaseDirectory = Directory(
      '${telegramDirectory.path}/database',
    );
    final filesDirectory = Directory(
      '${telegramDirectory.path}/files',
    );
    await databaseDirectory.create(recursive: true);
    await filesDirectory.create(recursive: true);

    final encryptionKey = await _databaseEncryptionKey();
    _runtime = await td.Tdlib.start();
    _client = _runtime!.createClient();

    _authorizationSubscription = _client!.authorizationStates.listen(
      (state) {
        _authorizationController.add(state);
        if (state is td.AuthorizationStateWaitTdlibParameters &&
            !_parametersSubmitted) {
          _parametersSubmitted = true;
          unawaited(_configure(
            databaseDirectory: databaseDirectory.path,
            filesDirectory: filesDirectory.path,
            encryptionKey: encryptionKey,
          ));
        }
      },
      onError: _errorController.add,
    );
  }

  Future<void> _configure({
    required String databaseDirectory,
    required String filesDirectory,
    required String encryptionKey,
  }) async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      await _client!.invoke(
        td.SetTdlibParameters(
          useTestDc: false,
          databaseDirectory: databaseDirectory,
          filesDirectory: filesDirectory,
          databaseEncryptionKey: encryptionKey,
          useFileDatabase: true,
          useChatInfoDatabase: true,
          useMessageDatabase: true,
          // Secret chats are intentionally outside the first integration
          // scope; cloud chats, groups and channels remain available.
          useSecretChats: false,
          apiId: config.apiId,
          apiHash: config.apiHash,
          systemLanguageCode: Platform.localeName.replaceAll('_', '-'),
          deviceModel: Platform.operatingSystem,
          systemVersion: Platform.operatingSystemVersion,
          applicationVersion: packageInfo.version,
        ),
      );
    } catch (error) {
      _errorController.add(error);
    }
  }

  Future<String> _databaseEncryptionKey() async {
    const storageKey = 'telegram_tdlib_database_encryption_key';
    final stored = await _secureStorage.read(key: storageKey);
    if (stored != null && stored.isNotEmpty) return stored;

    final random = Random.secure();
    final generated = List<String>.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      growable: false,
    ).join();
    await _secureStorage.write(key: storageKey, value: generated);
    return generated;
  }

  Future<void> submitPhoneNumber(String phoneNumber) async {
    final client = _requireClient();
    await client.invoke(
      td.SetAuthenticationPhoneNumber(phoneNumber: phoneNumber.trim()),
    );
  }

  Future<void> submitAuthenticationCode(String code) async {
    final client = _requireClient();
    await client.invoke(td.CheckAuthenticationCode(code: code.trim()));
  }

  Future<void> submitPassword(String password) async {
    final client = _requireClient();
    await client.invoke(td.CheckAuthenticationPassword(password: password));
  }

  td.TdClient _requireClient() {
    final client = _client;
    if (client == null) {
      throw StateError('Telegram TDLib client is not initialized.');
    }
    return client;
  }

  Future<void> dispose() async {
    await _authorizationSubscription?.cancel();
    _authorizationSubscription = null;

    final client = _client;
    _client = null;
    if (client != null && !client.isClosed) {
      await client.close();
    }

    final runtime = _runtime;
    _runtime = null;
    if (runtime != null) {
      await runtime.close();
    }

    await _authorizationController.close();
    await _errorController.close();
  }
}
