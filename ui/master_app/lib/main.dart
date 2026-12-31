import 'dart:async';
import 'package:flutter/foundation.dart' show PlatformDispatcher, kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/config/app_config.dart';
import 'package:shamiit_core/config/master_config.dart';
import 'package:shamiit_core/providers/auth_provider.dart';
import 'package:shamiit_core/providers/master_auth_provider.dart';
import 'package:shamiit_core/providers/user_appearance_provider.dart';
import 'package:shamiit_core/screens/live_chat/services/live_chat_ring_service.dart';
import 'package:shamiit_core/screens/live_chat/widgets/live_chat_ring_overlay.dart';
import 'package:shamiit_core/services/api_service.dart';
import 'package:shamiit_core/services/cache_service.dart';
import 'package:shamiit_core/services/call_service.dart';
import 'package:shamiit_core/services/supabase_service.dart';
import 'package:shamiit_core/services/tenant_domain_service.dart';
import 'package:shamiit_core/theme/app_scroll_behavior.dart';
import 'package:shamiit_core/theme/student_theme.dart';
import 'package:shamiit_core/widgets/call_notification_overlay.dart';
import 'package:shamiit_core/widgets/desktop_viewport_scale.dart';
import 'package:master_shamiit_com/app_router.dart';
import 'package:master_shamiit_com/platform/platform_providers.dart';
import 'package:master_shamiit_com/utils/oauth_callback_store.dart';

void main() async {
  // Capture OAuth callback fragment/query BEFORE usePathUrlStrategy(), Supabase, or GoRouter touch history.
  OAuthCallbackStore.captureInitialOAuthUri();
  usePathUrlStrategy();
  WidgetsFlutterBinding.ensureInitialized();

  // Global error boundary: never leak raw red error screens in production UI.
  FlutterError.onError = (FlutterErrorDetails details) {
    if (kDebugMode) {
      FlutterError.presentError(details);
    } else {
      debugPrint('[FlutterError] ${details.exceptionAsString()}');
    }
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    debugPrint('[UncaughtAsyncError] $error');
    return true;
  };
  ErrorWidget.builder = (FlutterErrorDetails details) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: const Color(0xFF080D22),
        child: Center(
          child: Container(
            margin: const EdgeInsets.all(24),
            padding: const EdgeInsets.all(24),
            constraints: const BoxConstraints(maxWidth: 440),
            decoration: BoxDecoration(
              color: const Color(0xFF101735),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF853BFF).withValues(alpha: 0.4)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.warning_amber_rounded, color: Color(0xFF19D5F2), size: 36),
                const SizedBox(height: 12),
                const Text(
                  'Something went wrong while rendering this view.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700),
                ),
                if (kDebugMode) ...[
                  const SizedBox(height: 8),
                  Text(
                    details.exceptionAsString(),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  };

  ApiService.isPlatformMode = true;
  // This deployment uses FastAPI WebSockets + inbox polling rather than Supabase Realtime.
  SupabaseService.enableRealtime = const bool.fromEnvironment(
    'ENABLE_SUPABASE_REALTIME',
    defaultValue: false,
  );

  final container = ProviderContainer();
  CallNotificationOverlay.globalNavigatorKey = masterRootNavigatorKey;
  AuthNotifier.onLogin = (userId, baseUrl) {
    CallService.instance.initialize(userId, baseUrl);
  };
  AuthNotifier.onLogout = () {
    CallService.instance.dispose();
  };
  final initialPath = kIsWeb ? Uri.base.path.toLowerCase() : '';
  final needsBlockingAuth = initialPath.startsWith('/platform') ||
      initialPath.startsWith('/console') ||
      initialPath.startsWith('/meet') ||
      initialPath == '/oauth-callback' ||
      Uri.base.scheme == 'shamiit-master';

  await AppConfig.initialize();
  await Future.wait([
    MasterConfig.initialize(),
    TenantDomainService.instance.initialize(),
    CacheService().init(),
  ]);

  if (!kIsWeb) {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
    );
  }

  if (needsBlockingAuth) {
    await Future.wait([
      container.read(userAppearanceProvider.notifier).initialize(),
      container.read(platformAuthProvider.notifier).ensureRestored(),
    ]);
    unawaited(container.read(masterAuthProvider.notifier).restore());
    unawaited(container.read(authProvider.notifier).initialize());
  } else {
    // Public pages boot immediately on frame 1; only restore auth if a session token exists.
    container.read(userAppearanceProvider);
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final hasMaster = (prefs.getString(MasterConfig.tokenKey) ?? '').isNotEmpty;
        final hasPlatform = (prefs.getString('platform_auth_token') ?? '').isNotEmpty;
        final hasCoreAuth = (prefs.getString('auth_token') ?? '').isNotEmpty;
        if (hasMaster) {
          unawaited(container.read(masterAuthProvider.notifier).restore());
        }
        if (hasPlatform || hasMaster) {
          unawaited(container.read(platformAuthProvider.notifier).ensureRestored());
        }
        if (hasCoreAuth || hasPlatform || hasMaster) {
          await container.read(authProvider.notifier).initialize();
        }
      } catch (_) {}
    }());
  }

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const ShamiitMasterApp(),
    ),
  );
}

String _syncedMasterLiveChatRingKey = '';

class ShamiitMasterApp extends ConsumerWidget {
  const ShamiitMasterApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(masterRouterProvider);
    final userAppearance = ref.watch(userAppearanceProvider);
    final pAuth = ref.watch(platformAuthProvider);
    final mAuth = ref.watch(masterAuthProvider);
    final cAuth = ref.watch(authProvider);
    final isAuthenticated = pAuth.isAuthenticated ||
        mAuth.isAuthenticated ||
        cAuth.isAuthenticated;
    final activeUser = pAuth.user ?? mAuth.user ?? cAuth.userData;
    final ringUserId =
        (activeUser?['id'] ?? activeUser?['user_id'] ?? '').toString().trim();
    final ringRole = (activeUser?['role'] ??
            (pAuth.isPlatformOwner
                ? 'platform_owner'
                : 'platform_admin'))
        .toString()
        .trim();
    final nextRingKey =
        (isAuthenticated && ringUserId.isNotEmpty) ? '$ringUserId|$ringRole' : '';
    if (nextRingKey != _syncedMasterLiveChatRingKey) {
      _syncedMasterLiveChatRingKey = nextRingKey;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (nextRingKey.isNotEmpty) {
          LiveChatRingService.instance.initialize(
            userId: ringUserId,
            role: ringRole,
          );
        } else {
          LiveChatRingService.instance.dispose();
        }
      });
    }
    final double activeZoomScale =
        isAuthenticated ? userAppearance.desktopZoomScale : 1.0;
    final bool hideHorizontalScrollbar =
        isAuthenticated && userAppearance.hideHorizontalScrollbar;

    ApiService.isPlatformMode = true;
  // This deployment uses FastAPI WebSockets + inbox polling rather than Supabase Realtime.
  SupabaseService.enableRealtime = const bool.fromEnvironment(
    'ENABLE_SUPABASE_REALTIME',
    defaultValue: false,
  );
    ApiService().onUnauthorized ??= () {
      Future.microtask(() {
        final pState = ref.read(platformAuthProvider);
        final mState = ref.read(masterAuthProvider);
        if (pState.isAuthenticated || (pState.token?.isNotEmpty ?? false)) {
          ref.read(platformAuthProvider.notifier).logout(notifyServer: false);
        }
        if (mState.isAuthenticated || (mState.token?.isNotEmpty ?? false)) {
          ref.read(masterAuthProvider.notifier).logout(notifyServer: false);
        }
      });
    };

    final customPrimary =
        parseHexColor(userAppearance.primaryColorHex) ?? const Color(0xFF10B981);
    final themeMode = resolveThemeMode(
      userAppearance.themeMode,
      fallback: ThemeMode.light,
    );

    return MaterialApp.router(
      title: 'SHAMIIT — Company Portal & Partner Control Plane',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      scrollBehavior: const EduShamiitScrollBehavior(),
      theme: themeMode == ThemeMode.dark
          ? null
          : getStudentTheme(
              brightness: Brightness.light,
              primaryColor: customPrimary,
            ),
      darkTheme: themeMode == ThemeMode.light
          ? null
          : getStudentTheme(
              brightness: Brightness.dark,
              primaryColor: customPrimary,
            ),
      routerConfig: router,
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final double bottomSysPad =
            mq.viewInsets.bottom > 0 ? 0.0 : mq.padding.bottom;
        final bool isDark = Theme.of(context).brightness == Brightness.dark;
        final Color sysNavBg =
            isDark ? const Color(0xFF0F172A) : Colors.white;

        Widget appChild = HorizontalScrollbarPreferenceScope(
          hideHorizontalScrollbar: hideHorizontalScrollbar,
          child: DesktopViewportScale(
            scale: activeZoomScale,
            child: CallNotificationOverlay(
              navigatorKey: masterRootNavigatorKey,
              child: LiveChatRingOverlay(
                onOpenConversation: (convId) {
                  router.go('/platform/live-chat?tab=0&conv_id=$convId');
                },
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        );

        if (bottomSysPad > 0) {
          appChild = ColoredBox(
            color: sysNavBg,
            child: Padding(
              padding: EdgeInsets.only(bottom: bottomSysPad),
              child: MediaQuery.removePadding(
                context: context,
                removeBottom: true,
                child: appChild,
              ),
            ),
          );
        }

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness:
                isDark ? Brightness.light : Brightness.dark,
            statusBarBrightness:
                isDark ? Brightness.dark : Brightness.light,
            systemNavigationBarColor: sysNavBg,
            systemNavigationBarDividerColor:
                isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
            systemNavigationBarIconBrightness:
                isDark ? Brightness.light : Brightness.dark,
            systemNavigationBarContrastEnforced: false,
          ),
          child: appChild,
        );
      },
    );
  }
}
