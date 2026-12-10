import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/shamiit_core.dart';

class PartnerActivationScreen extends StatefulWidget {
  final String? initialToken;
  const PartnerActivationScreen({super.key, this.initialToken});

  @override
  State<PartnerActivationScreen> createState() => _PartnerActivationScreenState();
}

class _PartnerActivationScreenState extends State<PartnerActivationScreen> {
  final _tokenCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _domainCtrl = TextEditingController();
  Map<String, dynamic>? _invite;
  bool _loading = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialToken != null && widget.initialToken!.isNotEmpty) {
      _tokenCtrl.text = widget.initialToken!;
      _lookup();
    }
  }

  @override
  void dispose() {
    _tokenCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _domainCtrl.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    if (_tokenCtrl.text.trim().isEmpty) return;
    setState(() => _loading = true);
    try {
      final res = await MasterApiService().get('/api/auth/activate-partner/${_tokenCtrl.text.trim()}');
      if (!mounted) return;
      final d = Map<String, dynamic>.from(res['data'] as Map);
      setState(() {
        _invite = d;
        _nameCtrl.text = d['full_name']?.toString() ?? '';
        _domainCtrl.text = d['primary_domain']?.toString() ?? '';
      });
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _activate() async {
    setState(() => _loading = true);
    try {
      await MasterApiService().post('/api/auth/activate-partner', {
        'token': _tokenCtrl.text.trim(),
        'owner_name': _nameCtrl.text.trim(),
        'owner_phone': _phoneCtrl.text.trim(),
        'primary_domain': _domainCtrl.text.trim(),
      });
      if (mounted) setState(() => _done = true);
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Partner Onboarding Activation')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: MasterSectionCard(
              title: _done ? 'Partner Activated!' : 'Activate Partner License',
              subtitle: 'Validate your SHAMIIT Partner invitation token.',
              child: _done
                  ? Column(
                      children: [
                        const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 48),
                        const SizedBox(height: 12),
                        const Text('Your EduSHAMIIT Partner account is now active.'),
                        const SizedBox(height: 16),
                        FilledButton(onPressed: () => context.go('/'), child: const Text('Return to Home')),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(controller: _tokenCtrl, decoration: const InputDecoration(labelText: 'Invitation Token')),
                        const SizedBox(height: 10),
                        OutlinedButton(onPressed: _loading ? null : _lookup, child: const Text('Verify Invitation Token')),
                        if (_invite != null) ...[
                          const Divider(height: 24),
                          Text('Partner: ${_invite!['company_name']} (${_invite!['partner_code']})', style: const TextStyle(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 10),
                          TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Owner Name')),
                          const SizedBox(height: 10),
                          TextField(controller: _phoneCtrl, decoration: const InputDecoration(labelText: 'Phone')),
                          const SizedBox(height: 10),
                          TextField(controller: _domainCtrl, decoration: const InputDecoration(labelText: 'Primary Partners Domain')),
                          const SizedBox(height: 14),
                          FilledButton(onPressed: _loading ? null : _activate, child: const Text('Complete Activation')),
                        ],
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
