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
  final _ageCtrl = TextEditingController(text: '28');
  final _heightCtrl = TextEditingController(text: '172');
  final _weightCtrl = TextEditingController(text: '70');
  final _otpIdCtrl = TextEditingController();
  final _otpCodeCtrl = TextEditingController();

  String _gender = 'male';
  String _activity = 'moderate';
  String _goal = 'lose';
  bool _loading = false;
  bool _obscurePassword = true;
  String? _error;
  bool _otpSent = false;
  String? _otpNotice;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _ageCtrl.dispose();
    _heightCtrl.dispose();
    _weightCtrl.dispose();
    _otpIdCtrl.dispose();
    _otpCodeCtrl.dispose();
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
        gender: _gender,
        age: int.tryParse(_ageCtrl.text) ?? 28,
        heightCm: double.tryParse(_heightCtrl.text) ?? 170,
        weightKg: double.tryParse(_weightCtrl.text) ?? 70,
        activityLevel: _activity,
        goalType: _goal,
      );
      widget.onAuthenticated(user);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _sendOtp() async {
    setState(() {
      _loading = true;
      _error = null;
      _otpNotice = null;
    });
    try {
      await widget.api.sendOtp(_otpIdCtrl.text.trim());
      setState(() {
        _otpSent = true;
        _otpNotice = 'Verification code sent to ${_otpIdCtrl.text.trim()}. Check your inbox and enter the 6-digit OTP.';
      });
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verifyOtp() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final user = await widget.api.verifyOtp(
        identifier: _otpIdCtrl.text.trim(),
        code: _otpCodeCtrl.text.trim(),
      );
      widget.onAuthenticated(user);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _editServerUrl() async {
    final ctrl = TextEditingController(text: widget.api.baseUrl);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Node.js Backend URL'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'API Base URL',
            hintText: 'http://localhost:4000',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save')),
        ],
      ),
    );
    if (updated != null && updated.trim().isNotEmpty) {
      await widget.api.setBaseUrl(updated);
      setState(() {});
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
                      TextButton.icon(
                        onPressed: _editServerUrl,
                        icon: const Icon(Icons.dns_outlined, size: 18),
                        label: Text(widget.api.baseUrl, style: const TextStyle(fontSize: 12)),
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
                              Tab(text: 'OTP'),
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
                            height: 390,
                            child: TabBarView(
                              controller: _tabs,
                              children: [
                                _buildLoginTab(),
                                _buildSignupTab(),
                                _buildOtpTab(),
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
    return SingleChildScrollView(
      child: Column(
        children: [
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(labelText: 'Full Name', isDense: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _emailCtrl,
            decoration: const InputDecoration(labelText: 'Email', isDense: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _passwordCtrl,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Password (6+ chars)', isDense: true),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _gender,
                  decoration: const InputDecoration(labelText: 'Gender', isDense: true),
                  items: const [
                    DropdownMenuItem(value: 'male', child: Text('Male')),
                    DropdownMenuItem(value: 'female', child: Text('Female')),
                  ],
                  onChanged: (v) => setState(() => _gender = v ?? 'male'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _ageCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Age', isDense: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _heightCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Height (cm)', isDense: true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _weightCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Weight (kg)', isDense: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _activity,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Activity', isDense: true),
                  items: const [
                    DropdownMenuItem(value: 'sedentary', child: Text('Sedentary')),
                    DropdownMenuItem(value: 'light', child: Text('Light')),
                    DropdownMenuItem(value: 'moderate', child: Text('Moderate')),
                    DropdownMenuItem(value: 'active', child: Text('Active')),
                  ],
                  onChanged: (v) => setState(() => _activity = v ?? 'moderate'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _goal,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Goal', isDense: true),
                  items: const [
                    DropdownMenuItem(value: 'lose', child: Text('Lose Weight')),
                    DropdownMenuItem(value: 'mild_lose', child: Text('Mild Loss')),
                    DropdownMenuItem(value: 'maintain', child: Text('Maintain')),
                    DropdownMenuItem(value: 'gain', child: Text('Gain Weight')),
                  ],
                  onChanged: (v) => setState(() => _goal = v ?? 'lose'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _loading ? null : _submitSignup,
              child: Text(_loading ? 'Creating Account...' : 'Create Account & Compute Budget'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOtpTab() {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _otpIdCtrl,
          decoration: const InputDecoration(labelText: 'Email Address'),
        ),
        const SizedBox(height: 12),
        if (_otpSent) ...[
          if (_otpNotice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _otpNotice!,
                style: TextStyle(fontSize: 12, color: cs.primary, fontWeight: FontWeight.w600),
              ),
            ),
          TextField(
            controller: _otpCodeCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '6-digit OTP Code'),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _loading ? null : _sendOtp,
              child: const Text('Resend OTP'),
            ),
          ),
          const SizedBox(height: 8),
        ],
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _loading ? null : (_otpSent ? _verifyOtp : _sendOtp),
            child: Text(_otpSent ? 'Verify & Sign In' : 'Send OTP to Email'),
          ),
        ),
      ],
    );
  }
}
