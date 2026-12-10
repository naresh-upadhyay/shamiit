import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:master_shamiit_com/app_router.dart';

void main() async {
  usePathUrlStrategy();
  WidgetsFlutterBinding.ensureInitialized();
  await MasterConfig.initialize();

  final container = ProviderContainer();
  await container.read(masterAppearanceProvider.notifier).initialize();
  await container.read(masterAuthProvider.notifier).restore();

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
    final appearance = ref.watch(masterAppearanceProvider);

    MasterApiService().onUnauthorized = () {
      Future.microtask(() => ref.read(masterAuthProvider.notifier).logout());
    };

    return MaterialApp.router(
      title: 'SHAMIIT — Master Company Portal',
      debugShowCheckedModeBanner: false,
      themeMode: appearance.themeMode,
      theme: buildMasterTheme(
        brightness: Brightness.light,
        primaryColor: appearance.primaryColor,
      ),
      darkTheme: buildMasterTheme(
        brightness: Brightness.dark,
        primaryColor: appearance.primaryColor,
      ),
      routerConfig: router,
    );
  }
}
