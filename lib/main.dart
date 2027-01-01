import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'core/session.dart';
import 'core/messenger_audio.dart';
import 'telegram/telegram_client.dart';
import 'telegram/telegram_client_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await MessengerAudio.initialize();

  final session = Session();
  await session.load();


  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<Session>.value(value: session),
        Provider<TelegramClient>(
          create: (_) => TelegramClient(
            config: TelegramClientConfig.fromEnvironment(),
          ),
          dispose: (_, client) => client.dispose(),
        ),
      ],
      child: const MessengerApp(),
    ),
  );
}
