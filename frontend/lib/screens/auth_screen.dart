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

class _AuthScreenState extends State<AuthScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _loading = false;
  bool _obscurePassword = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitLogin() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final user = await widget.api.login(
        identifier: _emailCtrl.text.trim(),
        password: _passwordCtrl.text,
      );
      widget.onAuthenticated(user);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submitSignup() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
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
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        tooltip: 'Toggle Light/Dark',
                        onPressed: () => widget.themeController.setMode(
                          isDark ? ThemeMode.light : ThemeMode.dark,
                        ),
                        icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: TextButton.icon(
                          onPressed: () => showConnectionSettingsDialog(
                            context,
                            widget.api,
                            onUpdated: () => setState(() {}),
                          ),
                          icon: const Icon(Icons.dns_outlined, size: 18),
                          label: Text(
                            widget.api.useLocalEngine ? 'Offline Mode' : Uri.tryParse(widget.api.baseUrl)?.host ?? widget.api.baseUrl,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [cs.primary, cs.secondary]),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.local_fire_department_rounded, size: 40, color: Colors.white),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Healthify Calorie Core',
                    style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '16,810+ Foods · 2,292 Workouts · Fasting, Water, Sleep & Weight',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 18),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        children: [
                          TabBar(
                            controller: _tabs,
                            labelColor: cs.primary,
                            indicatorColor: cs.primary,
                            tabs: const [
                              Tab(text: 'Login'),
                              Tab(text: 'Sign Up'),
                            ],
                          ),
                          const SizedBox(height: 16),
                          if (_error != null) ...[
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: cs.errorContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(_error!, style: TextStyle(color: cs.onErrorContainer, fontSize: 12)),
                            ),
                            const SizedBox(height: 12),
                          ],
                          SizedBox(
                            height: 290,
                            child: TabBarView(
                              controller: _tabs,
                              children: [
                                _buildLoginTab(),
                                _buildSignupTab(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed: () => showConnectionSettingsDialog(
                      context,
                      widget.api,
                      onUpdated: () => setState(() {}),
                    ),
                    icon: Icon(widget.api.useLocalEngine ? Icons.offline_pin_outlined : Icons.cloud_outlined, size: 18),
                    label: Text(
                      widget.api.useLocalEngine
                          ? 'On-Device Mode (Free Offline) · Configure'
                          : 'Server: ${widget.api.baseUrl} · Change',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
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
          decoration: const InputDecoration(labelText: 'Email or Phone'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _passwordCtrl,
          obscureText: _obscurePassword,
          decoration: InputDecoration(
            labelText: 'Password',
            suffixIcon: IconButton(
              icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
            ),
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _loading ? null : _submitLogin,
            child: Text(_loading ? 'Signing in...' : 'Sign In'),
          ),
        ),
        if (widget.api.useLocalEngine) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: _loading
                ? null
                : () {
                    _emailCtrl.text = 'demo@healthifycore.local';
                    _passwordCtrl.text = 'password123';
                    _submitLogin();
                  },
            child: const Text('Quick Offline Demo Login'),
          ),
        ],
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
            decoration: const InputDecoration(labelText: 'Full Name'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email Address'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _passwordCtrl,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
              labelText: 'Password (6+ chars)',
              suffixIcon: IconButton(
                icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Next: you will set your Goal, Height, Current & Target Weight.',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _loading ? null : _submitSignup,
              child: Text(_loading ? 'Creating Account...' : 'Create Account & Continue'),
            ),
          ),
        ],
      ),
    );
  }
}
