import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_state.dart';
import 'theme.dart';
import 'screens/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.dark);
  final state = AppState();
  await state.load();
  runApp(InzoApp(state: state));
}

class InzoApp extends StatefulWidget {
  const InzoApp({super.key, required this.state});

  final AppState state;

  @override
  State<InzoApp> createState() => _InzoAppState();
}

class _InzoAppState extends State<InzoApp> {
  late final AppState _state = widget.state;

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      notifier: _state,
      child: AnimatedBuilder(
        animation: _state,
        builder: (context, _) => MaterialApp(
          title: 'Inzo',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          locale: Locale(_state.lang),
          supportedLocales: const [Locale('fa'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const SplashScreen(),
        ),
      ),
    );
  }
}
