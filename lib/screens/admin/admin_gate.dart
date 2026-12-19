import 'package:flutter/material.dart';
import '../../services/database_helper.dart';
import '../../theme/app_theme.dart';
import 'admin_panel_screen.dart';

// Entry point of the admin module.
// Shows the login form first. After a successful login it shows the
// admin panel. Logout returns to the login form.
class AdminGate extends StatefulWidget {
  const AdminGate({super.key});

  @override
  State<AdminGate> createState() => _AdminGateState();
}

class _AdminGateState extends State<AdminGate> {
  String? _adminName; // null = not logged in
  String? _notice; // message shown on the login form after logout

  void _handleLogin(String username) {
    setState(() {
      _adminName = username;
      _notice = null;
    });
  }

  void _handleLogout() {
    setState(() {
      _adminName = null;
      _notice = 'You have been logged out.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final loggedIn = _adminName != null;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: ClimaColors.tealPrimary,
        foregroundColor: Colors.white,
        title: Text(
          loggedIn ? 'Admin Panel' : 'Admin Login',
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
        ),
        actions: [
          if (loggedIn)
            TextButton.icon(
              onPressed: _handleLogout,
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              icon: const Icon(Icons.logout_rounded),
              label: const Text('Logout'),
            ),
        ],
      ),
      body: loggedIn
          ? AdminPanelScreen(adminName: _adminName!)
          : _AdminLoginForm(notice: _notice, onLoginSuccess: _handleLogin),
    );
  }
}

class _AdminLoginForm extends StatefulWidget {
  final String? notice;
  final void Function(String username) onLoginSuccess;

  const _AdminLoginForm({required this.notice, required this.onLoginSuccess});

  @override
  State<_AdminLoginForm> createState() => _AdminLoginFormState();
}

class _AdminLoginFormState extends State<_AdminLoginForm> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _obscure = true;
  bool _isLoading = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _notice = widget.notice;
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    FocusScope.of(context).unfocus();
    final username = _usernameController.text.trim();
    final password = _passwordController.text;

    if (username.isEmpty || password.isEmpty) {
      setState(() {
        _notice = null;
        _error = 'Error: Please enter both username and password.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _notice = null;
      _error = null;
    });

    bool valid = false;
    try {
      valid = await DatabaseHelper.instance.verifyAdminLogin(username, password);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'Error: Could not read the database. Please try again.';
      });
      return;
    }
    if (!mounted) return;

    if (valid) {
      widget.onLoginSuccess(username);
    } else {
      setState(() {
        _isLoading = false;
        _error = 'Error: Invalid username or password.';
        _passwordController.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final primary = Theme.of(context).colorScheme.primary;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 36,
                backgroundColor: primary.withValues(alpha: 0.12),
                child: Icon(
                  Icons.admin_panel_settings_rounded,
                  size: 40,
                  color: primary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'ClimaGuard Admin',
                style: textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                'Authorised personnel only. Sign in to manage the readiness '
                'records submitted by users.',
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      TextField(
                        controller: _usernameController,
                        textInputAction: TextInputAction.next,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          labelText: 'Username',
                          prefixIcon: Icon(Icons.person_outline),
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _passwordController,
                        obscureText: _obscure,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _login(),
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip: _obscure ? 'Show password' : 'Hide password',
                            icon: Icon(_obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined),
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                          ),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        _FormMessage(text: _error!, isError: true),
                      ],
                      if (_notice != null) ...[
                        const SizedBox(height: 12),
                        _FormMessage(text: _notice!, isError: false),
                      ],
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton.icon(
                          onPressed: _isLoading ? null : _login,
                          icon: _isLoading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2),
                                )
                              : const Icon(Icons.login_rounded),
                          label: Text(_isLoading ? 'Checking...' : 'Login'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FormMessage extends StatelessWidget {
  final String text;
  final bool isError;

  const _FormMessage({required this.text, required this.isError});

  @override
  Widget build(BuildContext context) {
    final color = isError ? ClimaColors.coralAlert : ClimaColors.safeGreen;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color),
      ),
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.check_circle_outline,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
// END OF FILE