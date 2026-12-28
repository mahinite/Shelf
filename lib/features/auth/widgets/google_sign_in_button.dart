import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/shelf_colors.dart';
import '../../../core/platform/platform_support.dart';
import '../services/windows_google_auth.dart';

/// Reusable Google Sign-In button widget.
/// Handles the full Google Sign-In flow with Supabase integration.
class GoogleSignInButton extends StatefulWidget {
  const GoogleSignInButton({super.key});

  @override
  State<GoogleSignInButton> createState() => _GoogleSignInButtonState();
}

class _GoogleSignInButtonState extends State<GoogleSignInButton> {
  bool _isLoading = false;
  final GoogleSignIn _googleSignIn = GoogleSignIn.instance;

  Future<void> _handleSignIn() async {
    if (PlatformSupport.isWindows) {
      await _handleWindowsSignIn();
      return;
    }

    setState(() => _isLoading = true);

    try {
      // 1. Authenticate with Google - returns GoogleSignInAccount with ID token in authentication
      final account = await _googleSignIn.authenticate();

      // 2. Extract the ID token from the account's authentication
      final String? idToken = account.authentication.idToken;

      if (idToken == null) {
        throw Exception('Failed to get ID token from Google');
      }

      // 3. Sign in with Supabase using the ID token
      final response = await Supabase.instance.client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
      );

      if (!mounted) return;

      if (response.user == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sign in failed. Please try again.')),
        );
      }
    } on AuthException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (e, stackTrace) {
      if (kDebugMode) {
        debugPrint('Google Sign-In error type: ${e.runtimeType}');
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

  Future<void> _handleWindowsSignIn() async {
    setState(() => _isLoading = true);

    try {
      await WindowsGoogleAuth.signIn();
    } on Exception catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!PlatformSupport.supportsNativeGoogleSignIn && !PlatformSupport.isWindows) {
      return const SizedBox.shrink();
    }

    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: _isLoading ? null : _handleSignIn,
        style: ElevatedButton.styleFrom(
          backgroundColor: context.colors.surface,
          foregroundColor: context.colors.textPrimary,
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            side: BorderSide(color: context.colors.border, width: 1),
          ),
          textStyle: context.textStyles.buttonLabel(context.colors),
        ),
        child: _isLoading
            ? SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: context.colors.textPrimary,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    'assets/google_logo.png',
                    height: 20,
                    width: 20,
                    errorBuilder: (context, error, stackTrace) {
                      // Fallback: use a simple G icon if asset not found
                      return Text(
                        'G',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: context.colors.textPrimary,
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  const Text('Continue with Google'),
                ],
              ),
      ),
    );
  }
}