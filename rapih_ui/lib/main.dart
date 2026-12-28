import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'providers/app_state.dart';
import 'theme/app_theme.dart';
import 'views/main_layout.dart';
import 'widgets/opening_splash_overlay.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppState()),
      ],
      child: const RapihEuyApp(showOpeningSplash: true),
    ),
  );
}

class RapihEuyApp extends StatelessWidget {
  final bool showOpeningSplash;

  const RapihEuyApp({
    super.key,
    this.showOpeningSplash = false,
  });

  @override
  Widget build(BuildContext context) {
    const Widget home = MainLayout();
    return MaterialApp(
      title: 'Rapih Euy',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
      home: showOpeningSplash
          ? const OpeningSplashOverlay(child: home)
          : home,
    );
  }
}
