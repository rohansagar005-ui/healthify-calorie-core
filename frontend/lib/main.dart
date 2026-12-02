import 'package:material_ui/material_ui.dart';
import 'models/models.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'screens/onboarding_screen.dart';
import 'services/api_client.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const HealthifyCalorieApp());
}

class HealthifyCalorieApp extends StatefulWidget {
  final ApiClient? apiClient;
  const HealthifyCalorieApp({super.key, this.apiClient});

  @override
  State<HealthifyCalorieApp> createState() => _HealthifyCalorieAppState();
}

class _HealthifyCalorieAppState extends State<HealthifyCalorieApp> {
  late final ApiClient _api;
  final ThemeController _themeController = ThemeController();
  UserProfile? _user;
  bool _bootstrapping = true;

  @override
  void initState() {
    super.initState();
    _api = widget.apiClient ?? ApiClient();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    await Future.wait([_api.init(), _themeController.load()]);
    if (_api.isAuthenticated) {
      try {
        final me = await _api.getMe();
        if (mounted) setState(() => _user = me);
      } catch (_) {
        await _api.clearTokens();
      }
    }
    if (mounted) setState(() => _bootstrapping = false);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _themeController,
      builder: (context, _) => MaterialApp(
        title: 'Healthify Calorie Core',
        debugShowCheckedModeBanner: false,
        theme: _themeController.buildTheme(Brightness.light),
        darkTheme: _themeController.buildTheme(Brightness.dark),
        themeMode: _themeController.mode,
        home: _bootstrapping
            ? const Scaffold(body: Center(child: CircularProgressIndicator()))
            : _user == null
                ? AuthScreen(
                    api: _api,
                    themeController: _themeController,
                    onAuthenticated: (u) => setState(() => _user = u),
                  )
                : !_user!.onboardingCompleted
                    ? OnboardingScreen(
                        api: _api,
                        user: _user!,
                        onCompleted: (u) => setState(() => _user = u),
                        onLogout: () => setState(() => _user = null),
                      )
                    : HomeScreen(
                        api: _api,
                        initialUser: _user!,
                        themeController: _themeController,
                        onLoggedOut: () => setState(() => _user = null),
                      ),
      ),
    );
  }
}
