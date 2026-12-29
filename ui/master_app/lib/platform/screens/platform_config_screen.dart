import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shamiit_core/shamiit_core.dart';

import '../platform_providers.dart';

import 'platform_config_dialogs.dart';

class PlatformConfigScreen extends ConsumerStatefulWidget {
  final int initialTab;
  const PlatformConfigScreen({super.key, this.initialTab = 0});

  @override
  ConsumerState<PlatformConfigScreen> createState() =>
      _PlatformConfigScreenState();
}

class _PlatformConfigScreenState extends ConsumerState<PlatformConfigScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  StreamSubscription<TabSyncEvent>? _tabSyncSub;
  bool _loading = true;
  bool _saving = false;
  bool _uploadingAsset = false;
  String? _error;

  static const _configTabKeys = [
    'platform.configuration.tab.general.view',
    'platform.configuration.tab.security.view',
    'platform.configuration.tab.providers.view',
    'platform.configuration.tab.operations.view',
    'platform.configuration.tab.versions.view',
    'platform.configuration.tab.lookups.view',
  ];

  bool _canViewConfigTab(int idx) {
    if (idx < 0 || idx >= _configTabKeys.length) return false;
    return ref.read(platformAuthProvider).canViewTab(_configTabKeys[idx]);
  }

  List<int> _visibleConfigTabs() => [
        for (int i = 0; i < _configTabKeys.length; i++)
          if (_canViewConfigTab(i)) i,
      ];

  int _resolveConfigTab(int preferred) {
    final clamped = preferred.clamp(0, 5);
    if (_canViewConfigTab(clamped)) return clamped;
    final visible = _visibleConfigTabs();
    return visible.isNotEmpty ? visible.first : clamped;
  }

  bool get _canUpdateConfig =>
      ref.read(platformAuthProvider).canUpdateModule('configuration');
  bool get _canAddLookupOption => ref
      .read(platformAuthProvider)
      .hasAnyPermission(const ['platform.lookups.crud.create', 'platform.configuration.crud.create']);

  List<Map<String, dynamic>> _settings = [];
  List<Map<String, dynamic>> _versions = [];
  Map<String, dynamic> _summary = {};
  Map<String, dynamic> _gatewayOverview = {};
  final Map<String, Map<String, dynamic>> _draftByKey = {};
  final Map<String, Map<String, TextEditingController>> _secretCtrls = {};

  String _versionFilterKey = 'ALL';
  String _selectedLookupKey = 'INSTITUTE_STATUS';

  @override
  void initState() {
    super.initState();
    final startTab = _resolveConfigTab(widget.initialTab);
    _tabCtrl = TabController(
      length: 6,
      vsync: this,
      initialIndex: startTab,
    );
    if (startTab != widget.initialTab) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        syncAdminTabUrl('/platform/config', startTab);
        final router = GoRouter.maybeOf(context);
        final target = '/platform/config?tab=$startTab';
        if (router != null &&
            GoRouterState.of(context).uri.toString() != target) {
          router.go(target);
        }
      });
    }
    _tabCtrl.addListener(() {
      if (!_tabCtrl.indexIsChanging) {
        final idx = _tabCtrl.index;
        syncAdminTabUrl('/platform/config', idx);
        if (mounted) {
          final router = GoRouter.maybeOf(context);
          final target = '/platform/config?tab=$idx';
          if (router != null &&
              GoRouterState.of(context).uri.toString() != target) {
            router.go(target);
          }
        }
      }
    });
    _tabSyncSub = listenTabSyncForPath('/platform/config', (tab) {
      if (!mounted) return;
      final target = _resolveConfigTab(tab);
      if (_tabCtrl.index != target) {
        _tabCtrl.animateTo(target);
        setState(() {});
      }
    });
    _load();
  }

  @override
  void didUpdateWidget(PlatformConfigScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      final target = _resolveConfigTab(widget.initialTab);
      if (_tabCtrl.index != target) _tabCtrl.animateTo(target);
    }
  }

  @override
  void dispose() {
    _tabSyncSub?.cancel();
    for (final m in _secretCtrls.values) {
      for (final c in m.values) {
        c.dispose();
      }
    }
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ApiService().get('/platform/config', useCache: false);
      try {
        final gwRes = await ApiService().get('/platform/config/payment_gateway/overview', useCache: false);
        if (gwRes['success'] == true && gwRes['data'] is Map) {
          _gatewayOverview = Map<String, dynamic>.from(gwRes['data'] as Map);
        }
      } catch (_) {}
      await ref.read(platformLookupsProvider.notifier).load(force: true);
      if (res['success'] == true && res['data'] is Map) {
        final d = res['data'] as Map;
        final rawSettings = (d['settings'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _draftByKey.clear();
        for (final s in rawSettings) {
          final key = '${s['setting_key']}';
          _draftByKey[key] =
              Map<String, dynamic>.from(s['value_json'] as Map? ?? {});
          final masked =
              (s['secret_masked_fields'] as List<dynamic>? ?? []).map((e) => '$e');
          final mapCtrls = _secretCtrls.putIfAbsent(key, () => {});
          for (final f in masked) {
            mapCtrls.putIfAbsent(f, () => TextEditingController());
            mapCtrls[f]!.clear();
          }
        }
        if (!mounted) return;
        setState(() {
          _settings = rawSettings;
          _versions = (d['versions'] as List<dynamic>? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _summary = Map<String, dynamic>.from(d['summary'] as Map? ?? {});
          _loading = false;
        });
      } else {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = 'Unexpected configuration response.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Map<String, dynamic>? _settingMeta(String key) {
    for (final s in _settings) {
      if ('${s['setting_key']}' == key) return s;
    }
    return null;
  }

  Map<String, dynamic> _draft(String key) =>
      _draftByKey.putIfAbsent(key, () => <String, dynamic>{});

  Future<void> _saveNamespace(
    String key, {
    String? defaultNote,
  }) async {
    setState(() => _saving = true);
    try {
      final payload = Map<String, dynamic>.from(_draft(key));
      final secCtrls = _secretCtrls[key] ?? {};
      secCtrls.forEach((field, ctrl) {
        final v = ctrl.text.trim();
        if (v.isNotEmpty) {
          payload[field] = v;
        }
      });
      await ApiService().put('/platform/config/$key', {
        'value_json': payload,
        'change_note': defaultNote ?? 'Updated $key via Global Control Plane',
      });
      if (key == 'branding') {
        await ref.read(systemConfigProvider.notifier).loadConfig();
      }
      if (mounted) {
        showPlatformToast(context, '$key saved & committed to version history.');
      }
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _testProvider(String key) async {
    setState(() => _saving = true);
    try {
      final res = await ApiService().post('/platform/config/$key/test-connection', {});
      final data = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      if (mounted) {
        await showProviderTestResultDialog(context, result: data);
      }
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _rollbackVersion(Map<String, dynamic> ver) async {
    final confirm = await showPlatformConfirmDialog(
      context,
      title: 'Rollback ${ver['setting_key']} to v${ver['version']}?',
      message:
          'Creates a new active revision restoring the configuration snapshot from v${ver['version']}.',
      confirmLabel: 'Confirm Rollback',
      confirmColor: Theme.of(context).colorScheme.primary,
    );
    if (!confirm) return;
    setState(() => _saving = true);
    try {
      await ApiService().post(
        '/platform/config/${ver['setting_key']}/rollback/${ver['version']}',
        {},
      );
      if ('${ver['setting_key']}' == 'branding') {
        await ref.read(systemConfigProvider.notifier).loadConfig();
      }
      if (mounted) showPlatformToast(context, 'Configuration rolled back.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _exportJsonSnapshot() {
    final snap = const JsonEncoder.withIndent('  ').convert({
      'summary': _summary,
      'settings': _settings,
    });
    downloadFile(snap, 'shamiit_global_config_snapshot.json');
    showPlatformToast(context, 'Global configuration JSON exported.');
  }

  Color _parseHexColor(String? hex, Color fallback) {
    final clean = (hex ?? '').replaceAll('#', '').trim();
    if (clean.length == 6) {
      final v = int.tryParse('FF$clean', radix: 16);
      if (v != null) return Color(v);
    }
    return fallback;
  }

  Future<Uint8List?> _cropBrandingImage(XFile image, String title) async {
    try {
      final cropped = await ImageCropper().cropImage(
        sourcePath: image.path,
        aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: title,
            toolbarColor: const Color(0xFF0F172A),
            toolbarWidgetColor: Colors.white,
            initAspectRatio: CropAspectRatioPreset.square,
            lockAspectRatio: true,
          ),
          IOSUiSettings(title: title, aspectRatioLockEnabled: true),
          WebUiSettings(
            context: context,
            presentStyle: WebPresentStyle.dialog,
            size: const CropperSize(width: 240, height: 240),
            zoomable: true,
            rotatable: true,
            scalable: true,
          ),
        ],
      );
      return cropped != null ? await cropped.readAsBytes() : null;
    } catch (_) {
      return await image.readAsBytes();
    }
  }

  Future<void> _pickAndUploadBrandAsset({
    required String fileType,
    required String fieldKey,
    required String title,
  }) async {
    try {
      final picker = ImagePicker();
      final XFile? image = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1000,
        imageQuality: 90,
      );
      if (image == null) return;
      final bytes = await _cropBrandingImage(image, title);
      if (bytes == null) return;

      if (mounted) setState(() => _uploadingAsset = true);
      final res = await ApiService().multipartPostBytes(
        '/platform/config/upload?file_type=$fileType',
        bytes,
        image.name,
        'file',
      );
      if (!mounted) return;
      final url = (res['data']?['url'] ?? '').toString().trim();
      if (res['success'] == true && url.isNotEmpty) {
        setState(() {
          _draft('branding')[fieldKey] = url;
        });
        showPlatformToast(
          context,
          '$title uploaded! Click "Save Branding" to publish.',
        );
      } else {
        showPlatformToast(context, 'Upload failed: invalid response', isError: true);
      }
    } catch (e) {
      if (mounted) showPlatformToast(context, 'Upload failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _uploadingAsset = false);
    }
  }

  void _showBrandAssetUrlDialog(String title, String fieldKey) {
    final branding = _draft('branding');
    final ctrl = TextEditingController(text: '${branding[fieldKey] ?? ''}');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Set $title URL'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            hintText: 'https://your-domain.com/logo.png',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              setState(() => branding[fieldKey] = ctrl.text.trim());
              Navigator.pop(ctx);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
  }

  Widget _buildBrandAssetCard({
    required String title,
    required String hint,
    required String fieldKey,
    required String fileType,
    required Map<String, dynamic> branding,
    double previewSize = 76,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rawUrl = '${branding[fieldKey] ?? ''}'.trim();
    return Container(
      width: 370,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: _uploadingAsset
                ? null
                : () => _pickAndUploadBrandAsset(
                      fileType: fileType,
                      fieldKey: fieldKey,
                      title: title,
                    ),
            child: Container(
              width: previewSize,
              height: previewSize,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF111827) : Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                ),
              ),
              child: rawUrl.isNotEmpty
                  ? Image.network(
                      AppConfig.resolveUrl(rawUrl),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Center(
                        child: Icon(Icons.broken_image_outlined, color: Colors.red, size: 22),
                      ),
                    )
                  : Image.asset(
                      'assets/images/shamiit_logo.png',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Icon(
                        Icons.add_photo_alternate_outlined,
                        size: 24,
                        color: isDark ? Colors.white54 : Colors.grey,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 2),
                Text(hint, style: TextStyle(fontSize: 11, color: Colors.grey[600])),
                const SizedBox(height: 8),
                if (_canUpdateConfig)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _uploadingAsset
                            ? null
                            : () => _pickAndUploadBrandAsset(
                                  fileType: fileType,
                                  fieldKey: fieldKey,
                                  title: title,
                                ),
                        icon: const Icon(Icons.cloud_upload_outlined, size: 15),
                        label: Text(_uploadingAsset ? 'Uploading...' : 'Upload'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _uploadingAsset
                            ? null
                            : () => _showBrandAssetUrlDialog(title, fieldKey),
                        icon: const Icon(Icons.link_rounded, size: 15),
                        label: const Text('URL'),
                      ),
                      if (rawUrl.isNotEmpty)
                        IconButton(
                          tooltip: 'Remove custom image',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.delete_outline,
                              size: 18, color: Color(0xFFEF4444)),
                          onPressed: () =>
                              setState(() => branding[fieldKey] = ''),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final lookups = ref.watch(platformLookupsProvider);

    final nsCount = _summary['total_namespaces'] ?? _settings.length;
    final revCount = _summary['total_versions'] ?? _versions.length;
    final maintEnabled = _summary['maintenance_enabled'] == true ||
        _draft('maintenance_mode')['enabled'] == true;
    final mfaEnforced = _summary['mfa_enforced'] == true ||
        _draft('security_defaults')['enforce_platform_mfa'] == true;
    final ffEnabled = _summary['feature_flags_enabled'] ?? 0;
    final ffTotal = _summary['feature_flags_total'] ?? 0;

    return PlatformTabbedScaffold(
      loading: _loading && _summary.isEmpty,
      error: _summary.isEmpty ? _error : null,
      onRetry: _load,
      headerWidgets: [
                PlatformPageHeader(
                  eyebrow: 'Company Governance',
                  title: 'Company Configuration & Control Plane',
                  subtitle:
                      'Legal company identity, uploaded brand logo & favicon, Zero-Trust security, provider diagnostics, kill-switches & rollback.',
                  icon: Icons.tune_rounded,
                  isLoading: _loading || _saving || _uploadingAsset,
                  onRefresh: _load,
                  actions: [
                    if (ref.watch(platformAuthProvider).canReadModule('website'))
                      PlatformPageHeader.secondaryButton(
                        context: context,
                        onPressed: () => context.go('/platform/website'),
                        icon: Icons.web_rounded,
                        label: 'Website & Careers CMS',
                      ),
                    PlatformPageHeader.secondaryButton(
                      context: context,
                      onPressed: _exportJsonSnapshot,
                      icon: Icons.download_rounded,
                      label: 'Export JSON',
                    ),
                    if (_canViewConfigTab(4))
                      PlatformPageHeader.primaryButton(
                        onPressed: () => _tabCtrl.animateTo(4),
                        icon: Icons.history_rounded,
                        label: 'Audit & Rollback',
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (ctx, c) {
                    final w = c.maxWidth;
                    final cols = w >= 1200 ? 5 : (w >= 760 ? 3 : 2);
                    final cardW = (w - (cols - 1) * 10) / cols;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        SizedBox(
                          width: cardW,
                          child: PlatformKpiCard(
                            label: 'Config Namespaces',
                            value: '$nsCount Active',
                            sublabel: '$revCount version snapshots',
                            icon: Icons.layers_rounded,
                            color: primary,
                          ),
                        ),
                        SizedBox(
                          width: cardW,
                          child: PlatformKpiCard(
                            label: 'Platform Status',
                            value: maintEnabled ? 'MAINTENANCE' : 'OPERATIONAL',
                            sublabel: maintEnabled
                                ? 'Tenant traffic gated'
                                : 'All tenant cells live',
                            icon: maintEnabled
                                ? Icons.engineering_rounded
                                : Icons.check_circle_rounded,
                            color: maintEnabled
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF10B981),
                          ),
                        ),
                        SizedBox(
                          width: cardW,
                          child: PlatformKpiCard(
                            label: 'Zero-Trust Auth',
                            value: mfaEnforced ? 'MFA Enforced' : 'Standard',
                            sublabel:
                                '${_draft('security_defaults')['rate_limit_rpm'] ?? 120} RPM API guard',
                            icon: Icons.security_rounded,
                            color: mfaEnforced
                                ? const Color(0xFF10B981)
                                : const Color(0xFF3B82F6),
                          ),
                        ),
                        SizedBox(
                          width: cardW,
                          child: PlatformKpiCard(
                            label: 'Feature Kill-Switches',
                            value: '$ffEnabled / $ffTotal Live',
                            sublabel: 'Global SaaS capability flags',
                            icon: Icons.toggle_on_rounded,
                            color: const Color(0xFF8B5CF6),
                          ),
                        ),
                        SizedBox(
                          width: cardW,
                          child: PlatformKpiCard(
                            label: 'Gateway & Vault',
                            value: '${_summary['payment_mode'] ?? 'TEST'} Mode',
                            sublabel:
                                '${_summary['vault_secrets_count'] ?? 0} vault secrets active',
                            icon: Icons.vpn_key_rounded,
                            color: const Color(0xFF0EA5E9),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
      ],
      tabBar: Builder(builder: (context) {
        final visibleTabs = _visibleConfigTabs();
        if (visibleTabs.isNotEmpty && !visibleTabs.contains(_tabCtrl.index)) {
          final fallback = visibleTabs.first;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _tabCtrl.index != fallback) {
              _tabCtrl.animateTo(fallback);
              setState(() {});
            }
          });
        }
        return PlatformTabBar(
          controller: _tabCtrl,
          visibleIndices: visibleTabs,
          tabs: const [
            PlatformTabItem('General & Branding', icon: Icons.palette_outlined),
            PlatformTabItem('Security & API', icon: Icons.shield_outlined),
            PlatformTabItem('Providers & Gateways', icon: Icons.hub_outlined),
            PlatformTabItem('Operations & Flags', icon: Icons.toggle_on_outlined),
            PlatformTabItem('Version History', icon: Icons.history_rounded),
            PlatformTabItem('Lookups', icon: Icons.list_alt_rounded),
          ],
        );
      }),
      body: Builder(
        builder: (ctx) {
          final showRail = MediaQuery.sizeOf(ctx).width >= 1220;
          final tabView = TabBarView(
            physics: const NeverScrollableScrollPhysics(),
            controller: _tabCtrl,
            children: [
              _buildBrandingAndDefaultsTab(primary),
              _buildSecurityAndApiTab(primary),
              _buildProvidersTab(primary),
              _buildOperationsAndFlagsTab(primary),
              _buildVersionsTab(primary),
              _buildLookupsTab(lookups),
            ],
          );
          if (!showRail) {
            return tabView;
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 7, child: tabView),
              const SizedBox(width: 16),
              SizedBox(
                width: 330,
                child: SingleChildScrollView(
                  child: _buildControlPlaneSideRail(primary),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildBrandingAndDefaultsTab(Color primary) {
    final branding = _draft('branding');
    final acad = _draft('academic_defaults');
    final brandColor = _parseHexColor('${branding['primary_color']}', primary);
    final accentColor =
        _parseHexColor('${branding['accent_color']}', const Color(0xFF06B6D4));

    return SingleChildScrollView(
      child: Column(
        children: [
          PlatformSectionCard(
            title: 'Company Identity, Brand Logo & White-Label Theme',
            subtitle:
                'Version v${_settingMeta('branding')?['version'] ?? 1} • Applied across Cloud Console, Sidebar, Login, Payslips, Offer Letters & Emails',
            trailing: [
              if (_canUpdateConfig)
                PlatformPageHeader.primaryButton(
                  onPressed: (_saving || _uploadingAsset)
                      ? null
                      : () => _saveNamespace('branding'),
                  icon: Icons.save_rounded,
                  label: 'Save Branding',
                ),
            ],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _buildBrandAssetCard(
                      title: 'Company Logo',
                      hint: 'Square 1:1 PNG/JPG/SVG • Used across sidebar, login, payslips & emails',
                      fieldKey: 'logo_url',
                      fileType: 'logo',
                      branding: branding,
                    ),
                    _buildBrandAssetCard(
                      title: 'Browser Favicon',
                      hint: 'Square icon for browser tab & portal bookmarks',
                      fieldKey: 'favicon_url',
                      fileType: 'favicon',
                      branding: branding,
                      previewSize: 64,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _fieldBox(
                      label: 'Legal Company Name',
                      initial:
                          '${branding['company_name'] ?? 'Shami Innovation & Technologies LLP'}',
                      width: 310,
                      onChanged: (v) => branding['company_name'] = v,
                    ),
                    _fieldBox(
                      label: 'Platform Display Name (Short)',
                      initial: '${branding['platform_name'] ?? 'SHAMIIT Cloud'}',
                      width: 240,
                      onChanged: (v) => branding['platform_name'] = v,
                    ),
                    _fieldBox(
                      label: 'Support Email',
                      initial:
                          '${branding['support_email'] ?? 'support@shamiit.com'}',
                      width: 240,
                      onChanged: (v) => branding['support_email'] = v,
                    ),
                    _fieldBox(
                      label: 'Platform Tagline',
                      initial:
                          '${branding['tagline'] ?? 'Partner & Corporate Operations Platform'}',
                      width: 340,
                      onChanged: (v) => branding['tagline'] = v,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _fieldBox(
                      label: 'Primary Hex (#)',
                      initial: '${branding['primary_color'] ?? '#10B981'}',
                      width: 170,
                      onChanged: (v) => setState(() => branding['primary_color'] = v),
                    ),
                    _fieldBox(
                      label: 'Accent Hex (#)',
                      initial: '${branding['accent_color'] ?? '#06B6D4'}',
                      width: 170,
                      onChanged: (v) => setState(() => branding['accent_color'] = v),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [brandColor, accentColor]),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        'Live Brand Gradient Preview',
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PlatformSectionCard(
            title: 'Contact, Login Banner & Official Document Footer',
            subtitle:
                'Synced to System Configuration, login portal, payslips, offer letters & public pages',
            trailing: [
              if (_canUpdateConfig)
                PlatformPageHeader.secondaryButton(
                  context: context,
                  onPressed: (_saving || _uploadingAsset)
                      ? null
                      : () => _saveNamespace('branding',
                          defaultNote: 'Updated contact & portal copy'),
                  icon: Icons.save_outlined,
                  label: 'Save Identity Copy',
                ),
            ],
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _fieldBox(
                  label: 'Support Phone',
                  initial: '${branding['contact_phone'] ?? '+91 98765 43210'}',
                  width: 220,
                  onChanged: (v) => branding['contact_phone'] = v,
                ),
                _fieldBox(
                  label: 'Headquarters / Office Address',
                  initial:
                      '${branding['contact_address'] ?? 'Shami Innovation & Technologies LLP, Sector 62, Noida, UP - 201309, India'}',
                  width: 440,
                  onChanged: (v) => branding['contact_address'] = v,
                ),
                _fieldBox(
                  label: 'Login Portal Message',
                  initial:
                      '${branding['login_page_message'] ?? 'Welcome to SHAMIIT Corporate Control Plane.'}',
                  width: 340,
                  onChanged: (v) => branding['login_page_message'] = v,
                ),
                _fieldBox(
                  label: 'Footer Copyright Notice',
                  initial:
                      '${branding['footer_copyright'] ?? '© 2026 Shami Innovation & Technologies LLP (SHAMIIT). All rights reserved.'}',
                  width: 380,
                  onChanged: (v) => branding['footer_copyright'] = v,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PlatformSectionCard(
            title: 'Regional Locale & Onboarding Defaults',
            subtitle:
                'Version v${_settingMeta('academic_defaults')?['version'] ?? 1} • Default settings provisioned to newly onboarded institutes',
            trailing: [
              if (_canUpdateConfig)
                PlatformPageHeader.primaryButton(
                  onPressed:
                      _saving ? null : () => _saveNamespace('academic_defaults'),
                  icon: Icons.save_rounded,
                  label: 'Save Defaults',
                ),
            ],
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 240,
                  child: AppSearchableDropdownFormField<String>(
                    value: '${acad['default_timezone'] ?? 'Asia/Kolkata'}',
                    labelText: 'Default Timezone',
                    items: SystemLookupService.instance.cachedCodes(
                      'TIMEZONE',
                      platformMode: true,
                      fallback: const [
                        'Asia/Kolkata',
                        'UTC',
                        'Asia/Singapore',
                        'Asia/Dubai',
                        'America/New_York',
                      ],
                    ),
                    onChanged: (v) {
                      if (v != null) setState(() => acad['default_timezone'] = v);
                    },
                  ),
                ),
                SizedBox(
                  width: 210,
                  child: AppSearchableDropdownFormField<String>(
                    value: '${acad['default_date_format'] ?? 'DD/MM/YYYY'}',
                    labelText: 'Date Format',
                    items: SystemLookupService.instance.cachedCodes(
                      'DATE_FORMAT',
                      platformMode: true,
                      fallback: const [
                        'DD/MM/YYYY',
                        'YYYY-MM-DD',
                        'MM/DD/YYYY',
                      ],
                    ),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => acad['default_date_format'] = v);
                      }
                    },
                  ),
                ),
                _fieldBox(
                  label: 'Default Academic Year',
                  initial: '${acad['default_academic_year'] ?? '2026-2027'}',
                  width: 190,
                  onChanged: (v) => acad['default_academic_year'] = v,
                ),
                _fieldBox(
                  label: 'Default Trial (Days)',
                  initial: '${acad['default_trial_days'] ?? 14}',
                  width: 170,
                  keyboardType: TextInputType.number,
                  onChanged: (v) =>
                      acad['default_trial_days'] = int.tryParse(v) ?? 14,
                ),
                _fieldBox(
                  label: 'Grace Period (Days)',
                  initial: '${acad['default_grace_days'] ?? 7}',
                  width: 170,
                  keyboardType: TextInputType.number,
                  onChanged: (v) =>
                      acad['default_grace_days'] = int.tryParse(v) ?? 7,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSecurityAndApiTab(Color primary) {
    final sec = _draft('security_defaults');
    final api = _draft('api_settings');

    return SingleChildScrollView(
      child: Column(
        children: [
          PlatformSectionCard(
            title: 'Zero-Trust Authentication & Support Session Guardrails',
            subtitle:
                'Version v${_settingMeta('security_defaults')?['version'] ?? 1} • Enforced across all Platform Owners, Admins & Support Engineers',
            trailing: [
              if (_canUpdateConfig)
                PlatformPageHeader.primaryButton(
                  onPressed:
                      _saving ? null : () => _saveNamespace('security_defaults'),
                  icon: Icons.save_rounded,
                  label: 'Save Security Policy',
                ),
            ],
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enforce Mandatory MFA for Platform Users'),
                  subtitle: const Text(
                      'Require TOTP 2FA challenge on every platform login'),
                  value: sec['enforce_platform_mfa'] == true,
                  onChanged: (v) =>
                      setState(() => sec['enforce_platform_mfa'] = v),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                      'Require Institute Approval for Sensitive Support Sessions'),
                  subtitle: const Text(
                      'Institute Admins must explicitly grant access before viewing sensitive tenant records'),
                  value: sec['require_approval_for_sensitive'] != false,
                  onChanged: (v) => setState(
                      () => sec['require_approval_for_sensitive'] = v),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _fieldBox(
                      label: 'Max Failed Logins',
                      initial: '${sec['max_failed_logins'] ?? 5}',
                      width: 175,
                      keyboardType: TextInputType.number,
                      onChanged: (v) =>
                          sec['max_failed_logins'] = int.tryParse(v) ?? 5,
                    ),
                    _fieldBox(
                      label: 'Lockout Duration (mins)',
                      initial: '${sec['lockout_minutes'] ?? 15}',
                      width: 190,
                      keyboardType: TextInputType.number,
                      onChanged: (v) =>
                          sec['lockout_minutes'] = int.tryParse(v) ?? 15,
                    ),
                    _fieldBox(
                      label: 'API Rate Limit (RPM)',
                      initial: '${sec['rate_limit_rpm'] ?? 120}',
                      width: 185,
                      keyboardType: TextInputType.number,
                      onChanged: (v) =>
                          sec['rate_limit_rpm'] = int.tryParse(v) ?? 120,
                    ),
                    _fieldBox(
                      label: 'Support Session Default (m)',
                      initial:
                          '${sec['support_session_default_minutes'] ?? 30}',
                      width: 205,
                      keyboardType: TextInputType.number,
                      onChanged: (v) => sec['support_session_default_minutes'] =
                          int.tryParse(v) ?? 30,
                    ),
                    _fieldBox(
                      label: 'Support Session Max (m)',
                      initial: '${sec['support_session_max_minutes'] ?? 120}',
                      width: 200,
                      keyboardType: TextInputType.number,
                      onChanged: (v) => sec['support_session_max_minutes'] =
                          int.tryParse(v) ?? 120,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PlatformSectionCard(
            title: 'API Gateway & Audit Retention Policy',
            subtitle:
                'Version v${_settingMeta('api_settings')?['version'] ?? 1} • CORS rules, webhook retries & telemetry log retention',
            trailing: [
              if (_canUpdateConfig)
                PlatformPageHeader.primaryButton(
                  onPressed: _saving ? null : () => _saveNamespace('api_settings'),
                  icon: Icons.save_rounded,
                  label: 'Save API Policy',
                ),
            ],
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Strict Origin CORS Enforcement'),
                  subtitle: const Text(
                      'Block unknown browser origins from calling control-plane APIs'),
                  value: api['cors_strict'] == true,
                  onChanged: (v) => setState(() => api['cors_strict'] = v),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _fieldBox(
                      label: 'API Version Tag',
                      initial: '${api['api_version'] ?? 'v1'}',
                      width: 160,
                      onChanged: (v) => api['api_version'] = v,
                    ),
                    _fieldBox(
                      label: 'Webhook Retry Attempts',
                      initial: '${api['webhook_retry_attempts'] ?? 3}',
                      width: 200,
                      keyboardType: TextInputType.number,
                      onChanged: (v) =>
                          api['webhook_retry_attempts'] = int.tryParse(v) ?? 3,
                    ),
                    _fieldBox(
                      label: 'Audit Log Retention (Days)',
                      initial: '${api['audit_retention_days'] ?? 365}',
                      width: 210,
                      keyboardType: TextInputType.number,
                      onChanged: (v) =>
                          api['audit_retention_days'] = int.tryParse(v) ?? 365,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProvidersTab(Color primary) {
    final pay = _draft('payment_gateway');
    final mail = _draft('email_provider');
    final sms = _draft('sms_provider');
    final ai = _draft('ai_provider');

    return SingleChildScrollView(
      child: Column(
        children: [
          PlatformSectionCard(
            title: 'Payment Gateway Orchestration (Razorpay + Zoho Payments)',
            subtitle:
                'Version v${_settingMeta('payment_gateway')?['version'] ?? 1} • Priority ordering, automatic failover, Razorpay Smart Collect & Zoho Payments SDK',
            trailing: [
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: () => context.go('/platform/vault'),
                icon: Icons.vpn_key_rounded,
                label: 'Open Vault',
              ),
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: _saving ? null : () => _testProvider('payment_gateway'),
                icon: Icons.bolt_rounded,
                label: 'Test Connections',
              ),
              if (_canUpdateConfig)
                PlatformPageHeader.primaryButton(
                  onPressed:
                      _saving ? null : () => _saveNamespace('payment_gateway'),
                  icon: Icons.save_rounded,
                  label: 'Save Gateway',
                ),
            ],
            child: _buildPaymentGatewayOrchestratorBody(pay, primary),
          ),
          const SizedBox(height: 14),
          PlatformSectionCard(
            title: 'Email Delivery Relay (SMTP / Transactional Mail)',
            subtitle:
                'Version v${_settingMeta('email_provider')?['version'] ?? 1} • Institute invitations, DPDP alerts & invoice dunning dispatch',
            trailing: [
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: _saving ? null : () => _testProvider('email_provider'),
                icon: Icons.bolt_rounded,
                label: 'Test Relay',
              ),
              if (_canUpdateConfig)
                PlatformPageHeader.primaryButton(
                  onPressed:
                      _saving ? null : () => _saveNamespace('email_provider'),
                  icon: Icons.save_rounded,
                  label: 'Save Email',
                ),
            ],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _fieldBox(
                      label: 'SMTP Host',
                      initial: '${mail['host'] ?? 'mail.shamiit.com'}',
                      width: 240,
                      onChanged: (v) => mail['host'] = v,
                    ),
                    _fieldBox(
                      label: 'Port',
                      initial: '${mail['port'] ?? 465}',
                      width: 110,
                      keyboardType: TextInputType.number,
                      onChanged: (v) => mail['port'] = int.tryParse(v) ?? 465,
                    ),
                    _fieldBox(
                      label: 'Sender Name',
                      initial: '${mail['sender_name'] ?? 'SHAMIIT'}',
                      width: 220,
                      onChanged: (v) => mail['sender_name'] = v,
                    ),
                    _fieldBox(
                      label: 'Sender Email',
                      initial:
                          '${mail['sender_email'] ?? 'support@shamiit.com'}',
                      width: 240,
                      onChanged: (v) => mail['sender_email'] = v,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _secretFieldsRow('email_provider', mail),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PlatformSectionCard(
            title: 'SMS & Shami AI Assistant Providers',
            subtitle:
                'DLT SMS Gateway routing + Gemini / Vertex AI model configuration',
            trailing: [
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: _saving ? null : () => _testProvider('ai_provider'),
                icon: Icons.psychology_rounded,
                label: 'Test Shami AI',
              ),
              if (_canUpdateConfig)
                PlatformPageHeader.primaryButton(
                  onPressed: _saving
                      ? null
                      : () async {
                          await _saveNamespace('sms_provider');
                          await _saveNamespace('ai_provider');
                        },
                  icon: Icons.save_rounded,
                  label: 'Save SMS & AI',
                ),
            ],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _fieldBox(
                      label: 'SMS Gateway Provider',
                      initial: '${sms['provider'] ?? 'SHAMIIT_SMS_GATEWAY'}',
                      width: 220,
                      onChanged: (v) => sms['provider'] = v,
                    ),
                    _fieldBox(
                      label: 'DLT Sender ID',
                      initial: '${sms['sender_id'] ?? 'EDUSHM'}',
                      width: 150,
                      onChanged: (v) => sms['sender_id'] = v,
                    ),
                    SizedBox(
                      width: 210,
                      child: AppSearchableDropdownFormField<String>(
                        value: '${ai['model'] ?? 'gemini-2.5-flash'}',
                        labelText: 'Shami AI Default Model',
                        items: SystemLookupService.instance.cachedCodes(
                          'AI_MODEL',
                          platformMode: true,
                          fallback: const [
                            'gemini-2.5-flash',
                            'gemini-2.5-pro',
                            'gemini-2.0-flash',
                          ],
                        ),
                        onChanged: (v) {
                          if (v != null) setState(() => ai['model'] = v);
                        },
                      ),
                    ),
                    _fieldBox(
                      label: 'RAG Top-K Chunks',
                      initial: '${ai['rag_top_k'] ?? 8}',
                      width: 160,
                      keyboardType: TextInputType.number,
                      onChanged: (v) => ai['rag_top_k'] = int.tryParse(v) ?? 8,
                    ),
                  ],
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('SMS Dispatch Gateway Enabled'),
                  value: sms['enabled'] != false,
                  onChanged: (v) => setState(() => sms['enabled'] = v),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOperationsAndFlagsTab(Color primary) {
    final maint = _draft('maintenance_mode');
    final flags = _draft('feature_flags');
    final maintOn = maint['enabled'] == true;

    const flagLabels = {
      'ai_assistant_enabled': (
        'Shami AI Assistant & RAG Copilot',
        'Enable live AI intelligence chat & platform analytics copilot'
      ),
      'live_classes_enabled': (
        'Live WebRTC Classes & Recording',
        'Global kill-switch for real-time audio/video virtual classrooms'
      ),
      'gps_tracking_enabled': (
        'Fleet & Live Bus Telemetry',
        'Enable institute bus live tracking streams across transport tenants'
      ),
      'upi_autopay_enabled': (
        'Automated UPI Payment Bridge',
        'Allow QR & mandate fee settlements on institute billing portals'
      ),
      'multi_sim_sms_enabled': (
        'Multi-SIM Hardware SMS Relay',
        'Route transactional alerts through tenant-paired SIM gateways'
      ),
      'custom_reports_enabled': (
        'Report Studio & Custom Templates',
        'Allow tenants to compile dynamic mark-sheets & certificates'
      ),
      'self_serve_onboarding': (
        'Self-Serve Trial Onboarding',
        'Permit public institute signups and trial activation links'
      ),
      'beta_dpdp_automation': (
        'Automated DPDP Erasure Engine',
        'Enable dependency scanning and automated DSAR timers'
      ),
    };

    return SingleChildScrollView(
      child: Column(
        children: [
          PlatformSectionCard(
            title: 'Global Maintenance Mode & Incident Banner',
            subtitle:
                'Safely gate institute tenant traffic during planned database migrations or emergency maintenance',
            trailing: [
              PlatformStatusBadge(maintOn ? 'maintenance' : 'healthy'),
              if (_canUpdateConfig)
                PlatformPageHeader.primaryButton(
                  onPressed:
                      _saving ? null : () => _saveNamespace('maintenance_mode'),
                  icon: Icons.save_rounded,
                  label: 'Apply Maintenance',
                ),
            ],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (maintOn)
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      'ACTIVE BANNER: ${maint['message'] ?? 'Scheduled platform maintenance is underway.'}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enable Global Maintenance Mode'),
                  subtitle: const Text(
                      'Returns structured 503 maintenance notice to tenant ERP traffic'),
                  value: maintOn,
                  onChanged: (v) => setState(() => maint['enabled'] = v),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Allow Platform Owners Bypass'),
                  subtitle: const Text(
                      'Permit Platform Owners & Super Admins to inspect tenants during maintenance'),
                  value: maint['allow_platform_owners'] != false,
                  onChanged: (v) =>
                      setState(() => maint['allow_platform_owners'] = v),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  initialValue: '${maint['message'] ?? ''}',
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Public 503 Maintenance Notice & ETR',
                  ),
                  onChanged: (v) => maint['message'] = v,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PlatformSectionCard(
            title: 'Global Feature Flags & Capability Kill-Switches',
            subtitle:
                'Instant fleet-wide capability toggles across all SHAMIIT partner & tenant instances',
            trailing: [
              if (_canUpdateConfig)
                PlatformPageHeader.primaryButton(
                  onPressed:
                      _saving ? null : () => _saveNamespace('feature_flags'),
                  icon: Icons.save_rounded,
                  label: 'Save Feature Flags',
                ),
            ],
            child: Column(
              children: flagLabels.entries.map((e) {
                final on = flags[e.key] != false;
                return SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    e.value.$1,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(e.value.$2),
                  value: on,
                  onChanged: (v) => setState(() => flags[e.key] = v),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVersionsTab(Color primary) {
    final keys = ['ALL', ..._settings.map((s) => '${s['setting_key']}')];
    final filtered = _versions.where((v) {
      if (_versionFilterKey == 'ALL') return true;
      return '${v['setting_key']}' == _versionFilterKey;
    }).toList();

    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 240,
                child: AppSearchableDropdown<String>(
                  value: keys.contains(_versionFilterKey)
                      ? _versionFilterKey
                      : 'ALL',
                  label: 'Filter Namespace',
                  items: keys,
                  onChanged: (v) {
                    if (v != null) setState(() => _versionFilterKey = v);
                  },
                ),
              ),
              Text(
                'Showing ${filtered.length} revision(s)',
                style: TextStyle(
                    fontSize: 12.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView.separated(
            itemCount: filtered.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (ctx, i) {
              final v = filtered[i];
              return PlatformSectionCard(
                title: '${v['setting_key']} • v${v['version']}',
                subtitle:
                    '${v['change_note'] ?? 'Revision snapshot'} • By: ${v['changed_by_email'] ?? v['changed_by_name'] ?? 'System'} • ${'${v['created_at'] ?? ''}'.split('.').first}',
                trailing: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.compare_arrows_rounded, size: 16),
                    label: const Text('Inspect Diff'),
                    onPressed: () async {
                      final doRollback = await showVersionDiffDialog(
                        context,
                        versionEntry: v,
                        currentSetting: _settingMeta('${v['setting_key']}'),
                      );
                      if (doRollback && _canUpdateConfig) {
                        await _rollbackVersion(v);
                      }
                    },
                  ),
                  if (_canUpdateConfig)
                    TextButton(
                      onPressed: () => _rollbackVersion(v),
                      child: const Text('Rollback'),
                    ),
                ],
                child: const SizedBox.shrink(),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildLookupsTab(PlatformLookupsState lookups) {
    final keyList = lookups.byKey.keys.toList()..sort();
    final activeValues = lookups.optionsFor(_selectedLookupKey);

    return Column(
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (keyList.isNotEmpty)
              SizedBox(
                width: 280,
                child: AppSearchableDropdown<String>(
                  value: keyList.contains(_selectedLookupKey)
                      ? _selectedLookupKey
                      : keyList.first,
                  label: 'Lookup Key',
                  items: keyList,
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedLookupKey = v);
                  },
                ),
              ),
            if (ref.watch(platformAuthProvider).canReadModule('lookups'))
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: () => context.go('/platform/lookups'),
                icon: Icons.open_in_new_rounded,
                label: 'Full Lookup Console',
              ),
            if (_canAddLookupOption)
              PlatformPageHeader.primaryButton(
                onPressed: () async {
                  final ok = await showAddLookupOptionDialog(
                    context,
                    lookupKey: _selectedLookupKey,
                  );
                  if (ok && mounted) {
                    showPlatformToast(context, 'Lookup value added.');
                    await _load();
                  }
                },
                icon: Icons.add,
                label: 'Add Option',
              ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView.separated(
            itemCount: activeValues.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (ctx, i) {
              final v = activeValues[i];
              return Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  title: Text(v.label,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('Code: ${v.code} • Sort Order: ${v.sortOrder}'),
                  trailing: const PlatformStatusBadge('active'),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildControlPlaneSideRail(Color primary) {
    final maintOn = _summary['maintenance_enabled'] == true;
    return Column(
      children: [
        PlatformSectionCard(
          title: 'Control Plane Status',
          subtitle: 'Live cluster enforcement & secret bindings',
          child: Column(
            children: [
              _railRow('Traffic State', maintOn ? 'MAINTENANCE' : 'OPERATIONAL',
                  maintOn ? const Color(0xFFF59E0B) : const Color(0xFF10B981)),
              _railRow('Gateway Mode', '${_summary['payment_mode'] ?? 'TEST'}',
                  const Color(0xFF3B82F6)),
              _railRow(
                  'Vault Bindings',
                  '${_summary['vault_secrets_count'] ?? 0} Keys',
                  primary),
            ],
          ),
        ),
        const SizedBox(height: 14),
        PlatformSectionCard(
          title: 'Quick Provider Diagnostics',
          subtitle: 'Verify external relays without modifying live state',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final p in const [
                ('email_provider', 'Test Email SMTP Relay', Icons.mail_outline),
                ('payment_gateway', 'Test Payment Gateway', Icons.payment),
                ('sms_provider', 'Test DLT SMS Gateway', Icons.sms_outlined),
                ('ai_provider', 'Test Shami AI Model', Icons.psychology),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton.icon(
                    onPressed: _saving ? null : () => _testProvider(p.$1),
                    icon: Icon(p.$3, size: 16),
                    label: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(p.$2),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        PlatformSectionCard(
          title: 'Active Namespaces',
          child: Column(
            children: _settings.map((s) {
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${s['setting_key']}',
                  style: GoogleFonts.jetBrainsMono(
                      fontSize: 12, fontWeight: FontWeight.w600),
                ),
                trailing: Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text('v${s['version']}'),
                ),
                onTap: () {
                  final k = '${s['setting_key']}';
                  if (k == 'branding' || k == 'academic_defaults') {
                    _tabCtrl.animateTo(0);
                  } else if (k == 'security_defaults' || k == 'api_settings') {
                    _tabCtrl.animateTo(1);
                  } else if (k == 'maintenance_mode' || k == 'feature_flags') {
                    _tabCtrl.animateTo(3);
                  } else {
                    _tabCtrl.animateTo(2);
                  }
                },
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _railRow(String label, String val, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              val,
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w700, color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _fieldBox({
    required String label,
    required String initial,
    required double width,
    required ValueChanged<String> onChanged,
    TextInputType? keyboardType,
  }) {
    return SizedBox(
      width: width,
      child: TextFormField(
        key: ValueKey('$label::$initial'),
        initialValue: initial,
        keyboardType: keyboardType,
        decoration: InputDecoration(labelText: label),
        onChanged: onChanged,
      ),
    );
  }

  Widget _secretFieldsRow(String settingKey, Map<String, dynamic> draft) {
    final ctrls = _secretCtrls[settingKey] ?? {};
    if (ctrls.isEmpty) return const SizedBox.shrink();
    final hasSecret = draft['has_api_secret'] == true ||
        draft['has_webhook_secret'] == true;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        children: ctrls.entries.map((e) {
          return SizedBox(
            width: 240,
            child: TextField(
              controller: e.value,
              obscureText: true,
              decoration: InputDecoration(
                labelText: e.key,
                hintText: hasSecret
                    ? 'Configured (leave blank to keep)'
                    : 'Enter secret value...',
                suffixIcon: Icon(
                  hasSecret ? Icons.lock_rounded : Icons.lock_open_rounded,
                  size: 16,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  List<String> _normalizedPriorityOrder(Map<String, dynamic> pay) {
    final raw = pay['priority_order'];
    final out = <String>[];
    if (raw is List) {
      for (final item in raw) {
        final c = item.toString().trim().toUpperCase();
        if ((c == 'RAZORPAY' || c == 'ZOHO_PAYMENTS') && !out.contains(c)) {
          out.add(c);
        }
      }
    }
    final primary = '${pay['provider'] ?? 'RAZORPAY'}'.trim().toUpperCase();
    if ((primary == 'RAZORPAY' || primary == 'ZOHO_PAYMENTS') && !out.contains(primary)) {
      out.insert(0, primary);
    }
    for (final g in const ['RAZORPAY', 'ZOHO_PAYMENTS']) {
      if (!out.contains(g)) out.add(g);
    }
    return out;
  }

  Map<String, dynamic> _gatewayNode(Map<String, dynamic> pay, String code) {
    final gws = Map<String, dynamic>.from(pay['gateways'] as Map? ?? {});
    final node = Map<String, dynamic>.from(gws[code] as Map? ?? {});
    if (code == 'RAZORPAY') {
      node.putIfAbsent('enabled', () => true);
      node.putIfAbsent('mode', () => '${pay['mode'] ?? 'test'}');
      node.putIfAbsent('smart_collect_enabled', () => true);
    } else {
      node.putIfAbsent('enabled', () => true);
      node.putIfAbsent('mode', () => '${pay['mode'] ?? 'sandbox'}');
      node.putIfAbsent('domain', () => 'IN');
    }
    gws[code] = node;
    pay['gateways'] = gws;
    return node;
  }

  Map<String, dynamic>? _runtimeGatewayMeta(String code) {
    final list = _gatewayOverview['ordered_gateways'] as List<dynamic>? ?? [];
    for (final item in list) {
      if (item is Map && '${item['provider']}' == code) {
        return Map<String, dynamic>.from(item);
      }
    }
    return null;
  }

  Future<void> _openGatewayCredentialsModal(String providerCode) async {
    final isZoho = providerCode == 'ZOHO_PAYMENTS';
    final pay = _draft('payment_gateway');
    final gwNode = _gatewayNode(pay, providerCode);
    final runtime = _runtimeGatewayMeta(providerCode) ?? {};
    final vaultKeys = Map<String, dynamic>.from(runtime['vault_keys'] as Map? ?? {});
    final envMode = '${gwNode['mode'] ?? (isZoho ? 'sandbox' : 'test')}'.toLowerCase();
    final zohoDc = '${gwNode['domain'] ?? 'IN'}'.toUpperCase();

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _GatewayVaultCredentialsDialog(
        providerCode: providerCode,
        initialEnvMode: envMode,
        initialZohoDc: zohoDc,
        initialAccountId: '${runtime['account_id'] ?? ''}',
        vaultKeys: vaultKeys,
      ),
    );
    if (saved == true && mounted) {
      showPlatformToast(
        context,
        '${isZoho ? 'Zoho Payments' : 'Razorpay'} credentials encrypted & saved in Vault.',
      );
      await _load();
    }
  }

  Widget _buildPaymentGatewayOrchestratorBody(
    Map<String, dynamic> pay,
    Color primary,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final order = _normalizedPriorityOrder(pay);
    pay['priority_order'] = order;
    pay['provider'] = order.first;

    final gwRzp = _gatewayNode(pay, 'RAZORPAY');
    final gwZoho = _gatewayNode(pay, 'ZOHO_PAYMENTS');
    final rzpRuntime = _runtimeGatewayMeta('RAZORPAY') ?? {};
    final zohoRuntime = _runtimeGatewayMeta('ZOHO_PAYMENTS') ?? {};

    Widget copyUrlChip(String label, String url) {
      return InkWell(
        onTap: () {
          Clipboard.setData(ClipboardData(text: url));
          showPlatformToast(context, 'Copied $label URL');
        },
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isDark ? Colors.white12 : const Color(0xFFCBD5E1),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.webhook_rounded, size: 14),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '$label: $url',
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.jetBrainsMono(fontSize: 11),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.copy_rounded, size: 13),
            ],
          ),
        ),
      );
    }

    Widget gatewaySubCard({
      required String code,
      required String title,
      required String subtitle,
      required Map<String, dynamic> gwNode,
      required Map<String, dynamic> runtime,
      required bool isZoho,
    }) {
      final enabled = gwNode['enabled'] != false;
      final vaultKeys = Map<String, dynamic>.from(runtime['vault_keys'] as Map? ?? {});
      final configured = runtime['configured'] == true;
      final widgetReady = runtime['widget_ready'] == true;
      final statusColor = configured
          ? const Color(0xFF10B981)
          : (widgetReady ? const Color(0xFFF59E0B) : const Color(0xFF64748B));
      final statusText = configured
          ? 'API + Checkout Ready'
          : (widgetReady ? 'Widget + Signing Ready (OAuth Optional)' : 'Vault Keys Needed');

      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark ? Colors.white.withValues(alpha: 0.03) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: enabled
                ? primary.withValues(alpha: 0.35)
                : (isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: GoogleFonts.outfit(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: isDark ? Colors.white60 : const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Switch.adaptive(
                  value: enabled,
                  onChanged: (v) => setState(() => gwNode['enabled'] = v),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                statusText,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: 155,
                  child: AppSearchableDropdownFormField<String>(
                    value: '${gwNode['mode'] ?? (isZoho ? 'sandbox' : 'test')}',
                    labelText: 'Mode',
                    items: SystemLookupService.instance.cachedCodes(
                      'GATEWAY_ENV_MODE',
                      platformMode: true,
                      fallback: const ['test', 'sandbox', 'live'],
                    ),
                    onChanged: (v) {
                      if (v != null) setState(() => gwNode['mode'] = v);
                    },
                  ),
                ),
                if (isZoho)
                  SizedBox(
                    width: 135,
                    child: AppSearchableDropdownFormField<String>(
                      value: '${gwNode['domain'] ?? 'IN'}'.toUpperCase(),
                      labelText: 'Data Center',
                      items: const ['IN', 'US', 'EU', 'AU', 'UK'],
                      onChanged: (v) {
                        if (v != null) setState(() => gwNode['domain'] = v);
                      },
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: FilterChip(
                      label: const Text('Smart Collect (NEFT/RTGS VA)'),
                      selected: gwNode['smart_collect_enabled'] != false,
                      onSelected: (v) =>
                          setState(() => gwNode['smart_collect_enabled'] = v),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (vaultKeys.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: vaultKeys.entries.map((kv) {
                  final ok = kv.value == true;
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: (ok ? const Color(0xFF10B981) : const Color(0xFFF59E0B))
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '${ok ? '✓' : '○'} ${kv.key}',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: ok ? const Color(0xFF059669) : const Color(0xFFD97706),
                      ),
                    ),
                  );
                }).toList(),
              ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _saving ? null : () => _openGatewayCredentialsModal(code),
              icon: const Icon(Icons.vpn_key_rounded, size: 16),
              label: Text(
                isZoho ? 'Configure Zoho Vault Keys' : 'Configure Razorpay Vault Keys',
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: primary.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: primary.withValues(alpha: 0.25)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.low_priority_rounded, size: 18, color: primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Dynamic Gateway Execution Priority & Auto-Failover',
                      style: GoogleFonts.outfit(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Rank #1 runs first for Partner Onboarding, Subscription Invoices, and Storefront Orders. If Primary is unavailable and Failover is ON, traffic automatically shifts to #2.',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.white70 : const Color(0xFF475569),
                ),
              ),
              const SizedBox(height: 10),
              ...List.generate(order.length, (idx) {
                final code = order[idx];
                final label = code == 'ZOHO_PAYMENTS'
                    ? 'Zoho Payments (${gwZoho['domain'] ?? 'IN'})'
                    : 'Razorpay & Smart Collect';
                final gwNode = code == 'ZOHO_PAYMENTS' ? gwZoho : gwRzp;
                final enabled = gwNode['enabled'] != false;
                return Container(
                  width: double.infinity,
                  margin: EdgeInsets.only(bottom: idx == order.length - 1 ? 0 : 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF0F172A) : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: idx == 0
                          ? primary.withValues(alpha: 0.5)
                          : (isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
                    ),
                  ),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: (idx == 0 ? primary : const Color(0xFF64748B))
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          idx == 0 ? 'PRIORITY #1 (PRIMARY)' : 'PRIORITY #${idx + 1} (FAILOVER)',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: idx == 0 ? primary : const Color(0xFF64748B),
                          ),
                        ),
                      ),
                      Text(
                        label,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        enabled ? 'Enabled' : 'Disabled',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: enabled ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Move Up in Priority',
                            onPressed: idx == 0
                                ? null
                                : () {
                                    setState(() {
                                      final tmp = order[idx - 1];
                                      order[idx - 1] = order[idx];
                                      order[idx] = tmp;
                                      pay['priority_order'] = List<String>.from(order);
                                      pay['provider'] = order.first;
                                    });
                                  },
                            icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                          ),
                          IconButton(
                            tooltip: 'Move Down in Priority',
                            onPressed: idx == order.length - 1
                                ? null
                                : () {
                                    setState(() {
                                      final tmp = order[idx + 1];
                                      order[idx + 1] = order[idx];
                                      order[idx] = tmp;
                                      pay['priority_order'] = List<String>.from(order);
                                      pay['provider'] = order.first;
                                    });
                                  },
                            icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _fieldBox(
              label: 'Currency Code',
              initial: '${pay['currency'] ?? 'INR'}',
              width: 140,
              onChanged: (v) => pay['currency'] = v.toUpperCase(),
            ),
            _fieldBox(
              label: 'Default GST / Tax %',
              initial: '${pay['tax_percent'] ?? 18}',
              width: 160,
              keyboardType: TextInputType.number,
              onChanged: (v) => pay['tax_percent'] = double.tryParse(v) ?? 18.0,
            ),
          ],
        ),
        const SizedBox(height: 8),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Automatic Priority Failover'),
          subtitle: const Text(
              'If Priority #1 fails or lacks Vault keys, automatically route checkout to Priority #2'),
          value: pay['failover_enabled'] != false,
          onChanged: (v) => setState(() => pay['failover_enabled'] = v),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Allow Customer Gateway Selection at Checkout'),
          subtitle: const Text(
              'Public Partner Onboarding always uses Portal Priority #1; toggle applies only to optional Storefront selector'),
          value: pay['allow_customer_gateway_choice'] == true,
          onChanged: (v) =>
              setState(() => pay['allow_customer_gateway_choice'] = v),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Enable UPI AutoPay & Instant QR Settlement'),
          value: pay['upi_enabled'] != false,
          onChanged: (v) => setState(() => pay['upi_enabled'] = v),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (ctx, box) {
            final rzpCard = gatewaySubCard(
              code: 'RAZORPAY',
              title: 'Razorpay & Smart Collect',
              subtitle: 'Cards, UPI AutoPay, Net Banking & Virtual Account RTGS/NEFT',
              gwNode: gwRzp,
              runtime: rzpRuntime,
              isZoho: false,
            );
            final zohoCard = gatewaySubCard(
              code: 'ZOHO_PAYMENTS',
              title: 'Zoho Payments (IN / Global)',
              subtitle: 'Unified UPI, Cards & Net Banking with ZPayments Web SDK',
              gwNode: gwZoho,
              runtime: zohoRuntime,
              isZoho: true,
            );
            if (box.maxWidth >= 760) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: rzpCard),
                  const SizedBox(width: 12),
                  Expanded(child: zohoCard),
                ],
              );
            }
            return Column(
              children: [
                rzpCard,
                const SizedBox(height: 12),
                zohoCard,
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            copyUrlChip(
              'Zoho Billing Webhook',
              'https://shamiit.com/api/platform/billing/webhooks/zoho',
            ),
            copyUrlChip(
              'Zoho Partner Webhook',
              'https://shamiit.com/api/v1/partners/payments/webhook/zoho',
            ),
            copyUrlChip(
              'Razorpay Webhook',
              'https://shamiit.com/api/platform/billing/webhooks/razorpay',
            ),
          ],
        ),
        _secretFieldsRow('payment_gateway', pay),
      ],
    );
  }
}

class _GatewayVaultCredentialsDialog extends StatefulWidget {
  final String providerCode;
  final String initialEnvMode;
  final String initialZohoDc;
  final String initialAccountId;
  final Map<String, dynamic> vaultKeys;

  const _GatewayVaultCredentialsDialog({
    required this.providerCode,
    required this.initialEnvMode,
    required this.initialZohoDc,
    required this.initialAccountId,
    required this.vaultKeys,
  });

  @override
  State<_GatewayVaultCredentialsDialog> createState() =>
      _GatewayVaultCredentialsDialogState();
}

class _GatewayVaultCredentialsDialogState
    extends State<_GatewayVaultCredentialsDialog> {
  late final Map<String, TextEditingController> _ctrls;
  late String _envMode;
  late String _zohoDc;
  bool _submitting = false;

  bool get _isZoho => widget.providerCode == 'ZOHO_PAYMENTS';

  @override
  void initState() {
    super.initState();
    _envMode = widget.initialEnvMode;
    _zohoDc = widget.initialZohoDc;
    _ctrls = _isZoho
        ? {
            'ZOHO_PAYMENTS_ACCOUNT_ID':
                TextEditingController(text: widget.initialAccountId),
            'ZOHO_PAYMENTS_API_KEY': TextEditingController(),
            'ZOHO_PAYMENTS_SIGNING_KEY': TextEditingController(),
            'ZOHO_PAYMENTS_CLIENT_ID': TextEditingController(),
            'ZOHO_PAYMENTS_CLIENT_SECRET': TextEditingController(),
            'ZOHO_PAYMENTS_REFRESH_TOKEN': TextEditingController(),
          }
        : {
            'RAZORPAY_KEY_ID': TextEditingController(),
            'RAZORPAY_SECRET': TextEditingController(),
            'RAZORPAY_WEBHOOK_SECRET': TextEditingController(),
          };
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labels = _isZoho
        ? const {
            'ZOHO_PAYMENTS_ACCOUNT_ID':
                'Zoho Merchant Account ID (e.g. 60102575114)',
            'ZOHO_PAYMENTS_API_KEY': 'Zoho Payments API Key (Developer Space)',
            'ZOHO_PAYMENTS_SIGNING_KEY':
                'Zoho Verification / Webhook Signing Key',
            'ZOHO_PAYMENTS_CLIENT_ID':
                'Zoho OAuth Self-Client ID (optional for Server Sessions)',
            'ZOHO_PAYMENTS_CLIENT_SECRET': 'Zoho OAuth Self-Client Secret',
            'ZOHO_PAYMENTS_REFRESH_TOKEN':
                'Zoho OAuth Refresh Token (ZohoPaySandbox / ZohoPay)',
          }
        : const {
            'RAZORPAY_KEY_ID': 'Razorpay Key ID (rzp_test_... / rzp_live_...)',
            'RAZORPAY_SECRET': 'Razorpay Key Secret',
            'RAZORPAY_WEBHOOK_SECRET': 'Razorpay Webhook Secret',
          };

    return AlertDialog(
      title: Row(
        children: [
          Icon(
            _isZoho ? Icons.payments_rounded : Icons.credit_score_rounded,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _isZoho
                  ? 'Configure Zoho Payments Vault Credentials'
                  : 'Configure Razorpay Vault Credentials',
              style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Values entered here are encrypted with AES/PGP inside Platform Vault (platform_vault_secrets) and never exposed as plain text in Global Settings.',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.white70 : const Color(0xFF475569),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: AppSearchableDropdownFormField<String>(
                      value: _envMode,
                      labelText: 'Vault Environment',
                      items: const ['sandbox', 'production', 'staging'],
                      onChanged: (v) {
                        if (v != null) setState(() => _envMode = v);
                      },
                    ),
                  ),
                  if (_isZoho) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: AppSearchableDropdownFormField<String>(
                        value: _zohoDc,
                        labelText: 'Zoho Data Center',
                        items: const ['IN', 'US', 'EU', 'AU', 'UK'],
                        onChanged: (v) {
                          if (v != null) setState(() => _zohoDc = v);
                        },
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              ..._ctrls.entries.map((entry) {
                final isSet = widget.vaultKeys[entry.key] == true;
                final obscure = entry.key.contains('SECRET') ||
                    entry.key.contains('SIGNING') ||
                    entry.key.contains('REFRESH') ||
                    entry.key.contains('API_KEY');
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: entry.value,
                    obscureText: obscure,
                    decoration: InputDecoration(
                      labelText: labels[entry.key] ?? entry.key,
                      hintText: isSet
                          ? 'Configured in Vault (leave blank to keep existing)'
                          : 'Enter ${entry.key}...',
                      prefixIcon: Icon(
                        isSet
                            ? Icons.verified_user_rounded
                            : Icons.vpn_key_outlined,
                        size: 18,
                        color: isSet ? const Color(0xFF10B981) : null,
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _submitting
              ? null
              : () async {
                  setState(() => _submitting = true);
                  try {
                    final payload = <String, String>{};
                    _ctrls.forEach((k, c) {
                      final v = c.text.trim();
                      if (v.isNotEmpty) payload[k] = v;
                    });
                    if (_isZoho) payload['ZOHO_PAYMENTS_DOMAIN'] = _zohoDc;
                    await ApiService().post(
                      '/platform/config/payment_gateway/save-credentials',
                      {
                        'provider': widget.providerCode,
                        'environment': _envMode,
                        'secrets': payload,
                      },
                    );
                    if (mounted) Navigator.of(context).pop(true);
                  } catch (e) {
                    if (mounted) {
                      setState(() => _submitting = false);
                      showPlatformToast(context, e.toString(), isError: true);
                    }
                  }
                },
          icon: _submitting
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.lock_rounded, size: 16),
          label: Text(_submitting ? 'Encrypting...' : 'Save to Platform Vault'),
        ),
      ],
    );
  }
}
