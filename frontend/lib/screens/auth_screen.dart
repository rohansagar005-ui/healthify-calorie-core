import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../theme/app_theme.dart';
import '../widgets/calorie_widgets.dart';

class AuthScreen extends StatefulWidget {
  final ApiClient api;
  final ThemeController themeController;
  final void Function(UserProfile user) onAuthenticated;

  const AuthScreen({
    super.key,
    required this.api,
    required this.themeController,
    required this.onAuthenticated,
  });

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _loading = false;
  bool _slowWake = false;
  bool _obscurePassword = true;
  String? _error;
  Timer? _wakeTimer;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _tabs.addListener(() {
      if (mounted) setState(() {});
    });
    widget.api.warmUpServer();
  }

  @override
  void dispose() {
    _wakeTimer?.cancel();
    _tabs.dispose();
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  void _startLoading() {
    _wakeTimer?.cancel();
    setState(() {
      _loading = true;
      _slowWake = false;
      _error = null;
    });
    _wakeTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _loading) {
        setState(() => _slowWake = true);
      }
    });
  }

  void _stopLoading() {
    _wakeTimer?.cancel();
    if (mounted) {
      setState(() {
        _loading = false;
        _slowWake = false;
      });
    }
  }

  Future<void> _submitLogin() async {
    _startLoading();
    try {
      await widget.api.setConnectionMode(offline: false);
      final user = await widget.api.login(
        identifier: _emailCtrl.text.trim(),
        password: _passwordCtrl.text,
      );
      widget.onAuthenticated(user);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      _stopLoading();
    }
  }

  Future<void> _submitSignup() async {
    _startLoading();
    try {
      await widget.api.setConnectionMode(offline: false);
      final user = await widget.api.signup(
        name: _nameCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        password: _passwordCtrl.text,
        gender: 'male',
        age: 28,
        heightCm: 170,
        weightKg: 70,
        activityLevel: 'moderate',
        goalType: 'lose',
      );
      widget.onAuthenticated(user);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      _stopLoading();
    }
  }

  Future<void> _continueOffline() async {
    _startLoading();
    try {
      await widget.api.setConnectionMode(offline: true);
      final user = await widget.api.login(
        identifier: 'demo@healthifycore.local',
        password: 'password123',
      );
      widget.onAuthenticated(user);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      _stopLoading();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isLogin = _tabs.index == 0;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
              child: Column(
                children: [
                  const SizedBox(height: 32),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const HealthFuelLogo(size: 48, borderRadius: 13),
                      const SizedBox(width: 10),
                      Text.rich(
                        TextSpan(
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.9,
                            color: cs.onSurface,
                          ),
                          children: const [
                            TextSpan(text: 'Health '),
                            TextSpan(
                              text: 'Fuel',
                              style: TextStyle(color: Color(0xFFFF8C00)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isLogin ? 'Welcome back' : 'Create account',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -1.1,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isLogin
                        ? 'Sign into your account'
                        : 'Track calories, macros & streaks effortlessly',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: cs.onSurfaceVariant,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: isDark
                          ? MensuraTokens.surfaceMutedDark
                          : MensuraTokens.surfaceMutedLight,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isDark
                            ? MensuraTokens.borderDark
                            : MensuraTokens.borderLight,
                      ),
                    ),
                    child: TabBar(
                      controller: _tabs,
                      dividerColor: Colors.transparent,
                      indicatorSize: TabBarIndicatorSize.tab,
                      indicator: BoxDecoration(
                        color: cs.surface,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: isDark
                            ? null
                            : const [
                                BoxShadow(
                                  color: Color(0x0F000000),
                                  blurRadius: 8,
                                  offset: Offset(0, 2),
                                ),
                              ],
                      ),
                      labelColor: cs.onSurface,
                      unselectedLabelColor: cs.onSurfaceVariant,
                      labelStyle: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                      tabs: const [
                        Tab(text: 'Login'),
                        Tab(text: 'Sign Up'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (_error != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cs.errorContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: cs.onErrorContainer,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  SizedBox(
                    height: 288,
                    child: TabBarView(
                      controller: _tabs,
                      children: [
                        _buildLoginTab(),
                        _buildSignupTab(),
                      ],
                    ),
                  ),
                  if (_slowWake) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Waking up cloud server... this can take ~30s on first launch, or continue offline below.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                  ],
                  if (!kIsWeb) ...[
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: MensuraSoftButton(
                        height: 48,
                        onPressed: _loading ? null : _continueOffline,
                        child: Text(
                          'Continue Without Account (Offline)',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoginTab() {
    return Column(
      children: [
        TextField(
          controller: _emailCtrl,
          decoration: const InputDecoration(
            labelText: 'Email or Phone',
            hintText: 'Email address or phone',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _passwordCtrl,
          obscureText: _obscurePassword,
          decoration: InputDecoration(
            labelText: 'Password',
            hintText: 'Password',
            suffixIcon: IconButton(
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 20,
              ),
              onPressed: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
            ),
          ),
        ),
        const SizedBox(height: 28),
        SizedBox(
          width: double.infinity,
          child: MensuraPrimaryButton(
            label: _loading ? 'Signing in...' : 'Sign In',
            trailingIcon: _loading ? null : Icons.arrow_forward,
            onPressed: _loading ? null : _submitLogin,
          ),
        ),
      ],
    );
  }

  Widget _buildSignupTab() {
    final cs = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      child: Column(
        children: [
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(
              labelText: 'Full Name',
              hintText: 'Your full name',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email Address',
              hintText: 'you@example.com',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _passwordCtrl,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
              labelText: 'Password (6+ chars)',
              hintText: 'Create a password',
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 20,
                ),
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Next: you will set your Goal, Height, Current & Target Weight.',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: MensuraPrimaryButton(
              label: _loading
                  ? 'Creating Account...'
                  : 'Create Account & Continue',
              trailingIcon: _loading ? null : Icons.arrow_forward,
              onPressed: _loading ? null : _submitSignup,
            ),
          ),
        ],
      ),
    );
  }
}
