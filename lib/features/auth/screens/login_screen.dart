import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/notebook_background.dart';
import '../../../core/theme/shelf_colors.dart';
import '../../../core/platform/platform_support.dart';
import '../services/windows_google_auth.dart';
import 'signup_screen.dart';

/// Login now authenticates using Supabase email/password.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    setState(() => _isLoading = true);
    try {
      final response = await Supabase.instance.client.auth.signInWithPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
      if (!mounted) return;
      // Successful sign‑in returns a user in the response.
      if (response.user == null) {
        // Fallback error handling if response is unexpected.
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Login failed. Please try again.')),
        );
      }
    } on AuthException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (e, stackTrace) {
      if (kDebugMode) {
        debugPrint('Login error type: ${e.runtimeType}');
        debugPrint(e.toString());
        debugPrint(stackTrace.toString());
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('An unexpected error occurred.')),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _signInWithGoogle() async {
    if (PlatformSupport.isWindows) {
      await _signInWithGoogleWindows();
      return;
    }

    try {
      final signIn = GoogleSignIn.instance;
      final googleAccount = await signIn.authenticate();

      final googleAuthorization = await googleAccount.authorizationClient
              .authorizationForScopes(['email', 'profile']) ??
          await googleAccount.authorizationClient
              .authorizeScopes(['email', 'profile']);

      final idToken = googleAccount.authentication.idToken;
      final accessToken = googleAuthorization.accessToken;

      if (idToken == null) {
        throw 'No ID Token found.';
      }

      await Supabase.instance.client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: accessToken,
      );
      // No manual navigation needed here — AuthGate's onAuthStateChange
      // listener in main.dart already handles the transition to
      // HomeScreen once the session updates, same as the existing
      // email/password login flow.
    } catch (e, stackTrace) {
      if (kDebugMode) {
        debugPrint('Google sign-in error type: ${e.runtimeType}');
        debugPrint(e.toString());
        debugPrint(stackTrace.toString());
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not sign in with Google.')),
        );
      }
    }
  }

  Future<void> _signInWithGoogleWindows() async {
    try {
      await WindowsGoogleAuth.signIn();
    } on Exception catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: NotebookBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.containerMargin,
            ),
            child: Center(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Welcome back', style: context.textStyles.largeTitle(context.colors)),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Sign in to your Shelf',
                      style: context.textStyles.bodySecondary(context.colors),
                    ),
                    const SizedBox(height: AppSpacing.xxl),
                    TextField(
                      controller: _emailController,
                      enabled: !_isLoading,
                      decoration: const InputDecoration(labelText: 'Email'),
                      keyboardType: TextInputType.emailAddress,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    TextField(
                      controller: _passwordController,
                      enabled: !_isLoading,
                      decoration: InputDecoration(
                        labelText: 'Password',
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePassword ? Icons.visibility_off : Icons.visibility,
                          ),
                          onPressed: () {
                            setState(() {
                              _obscurePassword = !_obscurePassword;
                            });
                          },
                        ),
                      ),
                      obscureText: _obscurePassword,
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _handleLogin,
                        child: _isLoading
                            ? SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: context.colors.onAccent,
                                ),
                              )
                            : const Text('Log In'),
                      ),
                    ),
const SizedBox(height: AppSpacing.lg),
                    // Divider with "or" and Google Sign-In (Android + Windows)
                    if (PlatformSupport.supportsNativeGoogleSignIn || PlatformSupport.isWindows) ...[
                      Row(
                        children: [
                          const Expanded(child: Divider()),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                            child: Text('or', style: context.textStyles.metadata(context.colors)),
                          ),
                          const Expanded(child: Divider()),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      // Google Sign-In button
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: _isLoading ? null : _signInWithGoogle,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                            ),
                            textStyle: context.textStyles.buttonLabel(context.colors),
                          ),
                          child: const Text('Continue with Google'),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    if (!PlatformSupport.isWindows)
                      Center(
                        child: TextButton(
                          onPressed: _isLoading
                              ? null
                              : () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => const SignUpScreen(),
                                    ),
                                  );
                                },
                          child: Text(
                            "Don't have an account? Sign up",
                            style: context.textStyles.bodySecondary(context.colors),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
