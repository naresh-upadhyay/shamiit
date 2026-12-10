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
        ref.read(platformAuthProvider.notifier).logout();
        ref.read(masterAuthProvider.notifier).logout();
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
    );
  }
}
