import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:master_shamiit_com/app_router.dart';
import 'package:master_shamiit_com/platform/platform_providers.dart';

void main() async {
  usePathUrlStrategy();
  WidgetsFlutterBinding.ensureInitialized();

  ApiService.isPlatformMode = true;

  await AppConfig.initialize();
  await MasterConfig.initialize();
  await TenantDomainService.instance.initialize();
  await SupabaseService.initialize();
  await CacheService().init();

  if (!kIsWeb) {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
    );
  }

  final container = ProviderContainer();
  await container.read(userAppearanceProvider.notifier).initialize();
  await container.read(masterAuthProvider.notifier).restore();
  await container.read(platformAuthProvider.notifier).ensureRestored();
  await container.read(authProvider.notifier).initialize();

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const ShamiitMasterApp(),
    ),
  );
}

class ShamiitMasterApp extends ConsumerWidget {
  const ShamiitMasterApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(masterRouterProvider);
    final userAppearance = ref.watch(userAppearanceProvider);

    ApiService.isPlatformMode = true;
    ApiService().onUnauthorized = () {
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
      theme: getStudentTheme(
        brightness: Brightness.light,
        primaryColor: customPrimary,
      ),
      darkTheme: getStudentTheme(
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

        Widget appChild = DesktopViewportScale(
          child: child ?? const SizedBox.shrink(),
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
