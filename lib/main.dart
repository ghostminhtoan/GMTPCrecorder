import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/theme/gmtpc_theme.dart';
import 'viewmodels/main_view_model.dart';
import 'views/main_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ChangeNotifierProvider(
      create: (_) => MainViewModel(),
      child: const GmtpcRecorderApp(),
    ),
  );
}

class GmtpcRecorderApp extends StatelessWidget {
  const GmtpcRecorderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GMTPC recorder',
      debugShowCheckedModeBanner: false,
      theme: GmtpcTheme.buildTheme(),
      home: const MainScreen(),
    );
  }
}
