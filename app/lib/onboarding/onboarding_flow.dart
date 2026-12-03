import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../app/theme/komico_theme.dart';
import '../modules/manager/manager_providers.dart';
import '../modules/manager/models.dart';
import '../modules/manager/passkey_service.dart';

/// 4-step first-time Onboarding flow (Section 4.3):
/// Step 1: Profile & Passkey
/// Step 2: Content Preferences (Like / Neutral / Dislike)
/// Step 3: Permissions (Storage/Downloads, Notifications, Crash Diagnostics)
/// Step 4: Completion ("Happy Reading" + "Start Journey")
/// Every step displays the "How this works [?]" helper button in the top-right corner.
class OnboardingFlowScreen extends ConsumerStatefulWidget {
  const OnboardingFlowScreen({super.key});

  @override
  ConsumerState<OnboardingFlowScreen> createState() => _OnboardingFlowScreenState();
}

class _OnboardingFlowScreenState extends ConsumerState<OnboardingFlowScreen> {
  final PageController _pageController = PageController();
  final TextEditingController _nicknameController = TextEditingController();
  final TextEditingController _usernameController = TextEditingController();

  int _step = 0;
  int _usernameCheckSeq = 0;
  String? _avatarBase64;
  UsernameCheckResult? _usernameCheck;
  Timer? _checkDebounce;
  bool _isCreatingPasskey = false;
  bool _isFinishing = false;
  String? _stepError;

  late Map<ContentFormat, FormatPreference> _formats;
  bool _storageGranted = false;
  bool _notificationsGranted = false;
  bool _diagnosticsGranted = false;

  @override
  void initState() {
    super.initState();
    final state = ref.read(komicoManagerProvider);
    _formats = Map<ContentFormat, FormatPreference>.from(state.preferences.formats);
    _diagnosticsGranted = state.preferences.crashDiagnosticsEnabled;
    if (state.profile != null) {
      _nicknameController.text = state.profile!.nickname;
      _usernameController.text = state.profile!.username;
      _avatarBase64 = state.profile!.avatarBase64;
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _nicknameController.dispose();
    _usernameController.dispose();
    _checkDebounce?.cancel();
    super.dispose();
  }

  void _onUsernameChanged(String value) {
    _checkDebounce?.cancel();
    final seq = ++_usernameCheckSeq;
    setState(() {
      _usernameCheck = null;
      _stepError = null;
    });
    if (value.trim().isEmpty) return;
    _checkDebounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final result = await ref.read(passkeyRegistryProvider).checkUsernameAvailability(value);
        if (mounted && seq == _usernameCheckSeq) {
          setState(() => _usernameCheck = result);
        }
      } catch (_) {
        // Ignore transient network errors while typing; validated again on submit.
      }
    });
  }

  Future<void> _pickAvatar() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery, maxWidth: 256, imageQuality: 78);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() => _avatarBase64 = base64Encode(bytes));
    } catch (e) {
      if (!mounted) return;
      setState(() => _stepError = 'Could not pick avatar image: $e');
    }
  }

  Future<void> _completeStep1() async {
    if (_isCreatingPasskey) return;
    final nickname = _nicknameController.text.trim();
    final username = _usernameController.text.trim().toLowerCase();

    if (nickname.isEmpty) {
      setState(() => _stepError = 'Please enter a nickname.');
      return;
    }

    setState(() {
      _isCreatingPasskey = true;
      _stepError = null;
    });

    try {
      final check = await ref.read(passkeyRegistryProvider).checkUsernameAvailability(username);
      if (!mounted) return;
      if (!check.valid || !check.available) {
        setState(() {
          _usernameCheck = check;
          _stepError = check.reason ?? 'That username is already taken.';
        });
        return;
      }

      final passkey = await ref.read(passkeyRegistryProvider).createAndRegisterPasskey(
            username: username,
            nickname: nickname,
          );
      final profile = UserProfile(
        username: username,
        nickname: nickname,
        avatarBase64: _avatarBase64,
        passkeyCredentialId: passkey.credentialId,
        createdAt: DateTime.now().toUtc(),
      );
      await ref.read(komicoManagerProvider.notifier).saveProfile(profile);
      if (mounted && passkey.accessPassword != null) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: const Text('Encrypted Access Password'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Generated and encrypted locally with Android Keystore. It does not exist on any external server.',
                ),
                const SizedBox(height: 12),
                SelectableText(
                  passkey.accessPassword!,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: passkey.accessPassword!));
                },
                child: const Text('Copy'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Continue'),
              ),
            ],
          ),
        );
      }
      if (mounted) _goToStep(1);
    } catch (e) {
      if (mounted) {
        setState(() => _stepError = 'Could not generate Access Password: $e');
      }
    } finally {
      if (mounted) setState(() => _isCreatingPasskey = false);
    }
  }

  Future<void> _completeStep2() async {
    try {
      final current = ref.read(komicoManagerProvider).preferences;
      await ref.read(komicoManagerProvider.notifier).updatePreferences(
            current.copyWith(formats: _formats),
          );
      if (mounted) _goToStep(2);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save preferences: $e')),
      );
    }
  }

  Future<void> _requestStoragePermission() async {
    try {
      var status = await Permission.storage.request();
      if (!status.isGranted && !status.isLimited) {
        // Android 13+ deprecates READ_EXTERNAL_STORAGE; request media/photos permission as fallback.
        final photosStatus = await Permission.photos.request();
        if (photosStatus.isGranted || photosStatus.isLimited) {
          status = photosStatus;
        }
      }
      if (!mounted) return;
      setState(() => _storageGranted = status.isGranted || status.isLimited);
      if (status.isPermanentlyDenied) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Storage permission is permanently denied. Enable it in system settings.'),
            action: SnackBarAction(
              label: 'Settings',
              onPressed: () => openAppSettings(),
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not request storage permission: $e')),
      );
    }
  }

  Future<void> _requestNotificationsPermission() async {
    try {
      final status = await Permission.notification.request();
      if (!mounted) return;
      setState(() => _notificationsGranted = status.isGranted);
      if (status.isPermanentlyDenied) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Notification permission is permanently denied. Enable it in system settings.'),
            action: SnackBarAction(
              label: 'Settings',
              onPressed: () => openAppSettings(),
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not request notification permission: $e')),
      );
    }
  }

  Future<void> _toggleDiagnosticsPermission() async {
    final next = !_diagnosticsGranted;
    setState(() => _diagnosticsGranted = next);
    try {
      final current = ref.read(komicoManagerProvider).preferences;
      await ref.read(komicoManagerProvider.notifier).updatePreferences(
            current.copyWith(crashDiagnosticsEnabled: next),
          );
    } catch (e) {
      if (!mounted) return;
      setState(() => _diagnosticsGranted = !next);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update diagnostics setting: $e')),
      );
    }
  }

  Future<void> _finishOnboarding() async {
    if (_isFinishing) return;
    setState(() => _isFinishing = true);
    try {
      await ref.read(komicoManagerProvider.notifier).markOnboardingCompleted();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not complete setup: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isFinishing = false);
    }
  }

  void _goToStep(int next) {
    setState(() {
      _step = next;
      _stepError = null;
    });
    _pageController.animateToPage(
      next,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  void _showStepHelpSheet() {
    final (title, body) = switch (_step) {
      0 => (
          'Profile & Access Password',
          'Your nickname appears inside Komico, while your unique account is protected by an Android Keystore-encrypted Access Password that never leaves your device. Your profile JSON is stored in your own Google Drive or GitHub Secret Gist.',
        ),
      1 => (
          'Content Preferences',
          'Tap any format card to cycle between Like, Neutral, and Dislike. Liked formats are prioritized on Home and Clips, Neutral formats appear occasionally, and Disliked formats stay hidden unless you explicitly search for them.',
        ),
      2 => (
          'App Permissions',
          'Storage lets you save chapters offline and import .komico archives, Notifications alert you about downloads, and Crash Diagnostics is completely optional.',
        ),
      _ => (
          'Ready to Read',
          'You can change your UI Scale, reading layout, extensions, and cloud sync settings anytime from the Settings tab.',
        ),
    };

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(ctx).textTheme.headlineMedium),
            const SizedBox(height: 12),
            Text(body, style: Theme.of(ctx).textTheme.bodyLarge),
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final uiScale = ref.watch(uiScaleProvider);
    final spacing = KomicoSpacing(uiScale);

    return Scaffold(
      backgroundColor: KomicoPalette.canvas,
      body: KomicoAmbientBackground(
        child: SafeArea(
          child: Column(
            children: [
              // Minimal onboarding top bar with step indicator & "How this works [?]"
              Padding(
                padding: EdgeInsets.fromLTRB(spacing.horizontalPadding, 12, spacing.horizontalPadding, 8),
                child: Row(
                  children: [
                    if (_step > 0) ...[
                      IconButton(
                        onPressed: () => _goToStep(_step - 1),
                        icon: const Icon(Icons.arrow_back_rounded),
                        tooltip: 'Back',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Row(
                      children: List.generate(4, (i) {
                        final active = i <= _step;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          margin: const EdgeInsets.only(right: 6),
                          height: 6,
                          width: i == _step ? 28 : 10,
                          decoration: BoxDecoration(
                            color: active
                                ? KomicoPalette.primaryAccent
                                : Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        );
                      }),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: _showStepHelpSheet,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        foregroundColor: KomicoPalette.textSecondary,
                      ),
                      icon: const Icon(Icons.help_outline_rounded, size: 20),
                      label: const Text('How this works'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    _buildStep1Profile(spacing),
                    _buildStep2Preferences(spacing),
                    _buildStep3Permissions(spacing),
                    _buildStep4Completion(spacing),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStep1Profile(KomicoSpacing spacing) {
    Uint8List? avatarBytes;
    if (_avatarBase64 != null && _avatarBase64!.isNotEmpty) {
      try {
        avatarBytes = base64Decode(_avatarBase64!);
      } catch (_) {}
    }

    return SingleChildScrollView(
      padding: EdgeInsets.all(spacing.horizontalPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Set up your profile', style: Theme.of(context).textTheme.displaySmall),
          const SizedBox(height: 8),
          Text(
            'Choose a display nickname and unique handle secured by an Android-encrypted local Access Password.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          SizedBox(height: spacing.sectionGap),
          Center(
            child: InkWell(
              onTap: _pickAvatar,
              borderRadius: BorderRadius.circular(48),
              child: CircleAvatar(
                radius: 46,
                backgroundColor: KomicoPalette.glassFill(opacity: 0.10),
                backgroundImage: avatarBytes != null ? MemoryImage(avatarBytes) : null,
                child: avatarBytes == null
                    ? const Icon(Icons.add_a_photo_rounded, size: 28, color: KomicoPalette.textSecondary)
                    : null,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text('Profile Picture (Optional)', style: Theme.of(context).textTheme.bodyMedium),
          ),
          SizedBox(height: spacing.sectionGap),
          TextField(
            controller: _nicknameController,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Nickname',
              hintText: 'How Komico greets you',
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _usernameController,
            onChanged: _onUsernameChanged,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'Username',
              hintText: 'unique_handle',
              prefixText: '@',
              suffixIcon: _usernameCheck == null
                  ? null
                  : Icon(
                      _usernameCheck!.valid && _usernameCheck!.available
                          ? Icons.check_circle_rounded
                          : Icons.error_outline_rounded,
                      color: _usernameCheck!.valid && _usernameCheck!.available
                          ? Colors.greenAccent
                          : Colors.redAccent,
                    ),
              helperText: _usernameCheck?.reason ?? '3–24 lowercase letters, numbers, or underscores.',
            ),
          ),
          if (_stepError != null) ...[
            const SizedBox(height: 14),
            Text(_stepError!, style: const TextStyle(color: Color(0xFFFFB4AB))),
          ],
          SizedBox(height: spacing.sectionGap),
          ElevatedButton(
            onPressed: _isCreatingPasskey ? null : _completeStep1,
            child: Text(_isCreatingPasskey ? 'Encrypting Access Key…' : 'Continue & Create Access Key'),
          ),
        ],
      ),
    );
  }

  Widget _buildStep2Preferences(KomicoSpacing spacing) {
    return SingleChildScrollView(
      padding: EdgeInsets.all(spacing.horizontalPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('What do you love to read?', style: Theme.of(context).textTheme.displaySmall),
          const SizedBox(height: 8),
          Text(
            'Tap each format to cycle between Like, Neutral, and Dislike.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          SizedBox(height: spacing.sectionGap),
          ...ContentFormat.values.map((format) {
            final pref = _formats[format] ?? FormatPreference.neutral;
            final (bgColor, borderColor, icon, statusLabel) = switch (pref) {
              FormatPreference.like => (
                  KomicoPalette.primaryAccent.withValues(alpha: 0.24),
                  KomicoPalette.primaryAccent,
                  Icons.thumb_up_rounded,
                  'Like',
                ),
              FormatPreference.neutral => (
                  KomicoPalette.glassFill(opacity: 0.08),
                  KomicoPalette.glassBorder(opacity: 0.16),
                  Icons.remove_circle_outline_rounded,
                  'Neutral',
                ),
              FormatPreference.dislike => (
                  Colors.white.withValues(alpha: 0.03),
                  Colors.white.withValues(alpha: 0.08),
                  Icons.block_rounded,
                  'Dislike',
                ),
            };

            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => setState(() => _formats[format] = pref.next()),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  constraints: const BoxConstraints(minHeight: 68),
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: borderColor, width: 1.2),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        icon,
                        color: pref == FormatPreference.dislike
                            ? KomicoPalette.textSecondary.withValues(alpha: 0.45)
                            : KomicoPalette.textPrimary,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          format.displayName,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                decoration: pref == FormatPreference.dislike
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: pref == FormatPreference.dislike
                                    ? KomicoPalette.textSecondary.withValues(alpha: 0.55)
                                    : KomicoPalette.textPrimary,
                              ),
                        ),
                      ),
                      Text(
                        statusLabel,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: pref == FormatPreference.like
                              ? KomicoPalette.primaryAccent
                              : KomicoPalette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          SizedBox(height: spacing.sectionGap),
          ElevatedButton(
            onPressed: _completeStep2,
            child: const Text('Continue'),
          ),
        ],
      ),
    );
  }

  Widget _buildStep3Permissions(KomicoSpacing spacing) {
    return SingleChildScrollView(
      padding: EdgeInsets.all(spacing.horizontalPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Permissions', style: Theme.of(context).textTheme.displaySmall),
          const SizedBox(height: 8),
          Text(
            'Grant only what you need. Everything can be adjusted anytime in Settings.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          SizedBox(height: spacing.sectionGap),
          _PermissionCard(
            icon: Icons.folder_rounded,
            title: 'Storage & Downloads',
            description: 'Save chapters offline and import local .cbz, .cbr, .epub, or .komico files.',
            granted: _storageGranted,
            onGrant: _requestStoragePermission,
          ),
          const SizedBox(height: 14),
          _PermissionCard(
            icon: Icons.notifications_rounded,
            title: 'Notifications',
            description: 'Receive download progress and chapter update alerts.',
            granted: _notificationsGranted,
            onGrant: _requestNotificationsPermission,
          ),
          const SizedBox(height: 14),
          _PermissionCard(
            icon: Icons.health_and_safety_rounded,
            title: 'Crash Diagnostics (Optional)',
            description: 'Send anonymized crash logs to help keep Komico stable.',
            granted: _diagnosticsGranted,
            onGrant: _toggleDiagnosticsPermission,
          ),
          SizedBox(height: spacing.sectionGap),
          ElevatedButton(
            onPressed: () => _goToStep(3),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
  }

  Widget _buildStep4Completion(KomicoSpacing spacing) {
    return Padding(
      padding: EdgeInsets.all(spacing.horizontalPadding),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: KomicoLogoMark(size: 112)),
          SizedBox(height: spacing.sectionGap),
          Text(
            'Happy Reading',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.displaySmall,
          ),
          const SizedBox(height: 12),
          Text(
            'Your spacious, personal reading hub is ready.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: KomicoPalette.textSecondary,
                ),
          ),
          SizedBox(height: spacing.sectionGap * 1.4),
          ElevatedButton(
            onPressed: _isFinishing ? null : _finishOnboarding,
            child: Text(_isFinishing ? 'Starting…' : 'Start Journey'),
          ),
        ],
      ),
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.granted,
    required this.onGrant,
  });

  final IconData icon;
  final String title;
  final String description;
  final bool granted;
  final VoidCallback onGrant;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.all(18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, color: KomicoPalette.primaryAccent, size: 28),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(description, style: Theme.of(context).textTheme.bodyMedium),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ElevatedButton(
            onPressed: onGrant,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(86, 48),
              backgroundColor: granted ? Colors.green.shade700 : KomicoPalette.primaryAccent,
            ),
            child: Text(granted ? 'Granted' : 'Grant'),
          ),
        ],
      ),
    );
  }
}
