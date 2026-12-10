import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:master_shamiit_com/utils/pick_file.dart';

class MasterProfileScreen extends ConsumerStatefulWidget {
  const MasterProfileScreen({super.key});

  @override
  ConsumerState<MasterProfileScreen> createState() => _MasterProfileScreenState();
}

class _MasterProfileScreenState extends ConsumerState<MasterProfileScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  bool _saving = false;
  Map<String, dynamic> _profile = {};
  Map<String, dynamic> _xp = {};
  List<Map<String, dynamic>> _sessions = [];

  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _deptCtrl = TextEditingController();
  final _desigCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _countryCtrl = TextEditingController();

  final _curPassCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();

  String _theme = 'Light';
  String _accentHex = '#10B981';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _deptCtrl.dispose();
    _desigCtrl.dispose();
    _bioCtrl.dispose();
    _cityCtrl.dispose();
    _countryCtrl.dispose();
    _curPassCtrl.dispose();
    _newPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await Future.wait([
        _api.get('/api/profile'),
        _api.get('/api/auth/sessions'),
      ]);
      final p = Map<String, dynamic>.from(res[0]['data'] ?? {});
      if (!mounted) return;
      setState(() {
        _profile = p;
        _xp = Map<String, dynamic>.from(p['xp'] ?? {});
        _sessions = List<Map<String, dynamic>>.from(
          (res[1]['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)),
        );
        _nameCtrl.text = '${p['full_name'] ?? ''}';
        _phoneCtrl.text = '${p['phone'] ?? ''}';
        _deptCtrl.text = '${p['department'] ?? ''}';
        _desigCtrl.text = '${p['designation'] ?? ''}';
        _bioCtrl.text = '${p['bio'] ?? ''}';
        _cityCtrl.text = '${p['city'] ?? ''}';
        _countryCtrl.text = '${p['country'] ?? 'India'}';
        _theme = '${p['preferred_theme'] ?? 'Light'}';
        _accentHex = '${p['preferred_primary_color'] ?? '#10B981'}';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _saveProfile() async {
    setState(() => _saving = true);
    try {
      final res = await _api.put('/api/profile', {
        'full_name': _nameCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'department': _deptCtrl.text.trim(),
        'designation': _desigCtrl.text.trim(),
        'bio': _bioCtrl.text.trim(),
        'city': _cityCtrl.text.trim(),
        'country': _countryCtrl.text.trim(),
        'preferred_theme': _theme,
        'preferred_primary_color': _accentHex,
      });
      await ref.read(masterAppearanceProvider.notifier).setAppearance(theme: _theme, colorHex: _accentHex);
      final updated = Map<String, dynamic>.from(res['data'] ?? {});
      ref.read(masterAuthProvider.notifier).updateUserLocal(updated);
      if (!mounted) return;
      showMasterToast(context, 'Profile & appearance saved');
    } catch (e) {
      if (!mounted) return;
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _changePassword() async {
    if (_curPassCtrl.text.isEmpty || _newPassCtrl.text.length < 8) {
      showMasterToast(context, 'Enter current password & at least 8 characters for new password', isError: true);
      return;
    }
    try {
      await _api.post('/api/profile/password', {
        'current_password': _curPassCtrl.text,
        'new_password': _newPassCtrl.text,
      });
      _curPassCtrl.clear();
      _newPassCtrl.clear();
      if (!mounted) return;
      showMasterToast(context, 'Password updated cleanly');
    } catch (e) {
      if (!mounted) return;
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _setupMfa() async {
    try {
      final res = await _api.post('/api/auth/mfa/setup', {});
      final data = Map<String, dynamic>.from(res['data'] ?? {});
      final secret = '${data['secret'] ?? ''}';
      final uri = '${data['otpauth_uri'] ?? ''}';
      final codeCtrl = TextEditingController();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Configure TOTP Two-Factor Auth'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Add this secret key into Google Authenticator / 1Password, then enter a 6-digit code:'),
                const SizedBox(height: 10),
                SelectableText('Secret: $secret', style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                SelectableText(uri, style: const TextStyle(fontSize: 11, fontFamily: 'monospace')),
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: secret));
                    showMasterToast(ctx, 'TOTP Secret copied');
                  },
                  icon: const Icon(Icons.copy, size: 14),
                  label: const Text('Copy Secret'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: codeCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '6-Digit Verification Code'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                try {
                  final conf = await _api.post('/api/auth/mfa/confirm', {
                    'secret': secret,
                    'code': codeCtrl.text.trim(),
                  });
                  final backups = (conf['data'] ?? {})['backup_codes'] as List? ?? [];
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  if (mounted) {
                    showMasterToast(context, '2FA Enabled! Backup codes: ${backups.join(', ')}');
                    _load();
                  }
                } catch (e) {
                  if (ctx.mounted) showMasterToast(ctx, e.toString().replaceFirst('Exception: ', ''), isError: true);
                }
              },
              child: const Text('Verify & Enable'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _disableMfa() async {
    try {
      await _api.post('/api/auth/mfa/disable', {});
      if (!mounted) return;
      showMasterToast(context, 'Two-Factor Authentication disabled');
      _load();
    } catch (e) {
      if (!mounted) return;
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final appearance = ref.watch(masterAppearanceProvider);
    final activeTheme = appearance.themeMode == ThemeMode.dark ? 'Dark' : 'Light';
    final mfaEnabled = _profile['mfa_enabled'] == true;
    final accents = ['#10B981', '#0EA5E9', '#6366F1', '#8B5CF6', '#F59E0B', '#EF4444'];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'ACCOUNT & APPEARANCE',
            title: 'My Company Profile',
            subtitle: '${_profile['email'] ?? ''} • Level ${_xp['current_level'] ?? 1} (${_xp['total_xp'] ?? 0} XP) • ${_profile['role_name'] ?? ''}',
            icon: Icons.manage_accounts_outlined,
            onRefresh: _load,
            actions: [
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await pickUploadFile(accept: 'image/*,.pdf');
                  if (picked == null) return;
                  try {
                    final res = await _api.uploadBytes(
                      '/api/storage/upload',
                      bytes: picked.bytes,
                      filename: picked.name,
                      fields: {'bucket': 'avatars', 'category': 'avatar'},
                    );
                    final url = '${(res['data'] ?? {})['public_url'] ?? ''}';
                    ref.read(masterAuthProvider.notifier).updateUserLocal({'avatar_url': url});
                    if (!mounted) return;
                    showMasterToast(context, 'Avatar stored in Supabase Storage');
                    _load();
                  } catch (e) {
                    if (!mounted) return;
                    showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
                  }
                },
                icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                label: const Text('Upload Avatar'),
              ),
              FilledButton.icon(
                onPressed: _saving ? null : _saveProfile,
                icon: const Icon(Icons.save_outlined, size: 18),
                label: Text(_saving ? 'Saving...' : 'Save Profile & Theme'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final profileCard = MasterSectionCard(
                title: 'Personal Details & Appearance',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        SizedBox(width: 240, child: TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Full Name'))),
                        SizedBox(width: 200, child: TextField(controller: _phoneCtrl, decoration: const InputDecoration(labelText: 'Phone'))),
                        SizedBox(width: 220, child: TextField(controller: _deptCtrl, decoration: const InputDecoration(labelText: 'Department'))),
                        SizedBox(width: 220, child: TextField(controller: _desigCtrl, decoration: const InputDecoration(labelText: 'Designation'))),
                        SizedBox(width: 200, child: TextField(controller: _cityCtrl, decoration: const InputDecoration(labelText: 'City'))),
                        SizedBox(width: 200, child: TextField(controller: _countryCtrl, decoration: const InputDecoration(labelText: 'Country'))),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(controller: _bioCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Bio / Executive Role Summary')),
                    const SizedBox(height: 16),
                    const Text('Interface Theme & Accent Color', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: 'Light', icon: Icon(Icons.light_mode_outlined, size: 16), label: Text('Light')),
                            ButtonSegment(value: 'Dark', icon: Icon(Icons.dark_mode_outlined, size: 16), label: Text('Dark')),
                          ],
                          selected: {activeTheme},
                          onSelectionChanged: (s) async {
                            final next = s.first;
                            setState(() => _theme = next);
                            await ref.read(masterAppearanceProvider.notifier).setAppearance(theme: next);
                            await _api.put('/api/profile', {'preferred_theme': next});
                          },
                        ),
                        ...accents.map((hex) {
                          final val = int.parse('FF${hex.replaceAll('#', '')}', radix: 16);
                          final selected = _accentHex.toUpperCase() == hex.toUpperCase();
                          return InkWell(
                            onTap: () async {
                              setState(() => _accentHex = hex);
                              await ref.read(masterAppearanceProvider.notifier).setAppearance(colorHex: hex);
                            },
                            borderRadius: BorderRadius.circular(20),
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: Color(val),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: selected ? Theme.of(context).colorScheme.onSurface : Colors.transparent,
                                  width: 2.5,
                                ),
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ],
                ),
              );

              final securityCard = Column(
                children: [
                  MasterSectionCard(
                    title: 'Security & Two-Factor Auth (TOTP)',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                mfaEnabled ? 'Two-Factor Authentication is ACTIVE' : 'Two-Factor Authentication is OFF',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            MasterStatusBadge(mfaEnabled ? 'active' : 'pending'),
                          ],
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: mfaEnabled ? _disableMfa : _setupMfa,
                          icon: Icon(mfaEnabled ? Icons.lock_open_outlined : Icons.security_outlined, size: 18),
                          label: Text(mfaEnabled ? 'Disable 2FA' : 'Enable TOTP 2FA'),
                        ),
                        const Divider(height: 24),
                        const Text('Change Password', style: TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        TextField(controller: _curPassCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Current Password')),
                        const SizedBox(height: 8),
                        TextField(controller: _newPassCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'New Password (min 8 chars)')),
                        const SizedBox(height: 10),
                        OutlinedButton(onPressed: _changePassword, child: const Text('Update Password')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  MasterSectionCard(
                    title: 'Active Login Sessions (${_sessions.length})',
                    child: Column(
                      children: _sessions.map((s) {
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.devices_outlined, size: 18),
                          title: Text('${s['ip_address'] ?? 'unknown'}', style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text('${s['user_agent'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: IconButton(
                            icon: const Icon(Icons.logout, size: 18),
                            tooltip: 'Revoke Session',
                            onPressed: () async {
                              await _api.delete('/api/auth/sessions/${s['id']}');
                              if (mounted) _load();
                            },
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              );

              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: profileCard),
                    const SizedBox(width: 16),
                    Expanded(flex: 5, child: securityCard),
                  ],
                );
              }
              return Column(
                children: [
                  profileCard,
                  const SizedBox(height: 16),
                  securityCard,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
