import 'package:flutter/material.dart';

typedef DeferredLibraryLoader = Future<void> Function();

/// Loads a Dart deferred library chunk on demand and caches completion by
/// explicit [chunkId] (avoiding Dart web tear-off equality edge cases) and
/// handles route updates safely via [didUpdateWidget].
class DeferredScreen extends StatefulWidget {
  final String? chunkId;
  final DeferredLibraryLoader loader;
  final WidgetBuilder builder;

  const DeferredScreen({
    super.key,
    this.chunkId,
    required this.loader,
    required this.builder,
  });

  @override
  State<DeferredScreen> createState() => _DeferredScreenState();
}

class _DeferredScreenState extends State<DeferredScreen> {
  static final Set<String> _loadedChunks = <String>{};
  static final Map<String, Future<void>> _inFlightChunks =
      <String, Future<void>>{};

  Future<void>? _future;
  bool _readyInState = false;

  @override
  void initState() {
    super.initState();
    _initOrReuseFuture();
  }

  @override
  void didUpdateWidget(covariant DeferredScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final chunkChanged = widget.chunkId != oldWidget.chunkId;
    final loaderChanged = widget.chunkId == null && widget.loader != oldWidget.loader;
    if (chunkChanged || loaderChanged) {
      _readyInState = false;
      _initOrReuseFuture();
    }
  }

  void _initOrReuseFuture() {
    final cid = widget.chunkId;
    if (cid != null) {
      if (_loadedChunks.contains(cid)) {
        _readyInState = true;
        _future = null;
        return;
      }
      _future = _inFlightChunks.putIfAbsent(
        cid,
        () => widget.loader().then((_) {
          _loadedChunks.add(cid);
          _inFlightChunks.remove(cid);
        }, onError: (Object err, StackTrace st) {
          _inFlightChunks.remove(cid);
          Error.throwWithStackTrace(err, st);
        }),
      );
    } else {
      _future = widget.loader().then((_) {
        if (mounted) _readyInState = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cid = widget.chunkId;
    if (_readyInState || (cid != null && _loadedChunks.contains(cid))) {
      return widget.builder(context);
    }
    return FutureBuilder<void>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.done && !snap.hasError) {
          if (cid != null) _loadedChunks.add(cid);
          _readyInState = true;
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
                        if (cid != null) _inFlightChunks.remove(cid);
                        _readyInState = false;
                        setState(_initOrReuseFuture);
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
