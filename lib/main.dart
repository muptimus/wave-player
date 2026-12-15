import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';

import 'player/wave_audio_handler.dart';
import 'ui/home_page.dart';
import 'ui/theme.dart';

/// The app-wide audio handler, initialized in [main] before [runApp]
/// so background playback and the media notification are ready.
late WaveAudioHandler audioHandler;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  audioHandler = await AudioService.init(
    builder: () => WaveAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.muptimus.waveplayer.channel.audio',
      androidNotificationChannelName: 'Wave Player',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );
  runApp(WaveApp(handler: audioHandler));
}

/// Wave Player root: pure black AMOLED Material theme, home screen.
class WaveApp extends StatelessWidget {
  const WaveApp({required this.handler, super.key});

  final WaveAudioHandler handler;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Wave Player',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        colorScheme: const ColorScheme.dark(
          primary: kAccent,
          surface: kCard,
        ),
      ),
      home: HomePage(handler: handler),
    );
  }
}
