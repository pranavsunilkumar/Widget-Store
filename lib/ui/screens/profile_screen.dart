import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../data/api_exception.dart';
import '../../models/user_profile.dart';
import '../../services/auth_service.dart';
import '../../services/cloud_sync_service.dart';
import '../../services/profile_service.dart';
import '../components/profile_avatar.dart';
import 'edit_profile_screen.dart';
import 'login_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _service = ProfileService();

  UserProfile? _profile;
  Uint8List? _avatar;
  bool _guest = false;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _setProfile(UserProfile profile) {
    _profile = profile;
    _avatar = profile.avatarBytes;
  }

  Future<void> _load() async {
    final auth = AuthService();
    if (await auth.getToken() == null) {
      final guest = await auth.isGuest();
      if (!mounted) return;
      setState(() {
        _guest = guest;
        _loading = false;
      });
      return;
    }

    // Show the saved copy immediately, then refresh from the server.
    final cached = await _service.cached();
    if (!mounted) return;
    setState(() {
      if (cached != null) _setProfile(cached);
      _loading = cached == null;
    });
    try {
      final fresh = await _service.fetch();
      if (!mounted) return;
      setState(() {
        _setProfile(fresh);
        _error = null;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.isUnauthorized ? 'Session expired. Log out and log in again.' : e.message;
        _loading = false;
      });
    }
  }

  Future<void> _edit() async {
    final profile = _profile;
    if (profile == null) return;
    final saved = await Navigator.of(context).push<UserProfile>(
      MaterialPageRoute(builder: (_) => EditProfileScreen(profile: profile)),
    );
    if (saved != null && mounted) {
      setState(() {
        _setProfile(saved);
        _error = null;
      });
    }
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(action)),
        ],
      ),
    );
    return result == true;
  }

  /// Uploads everything, then removes this account's data from the device so
  /// the next person to log in starts clean. The order matters: sync is
  /// stopped before local data is cleared so an emptied database is never
  /// pushed over the cloud copy.
  Future<void> _logout() async {
    final ok = await _confirm(
      title: 'Log out?',
      message: 'Your widgets and notebooks are saved to your account and will be removed from this '
          'device. Log in again to get them back.',
      action: 'Log out',
    );
    if (!ok || !mounted) return;

    setState(() => _busy = true);
    final sync = CloudSyncService();
    final syncError = await sync.flush();
    if (!mounted) return;
    if (syncError != null) {
      final force = await _confirm(
        title: "Couldn't back up your data",
        message: '$syncError\n\nIf you log out now, anything that has not been synced will be lost '
            'from this device.',
        action: 'Log out anyway',
      );
      if (!force || !mounted) {
        setState(() => _busy = false);
        return;
      }
    }

    sync.stop();
    await sync.clearLocalData();
    await _service.clearCache();
    await AuthService().logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  void _goToLogin() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        actions: [
          if (profile != null) IconButton(tooltip: 'Edit profile', icon: const Icon(Icons.edit_outlined), onPressed: _edit),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _guest
              ? _guestView(context)
              : profile == null
                  ? _errorView(context)
                  : _profileView(context, profile),
    );
  }

  Widget _guestView(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ProfileAvatar(name: '', radius: 52),
            const SizedBox(height: 16),
            Text('You are using the app without an account', style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            const Text(
              'Sign in to back up your widgets and notebooks and use them on any device.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton(onPressed: _goToLogin, child: const Text('Sign in or create account')),
          ],
        ),
      ),
    );
  }

  Widget _errorView(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error ?? 'Could not load your profile.', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: () {
                setState(() => _loading = true);
                _load();
              },
              child: const Text('Retry'),
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: _busy ? null : _logout, child: const Text('Log out')),
          ],
        ),
      ),
    );
  }

  Widget _profileView(BuildContext context, UserProfile profile) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final loc = MaterialLocalizations.of(context);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Center(child: ProfileAvatar(name: profile.name, bytes: _avatar, radius: 52)),
        const SizedBox(height: 12),
        Text(profile.name, style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
        Text(profile.email, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant), textAlign: TextAlign.center),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Card(
            color: scheme.errorContainer,
            child: ListTile(
              leading: Icon(Icons.error_outline, color: scheme.onErrorContainer),
              title: Text(_error!, style: TextStyle(color: scheme.onErrorContainer)),
            ),
          ),
        ],
        const SizedBox(height: 16),
        _syncCard(context),
        const SizedBox(height: 8),
        Card.outlined(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.phone_outlined),
                title: const Text('Phone'),
                subtitle: Text(profile.phone ?? 'Not set'),
              ),
              ListTile(
                leading: const Icon(Icons.cake_outlined),
                title: const Text('Date of birth'),
                subtitle: Text(profile.dob == null ? 'Not set' : loc.formatMediumDate(profile.dob!)),
              ),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('About'),
                subtitle: Text(profile.bio ?? 'Not set'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.tonalIcon(onPressed: _edit, icon: const Icon(Icons.edit_outlined), label: const Text('Edit profile')),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : _logout,
          icon: _busy
              ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.logout),
          label: const Text('Log out'),
          style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
        ),
      ],
    );
  }

  Widget _syncCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<SyncStatus>(
      valueListenable: CloudSyncService().status,
      builder: (context, status, _) {
        final IconData icon;
        final String title;
        if (status.syncing) {
          icon = Icons.sync;
          title = 'Syncing…';
        } else if (status.error != null) {
          icon = Icons.cloud_off_outlined;
          title = 'Sync failed';
        } else if (status.lastSynced != null) {
          icon = Icons.cloud_done_outlined;
          title = 'Backed up at ${TimeOfDay.fromDateTime(status.lastSynced!).format(context)}';
        } else {
          icon = Icons.cloud_outlined;
          title = 'Not synced yet';
        }
        return Card.outlined(
          child: ListTile(
            leading: Icon(icon, color: status.error != null ? scheme.error : null),
            title: Text(title),
            subtitle: status.error != null ? Text(status.error!) : const Text('Widgets, notebooks and notes'),
            trailing: TextButton(
              onPressed: status.syncing ? null : CloudSyncService().sync,
              child: const Text('Sync now'),
            ),
          ),
        );
      },
    );
  }
}
