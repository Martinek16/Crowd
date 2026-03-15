import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/startup/startup_screen.dart';

class CrowdApp extends ConsumerStatefulWidget {
  const CrowdApp({super.key});

  @override
  ConsumerState<CrowdApp> createState() => _CrowdAppState();
}

class _CrowdAppState extends ConsumerState<CrowdApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    });
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Basic theme setup
    final baseTheme = ThemeData.light();
    const surfaceColor = Color(0xFFF7F4EE);
    const accentColor = Color(0xFF1FA2AD);

    return MaterialApp(
      title: 'Crowd',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.light(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: surfaceColor,
        colorScheme: ColorScheme.fromSeed(
          seedColor: accentColor,
          brightness: Brightness.light,
          surface: surfaceColor,
        ),
        textTheme: baseTheme.textTheme.apply(
          bodyColor: const Color(0xFF25282E),
          displayColor: const Color(0xFF121717),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          foregroundColor: Color(0xFF25282E),
          elevation: 0,
          centerTitle: true,
        ),
      ),
      home: const StartupScreen(),
    );
  }
}
