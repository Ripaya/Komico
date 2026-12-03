import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/theme/komico_theme.dart';
import '../modules/manager/cloud_sync_service.dart';
import '../modules/manager/manager_providers.dart';
import '../modules/manager/models.dart';

/// Login / Sign-Up screen (Section 4.1) featuring rotating radial glass strips pivoted
/// at the bottom-left corner, Google/GitHub/Guest options, mandatory legal checkboxes,
/// One-Account Rule enforcement, and the "How accounts work [?]" helper sheet.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _rotationController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 48),
  )..repeat();

  bool _isSignUpMode = false;
  bool _acceptedPrivacy = false;
  bool _acceptedTerms = false;
  bool _isBusy = false;
  String? _errorMessage;

  late final TapGestureRecognizer _toggleAuthModeRecognizer = TapGestureRecognizer()
    ..onTap = () {
      if (!mounted) return;
      setState(() {
        _isSignUpMode = !_isSignUpMode;
        _errorMessage = null;
      });
    };

  bool get _canProceed => _acceptedPrivacy && _acceptedTerms && !_isBusy;

  @override
  void dispose() {
    _toggleAuthModeRecognizer.dispose();
    _rotationController.dispose();
    super.dispose();
  }

  Future<void> _handleGoogleAuth() async {
    if (!_canProceed) return;
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    try {
      final authSync = ref.read(authAndSyncServiceProvider);
      final snapshot = await authSync.signInWithGoogle(isSignUp: _isSignUpMode);
      await ref.read(komicoManagerProvider.notifier).completeAuthWithSnapshot(
            provider: AuthProviderType.google,
            snapshot: snapshot,
            isExistingLogin: !_isSignUpMode,
          );
    } on CloudAccountExistsException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSignUpMode = false;
        _errorMessage = e.toString();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.toString());
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _handleGitHubAuth() async {
    if (!_canProceed) return;
    final buildConfig = ref.read(buildConfigProvider);
    if (buildConfig.githubClientId.isEmpty) {
      await _showGitHubTokenSheet();
      return;
    }

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    try {
      final authSync = ref.read(authAndSyncServiceProvider);
      final snapshot = await authSync.signInWithGitHub(isSignUp: _isSignUpMode);
      await ref.read(komicoManagerProvider.notifier).completeAuthWithSnapshot(
            provider: AuthProviderType.github,
            snapshot: snapshot,
            isExistingLogin: !_isSignUpMode,
          );
    } on CloudAccountExistsException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSignUpMode = false;
        _errorMessage = e.toString();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.toString());
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _showGitHubTokenSheet() async {
    final tokenController = TextEditingController();
    String? sheetError;
    bool sheetBusy = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              20,
              24,
              MediaQuery.of(ctx).viewInsets.bottom + 28,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Connect GitHub Vault', style: Theme.of(ctx).textTheme.headlineMedium),
                const SizedBox(height: 8),
                Text(
                  'Create a GitHub Personal Access Token with the "gist" and "read:user" scopes. It is encrypted locally in Android Keystore and never shared.',
                  style: Theme.of(ctx).textTheme.bodyMedium,
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () async {
                    const url =
                        'https://github.com/settings/tokens/new?scopes=gist,read:user&description=Komico+Cloud+Vault';
                    try {
                      await const MethodChannel('ripe.komico/device_controls')
                          .invokeMethod('openUrl', {'url': url});
                    } catch (_) {
                      await Clipboard.setData(const ClipboardData(text: url));
                      if (ctx.mounted) {
                        setSheetState(() {
                          sheetError = 'URL copied to clipboard—open it in your browser to create a token.';
                        });
                      }
                    }
                  },
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: const Text('Generate Token on GitHub'),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: tokenController,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'GitHub Personal Access Token',
                    hintText: 'ghp_... or github_pat_...',
                  ),
                ),
                if (sheetError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    sheetError!,
                    style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                  ),
                ],
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: sheetBusy
                      ? null
                      : () async {
                          setSheetState(() {
                            sheetBusy = true;
                            sheetError = null;
                          });
                          try {
                            final authSync = ref.read(authAndSyncServiceProvider);
                            final snapshot = await authSync.signInWithGitHubToken(
                              tokenController.text,
                              isSignUp: _isSignUpMode,
                            );
                            await ref.read(komicoManagerProvider.notifier).completeAuthWithSnapshot(
                                  provider: AuthProviderType.github,
                                  snapshot: snapshot,
                                  isExistingLogin: !_isSignUpMode,
                                );
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          } on CloudAccountExistsException catch (e) {
                            if (mounted) {
                              setState(() {
                                _isSignUpMode = false;
                                _errorMessage = e.toString();
                              });
                            }
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          } catch (e) {
                            if (ctx.mounted) {
                              setSheetState(() {
                                sheetError = e.toString();
                                sheetBusy = false;
                              });
                            }
                          }
                        },
                  child: sheetBusy
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Connect GitHub Vault'),
                ),
              ],
            ),
          );
        },
      ),
    );
    tokenController.dispose();
  }

  Future<void> _handleGuest() async {
    if (!_canProceed) return;
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    try {
      await ref.read(authAndSyncServiceProvider).continueAsGuest();
      await ref.read(komicoManagerProvider.notifier).completeAuthWithSnapshot(
            provider: AuthProviderType.guest,
            snapshot: const CloudVaultSnapshot(),
            isExistingLogin: false,
          );
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.toString());
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _showLegalModal(String title, String body) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        builder: (_, controller) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: KomicoPalette.glassBorder(opacity: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(title, style: Theme.of(ctx).textTheme.headlineMedium),
              const SizedBox(height: 16),
              Expanded(
                child: SingleChildScrollView(
                  controller: controller,
                  child: Text(body, style: Theme.of(ctx).textTheme.bodyLarge),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showHowAccountsWork() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: KomicoPalette.glassBorder(opacity: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text('How Komico Accounts Work', style: Theme.of(ctx).textTheme.headlineMedium),
              const SizedBox(height: 12),
              Text(
                'Komico stores your reading library, history, and preferences directly inside your own personal cloud storage rather than a central user database.',
                style: Theme.of(ctx).textTheme.bodyLarge,
              ),
              const SizedBox(height: 18),
              const _AccountInfoTile(
                icon: Icons.cloud_done_rounded,
                title: 'Google Drive',
                body:
                    'Saves 4 tiny JSON files inside a private "Komico" folder in your Google Drive. Fast automatic sync across devices with full ownership.',
              ),
              const SizedBox(height: 12),
              const _AccountInfoTile(
                icon: Icons.code_rounded,
                title: 'GitHub Secret Gist',
                body:
                    'Saves your 4 JSON files in a private Secret Gist named "komico_vault" with revision history built in.',
              ),
              const SizedBox(height: 12),
              const _AccountInfoTile(
                icon: Icons.devices_rounded,
                title: 'Guest (Local Only)',
                body:
                    'No cloud login required. Everything stays on this device, and you can export or import .komico backups anytime from Settings.',
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Got it'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final uiScale = ref.watch(uiScaleProvider);
    final spacing = KomicoSpacing(uiScale);

    return Scaffold(
      backgroundColor: KomicoPalette.canvas,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Rotating radial grid-styled glass strips pivoted at bottom-left corner.
          KomicoAmbientBackground(
            child: AnimatedBuilder(
              animation: _rotationController,
              builder: (context, _) => CustomPaint(
                painter: _RadialGlassStripsPainter(progress: _rotationController.value),
                size: Size.infinite,
              ),
            ),
          ),

          // Soft blur veil so buttons stay crisp and legible.
          IgnorePointer(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: Container(
                color: KomicoPalette.canvas.withValues(alpha: 0.32),
              ),
            ),
          ),

          SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: spacing.horizontalPadding, vertical: 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(
                    0,
                    MediaQuery.of(context).size.height - MediaQuery.of(context).padding.vertical - 48,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 16),
                        const KomicoLogoMark(size: 68),
                        SizedBox(height: spacing.sectionGap),
                        Text(
                          _isSignUpMode
                              ? 'Create your Komico account'
                              : 'Log in to your Komico account',
                          style: Theme.of(context).textTheme.displaySmall,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Your library lives safely in your own cloud vault — never locked on a central server.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ),

                    Padding(
                      padding: EdgeInsets.symmetric(vertical: spacing.sectionGap),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_errorMessage != null) ...[
                            GlassPanel(
                              borderColor: Colors.redAccent.withValues(alpha: 0.45),
                              opacity: 0.10,
                              padding: const EdgeInsets.all(14),
                              child: Text(
                                _errorMessage!,
                                style: const TextStyle(color: Color(0xFFFFB4AB), fontSize: 14),
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],

                          // Continue with Google (#4285F4)
                          SizedBox(
                            height: 56,
                            child: ElevatedButton.icon(
                              onPressed: _canProceed ? _handleGoogleAuth : null,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: KomicoPalette.googleBlue,
                                disabledBackgroundColor: KomicoPalette.googleBlue.withValues(alpha: 0.35),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                              ),
                              icon: const Icon(Icons.g_mobiledata_rounded, size: 30),
                              label: Text(
                                _isBusy ? 'Connecting…' : 'Continue with Google',
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Continue with GitHub (#000000 with 1px light border)
                          SizedBox(
                            height: 56,
                            child: ElevatedButton.icon(
                              onPressed: _canProceed ? _handleGitHubAuth : null,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.black,
                                disabledBackgroundColor: Colors.black.withValues(alpha: 0.4),
                                foregroundColor: Colors.white,
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: _canProceed ? 0.24 : 0.1),
                                  width: 1,
                                ),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                              ),
                              icon: const Icon(Icons.code_rounded, size: 22),
                              label: const Text(
                                'Continue with GitHub',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),

                          // New Account Prompt
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: RichText(
                                textAlign: TextAlign.center,
                                text: TextSpan(
                                  style: Theme.of(context).textTheme.bodyMedium,
                                  children: _isSignUpMode
                                      ? [
                                          const TextSpan(text: 'Already have a Komico vault? Click '),
                                          TextSpan(
                                            text: 'here',
                                            style: const TextStyle(
                                              color: KomicoPalette.primaryAccent,
                                              fontWeight: FontWeight.w700,
                                              decoration: TextDecoration.underline,
                                            ),
                                            recognizer: _toggleAuthModeRecognizer,
                                          ),
                                          const TextSpan(text: ' to log in.'),
                                        ]
                                      : [
                                          const TextSpan(text: 'If you are new here, click '),
                                          TextSpan(
                                            text: 'here',
                                            style: const TextStyle(
                                              color: KomicoPalette.primaryAccent,
                                              fontWeight: FontWeight.w700,
                                              decoration: TextDecoration.underline,
                                            ),
                                            recognizer: _toggleAuthModeRecognizer,
                                          ),
                                          const TextSpan(text: ' to start by creating an account.'),
                                        ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Continue as Guest (translucent, subtly faded)
                          SizedBox(
                            height: 52,
                            child: OutlinedButton(
                              onPressed: _canProceed ? _handleGuest : null,
                              style: OutlinedButton.styleFrom(
                                backgroundColor: Colors.white.withValues(alpha: 0.04),
                                foregroundColor: KomicoPalette.textPrimary.withValues(
                                  alpha: _canProceed ? 0.78 : 0.32,
                                ),
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: _canProceed ? 0.14 : 0.06),
                                ),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                              ),
                              child: const Text('Continue as Guest'),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Mandatory Gate Footer
                    GlassPanel(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      opacity: 0.06,
                      child: Column(
                        children: [
                          _LegalCheckboxRow(
                            checked: _acceptedPrivacy,
                            labelPrefix: 'I accept the ',
                            linkLabel: 'Privacy Policy',
                            onChanged: (v) => setState(() => _acceptedPrivacy = v),
                            onLinkTap: () => _showLegalModal(
                              'Privacy Policy',
                              'Komico is designed for personal ownership. Your profile, preferences, library, and reading history are stored locally on your device and synced only to your own Google Drive folder or private GitHub Secret Gist when you choose to sign in.\n\nCrash diagnostics remain off unless you explicitly enable them during onboarding or in Settings.',
                            ),
                          ),
                          _LegalCheckboxRow(
                            checked: _acceptedTerms,
                            labelPrefix: 'I accept the ',
                            linkLabel: 'Terms and Conditions',
                            onChanged: (v) => setState(() => _acceptedTerms = v),
                            onLinkTap: () => _showLegalModal(
                              'Terms and Conditions',
                              'Komico is a reader application and does not host, bundle, or distribute copyrighted chapters or third-party repositories. You are responsible for any external extensions, local archives, or repositories you choose to add.',
                            ),
                          ),
                          const SizedBox(height: 4),
                          TextButton.icon(
                            onPressed: _showHowAccountsWork,
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              foregroundColor: KomicoPalette.textSecondary,
                            ),
                            icon: const Icon(Icons.help_outline_rounded, size: 20),
                            label: const Text('How accounts work'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LegalCheckboxRow extends StatefulWidget {
  const _LegalCheckboxRow({
    required this.checked,
    required this.labelPrefix,
    required this.linkLabel,
    required this.onChanged,
    required this.onLinkTap,
  });

  final bool checked;
  final String labelPrefix;
  final String linkLabel;
  final ValueChanged<bool> onChanged;
  final VoidCallback onLinkTap;

  @override
  State<_LegalCheckboxRow> createState() => _LegalCheckboxRowState();
}

class _LegalCheckboxRowState extends State<_LegalCheckboxRow> {
  late final TapGestureRecognizer _prefixRecognizer = TapGestureRecognizer()
    ..onTap = () => widget.onChanged(!widget.checked);
  late final TapGestureRecognizer _linkRecognizer = TapGestureRecognizer()
    ..onTap = () => widget.onLinkTap();

  @override
  void dispose() {
    _prefixRecognizer.dispose();
    _linkRecognizer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Checkbox(
            value: widget.checked,
            activeColor: KomicoPalette.primaryAccent,
            onChanged: (v) => widget.onChanged(v ?? false),
          ),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: Theme.of(context).textTheme.bodyMedium,
                children: [
                  TextSpan(
                    text: widget.labelPrefix,
                    recognizer: _prefixRecognizer,
                  ),
                  TextSpan(
                    text: widget.linkLabel,
                    style: const TextStyle(
                      color: KomicoPalette.textPrimary,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.underline,
                    ),
                    recognizer: _linkRecognizer,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountInfoTile extends StatelessWidget {
  const _AccountInfoTile({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.all(14),
      borderRadius: 16,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: KomicoPalette.primaryAccent, size: 24),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(body, style: Theme.of(context).textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// CustomPainter rendering radial grid-styled glass strips rotating slowly clockwise
/// around a pivot at the bottom-left corner `Offset(0, size.height)` (Section 4.1).
class _RadialGlassStripsPainter extends CustomPainter {
  const _RadialGlassStripsPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final pivot = Offset(0, size.height);
    final maxRadius = math.sqrt(size.width * size.width + size.height * size.height) * 1.25;
    final baseAngle = progress * math.pi * 2;
    const stripCount = 14;

    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(baseAngle);

    for (var i = 0; i < stripCount; i++) {
      final angle = (i / stripCount) * math.pi * 2;
      final stripSweep = (math.pi * 2 / stripCount) * 0.42;

      final path = Path()
        ..moveTo(0, 0)
        ..lineTo(math.cos(angle) * maxRadius, math.sin(angle) * maxRadius)
        ..lineTo(
          math.cos(angle + stripSweep) * maxRadius,
          math.sin(angle + stripSweep) * maxRadius,
        )
        ..close();

      final isPurpleRefraction = i % 3 == 0;
      final fillColor = isPurpleRefraction
          ? KomicoPalette.ambientGlow.withValues(alpha: 0.14)
          : Colors.white.withValues(alpha: 0.045);

      canvas.drawPath(path, Paint()..color = fillColor);
      canvas.drawPath(
        path,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.07)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }

    // Concentric radial grid arcs
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.045)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var r = 120.0; r < maxRadius; r += 110.0) {
      canvas.drawCircle(Offset.zero, r, gridPaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RadialGlassStripsPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
