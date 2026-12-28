// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;

const String _kChunkReloadTsKey = 'shamiit_chunk_reload_ts';
const int _kCooldownMs = 15000;

/// Attempts a single guarded hard reload when a deferred Dart JS chunk fails
/// to load (typically because a newer release was deployed while this tab was
/// open and old `main.dart.js_*.part.js` chunks were replaced on the server).
///
/// Returns `true` if a reload was initiated, or `false` if a reload already
/// occurred within the cooldown window (e.g. genuine offline state).
bool tryAutoReloadForStaleChunk() {
  try {
    final now = DateTime.now().millisecondsSinceEpoch;
    final raw = html.window.sessionStorage[_kChunkReloadTsKey];
    final last = raw != null ? int.tryParse(raw) ?? 0 : 0;
    if (now - last < _kCooldownMs) {
      return false;
    }
    html.window.sessionStorage[_kChunkReloadTsKey] = now.toString();
    _purgeLegacySwAndReload();
    return true;
  } catch (_) {
    return false;
  }
}

/// Unconditionally clears the loop guard and reloads the latest deployed build.
void forceHardReloadForLatestBuild() {
  try {
    html.window.sessionStorage.remove(_kChunkReloadTsKey);
  } catch (_) {}
  _purgeLegacySwAndReload();
}

void _purgeLegacySwAndReload() {
  unawaited(_asyncPurgeAndReload());
}

Future<void> _asyncPurgeAndReload() async {
  try {
    final sw = html.window.navigator.serviceWorker;
    if (sw != null) {
      final regs = await sw.getRegistrations().timeout(const Duration(seconds: 2));
      await Future.wait(regs.map((r) => r.unregister())).timeout(const Duration(seconds: 2));
    }
  } catch (_) {}
  try {
    final caches = html.window.caches;
    if (caches != null) {
      final keys = await caches.keys().timeout(const Duration(seconds: 2));
      await Future.wait(keys.map((k) => caches.delete(k))).timeout(const Duration(seconds: 2));
    }
  } catch (_) {}
  try {
    final uri = Uri.parse(html.window.location.href);
    final qp = Map<String, String>.from(uri.queryParameters);
    qp['_cb'] = DateTime.now().millisecondsSinceEpoch.toString();
    final busted = uri.replace(queryParameters: qp).toString();
    html.window.location.replace(busted);
  } catch (_) {
    try {
      html.window.location.reload();
    } catch (_) {
      html.window.location.assign(html.window.location.href);
    }
  }
}
