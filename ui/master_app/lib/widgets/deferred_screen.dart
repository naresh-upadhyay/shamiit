import 'package:flutter/material.dart';

typedef DeferredLibraryLoader = Future<void> Function();

/// Loads a Dart deferred library chunk on demand and caches completion so
/// subsequent visits to the same route render synchronously with zero flicker.
class DeferredScreen extends StatefulWidget {
  final DeferredLibraryLoader loader;
  final WidgetBuilder builder;

  const DeferredScreen({
    super.key,
    required this.loader,
    required this.builder,
  });

  @override
  State<DeferredScreen> createState() => _DeferredScreenState();
}

class _DeferredScreenState extends State<DeferredScreen> {
  static final Set<DeferredLibraryLoader> _loaded = <DeferredLibraryLoader>{};
  static final Map<DeferredLibraryLoader, Future<void>> _inFlight =
      <DeferredLibraryLoader, Future<void>>{};

  late final Future<void>? _future;

  @override
  void initState() {
    super.initState();
    if (_loaded.contains(widget.loader)) {
      _future = null;
    } else {
      _future = _inFlight.putIfAbsent(
        widget.loader,
        () => widget.loader().then((_) => _loaded.add(widget.loader)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_future == null || _loaded.contains(widget.loader)) {
      return widget.builder(context);
    }
    return FutureBuilder<void>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.done && !snap.hasError) {
          return widget.builder(context);
        }
        if (snap.hasError) {
          return Material(
            color: const Color(0xFF080D22),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_rounded,
                        color: Color(0xFF19D5F2), size: 36),
                    const SizedBox(height: 12),
                    const Text(
                      'Unable to load module chunk.',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        _inFlight.remove(widget.loader);
                        setState(() {});
                      },
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return const Scaffold(
          backgroundColor: Color(0xFF080D22),
          body: Center(
            child: SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Color(0xFF853BFF),
              ),
            ),
          ),
        );
      },
    );
  }
}
