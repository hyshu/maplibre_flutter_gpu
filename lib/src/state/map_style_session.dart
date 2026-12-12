// Owns the loaded state and sprite atlas for the current style.
//
// Generation checks prevent an atlas from being adopted after its style has
// been replaced.
library;

import 'dart:async';

/// Loads an atlas referenced by a style source.
typedef SpriteAtlasLoader<A> = Future<A?> Function(
  String styleSource, {
  String? baseStyleUrl,
});

/// Manages loaded state and sprite atlas ownership for one active style.
class MapStyleSession<A extends Object>({
  required final SpriteAtlasLoader<A> _loadAtlas,
  required final void Function(A atlas) _disposeAtlas,
}) {
  A? _atlas;
  var _loaded = false;
  var _disposed = false;
  var _generation = 0;
  Completer<void>? _startupWake;

  /// Yields for style callbacks after loading. Pending loads poll if native
  /// cannot signal readiness. Only one startup pump may wait at a time.
  Future<void> waitForStartupFrame() async {
    if (_loaded || _disposed) {
      await Future<void>.delayed(Duration.zero);

      return;
    }
    final wake = _startupWake = Completer<void>();
    await wake.future.timeout(
      const Duration(milliseconds: 50),
      onTimeout: () {},
    );
    _startupWake = null;
  }

  /// Coalesces native wakeups without starting a render from the callback.
  void wakeStartupIfReady(bool Function() ready) {
    final wake = _startupWake;
    if (wake != null && !wake.isCompleted && ready()) wake.complete();
  }

  /// The atlas for the current style, or null before one has been adopted.
  A? get spriteAtlas => _atlas;

  /// Whether native has reported the current style as fully loaded.
  bool get isLoaded => _loaded;

  /// Marks the current style as loaded.
  ///
  /// Returns true only for the first call for the current style. Returns false
  /// after this session is disposed.
  bool markLoaded() {
    if (_disposed || _loaded) return false;
    _loaded = true;

    return true;
  }

  /// Invalidates the current style and any atlas load still in progress.
  ///
  /// Releases the current atlas and clears the loaded state. Does nothing after
  /// this session is disposed.
  void beginStyleChange() {
    if (_disposed) return;
    _generation += 1;
    _loaded = false;
    _disposeCurrentAtlas();
  }

  /// Loads and adopts the atlas referenced by [styleSource].
  ///
  /// Returns false when no atlas is produced, the request becomes stale,
  /// [isAlive] reports that the owner is gone, or this session is disposed. Any
  /// unadopted atlas is disposed. Loader errors propagate to the caller.
  Future<bool> loadSpriteAtlas(
    String styleSource, {
    String? baseStyleUrl,
    bool Function()? isAlive,
  }) async {
    if (_disposed) return false;
    final generation = ++_generation;
    final atlas = await _loadAtlas(styleSource, baseStyleUrl: baseStyleUrl);
    if (atlas == null) return false;
    if (_disposed || generation != _generation || !(isAlive?.call() ?? true)) {
      _disposeAtlas(atlas);

      return false;
    }
    _disposeCurrentAtlas();
    _atlas = atlas;

    return true;
  }

  /// Releases owned state and permanently invalidates all atlas loads.
  ///
  /// Repeated calls do nothing.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    wakeStartupIfReady(() => true);
    _generation += 1;
    _loaded = false;
    _disposeCurrentAtlas();
  }

  void _disposeCurrentAtlas() {
    final atlas = _atlas;
    _atlas = null;
    if (atlas != null) _disposeAtlas(atlas);
  }
}
