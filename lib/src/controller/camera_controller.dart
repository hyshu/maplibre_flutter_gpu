part of 'maplibre_map_controller.dart';

mixin _CameraController on _ControllerBinding {
  CameraPosition? _cameraPosition;
  MapFrameState? _frameState;
  var _cameraTransitionGeneration = 0;
  // Immediate updates share a generation so they compose in call order.
  // Animations and gestures invalidate moves that are still waiting.
  var _cameraMutationGeneration = 0;
  Future<void>? _cameraMutationTail;

  void _ensureCameraMutationAllowed() {
    _ensureNotDisposed();
    if (_isCameraControlled?.call() ?? false) {
      throw StateError('MapLibreMap.cameraPosition controls the camera');
    }
  }

  /// The latest camera position cached by this controller.
  ///
  /// The cache is initialized before [MapLibreMap.onMapCreated] is called, so a
  /// controller received there has a non-null position. Reading this property
  /// does not query MapLibre. Use [queryCameraPosition] to refresh the cache
  /// before reading the result.
  CameraPosition? get cameraPosition {
    _ensureNotDisposed();

    return _cameraPosition;
  }

  /// Whether a programmatic camera transition or pending update is active.
  ///
  /// This includes updates waiting for a frame snapshot and transitions started
  /// by [animateCamera] and [easeCamera]. Native movement is treated as stopped
  /// when the runtime cannot report it.
  bool get isCameraMoving {
    _ensureNotDisposed();

    return _cameraMutationTail != null || _bridge.isCameraMoving();
  }

  /// Moves the camera without animation according to `update`.
  ///
  /// Starting this move interrupts the completion of any earlier
  /// [animateCamera] or [easeCamera] call. The returned future completes with
  /// `true` when MapLibre accepts the update and `false` when it cannot be
  /// applied. This implementation does not return `null`.
  ///
  /// Moves wait for any active frame snapshot and apply in call order, even
  /// when their futures are not awaited. A later animation or gesture cancels
  /// moves that are still waiting. Disposal or external camera control while
  /// waiting also returns `false`.
  ///
  /// A successful result does not wait for the updated map frame to render.
  /// This method throws a [StateError] while [MapLibreMap.cameraPosition]
  /// controls the camera.
  Future<bool?> moveCamera(CameraUpdate update) async {
    _ensureCameraMutationAllowed();
    _cameraTransitionGeneration++;
    final generation = _cameraMutationGeneration;

    return _mutateCamera(
      isCurrent: () => generation == _cameraMutationGeneration,
      mutate: () => _applyCameraUpdate(
        update,
        duration: Duration.zero,
        interpolation: null,
        flyTo: false,
      ),
    );
  }

  /// Animates the camera according to `update`.
  ///
  /// Full camera positions and geographic bounds request a flight transition.
  /// [CameraUpdate.scrollBy], [CameraUpdate.zoomBy], [CameraUpdate.zoomIn],
  /// and [CameraUpdate.zoomOut] use their corresponding animated operations.
  /// Full camera positions, scrolling, and zooming fall back to eased or
  /// immediate moves when their animated operations are unavailable.
  /// Geographic bounds require native camera fitting support.
  ///
  /// `duration` defaults to 300 milliseconds. A duration of [Duration.zero]
  /// applies the update immediately.
  ///
  /// The returned future completes with `true` after the transition settles. It
  /// completes with `false` when MapLibre rejects the update, a newer camera
  /// update, gesture, or external camera control interrupts the transition,
  /// the transition does not settle, or the controller is disposed before
  /// completion. This implementation does not return `null`.
  /// Explicit rendering pause interrupts the transition. New animations return
  /// `false` while paused, including animations with a zero duration.
  ///
  /// This method throws a [StateError] while [MapLibreMap.cameraPosition]
  /// controls the camera.
  Future<bool?> animateCamera(CameraUpdate update, {Duration? duration}) async {
    _ensureCameraMutationAllowed();
    if (_renderingPaused) return false;
    final transitionDuration = duration ?? const Duration(milliseconds: 300);
    final generation = ++_cameraTransitionGeneration;
    _cameraMutationGeneration++;
    final applied = await _mutateCamera(
      isCurrent: () => generation == _cameraTransitionGeneration,
      mutate: () => _applyCameraUpdate(
        update,
        duration: transitionDuration,
        interpolation: null,
        flyTo: true,
      ),
    );
    if (!applied) return false;

    return _waitForCameraTransition(transitionDuration, generation);
  }

  /// Animates the camera according to `update` using an easing transition.
  ///
  /// `duration` defaults to 300 milliseconds. A duration of [Duration.zero]
  /// applies the update immediately. When `interpolation` is `null`, MapLibre
  /// chooses its default interpolation. An unavailable easing operation falls
  /// back to an immediate move.
  ///
  /// The returned future completes with `true` after the transition settles. It
  /// completes with `false` when MapLibre rejects the update, a newer camera
  /// update, gesture, or external camera control interrupts the transition,
  /// the transition does not settle, or the controller is disposed before
  /// completion.
  /// Explicit rendering pause interrupts the transition. New animations return
  /// `false` while paused, including animations with a zero duration.
  ///
  /// This method throws a [StateError] while [MapLibreMap.cameraPosition]
  /// controls the camera.
  Future<bool> easeCamera(
    CameraUpdate update, {
    Duration? duration,
    CameraAnimationInterpolation? interpolation,
  }) async {
    _ensureCameraMutationAllowed();
    if (_renderingPaused) return false;
    final transitionDuration = duration ?? const Duration(milliseconds: 300);
    final generation = ++_cameraTransitionGeneration;
    _cameraMutationGeneration++;
    final applied = await _mutateCamera(
      isCurrent: () => generation == _cameraTransitionGeneration,
      mutate: () => _applyCameraUpdate(
        update,
        duration: transitionDuration,
        interpolation: interpolation,
        flyTo: false,
      ),
    );
    if (!applied) return false;

    return _waitForCameraTransition(transitionDuration, generation);
  }

  /// Queries MapLibre for the current camera position and updates the cache.
  ///
  /// The returned future completes with the refreshed [cameraPosition]. A
  /// controller received from [MapLibreMap.onMapCreated] completes with a
  /// non-null position while it remains active.
  Future<CameraPosition?> queryCameraPosition() async {
    _ensureNotDisposed();
    _syncCameraFromBridge();

    return _cameraPosition;
  }

  /// Animates the camera to fit the given geographic bounds.
  ///
  /// `west`, `north`, `south`, and `east` are specified in degrees. `padding` is
  /// applied equally to every viewport edge in logical pixels. `duration`
  /// defaults to 200 milliseconds. A duration of [Duration.zero] applies the
  /// update immediately.
  ///
  /// The returned future completes when the transition settles, is interrupted,
  /// or is rejected. It does not report whether MapLibre accepted the update.
  /// Use [animateCamera] with [CameraUpdate.newLatLngBounds] when that result is
  /// needed.
  /// This method throws a [StateError] while [MapLibreMap.cameraPosition]
  /// controls the camera.
  Future<void> setCameraBounds({
    required double west,
    required double north,
    required double south,
    required double east,
    required int padding,
    Duration duration = const Duration(milliseconds: 200),
  }) => animateCamera(
    CameraUpdate.newLatLngBounds(
      LatLngBounds(
        southwest: LatLng(south, west),
        northeast: LatLng(north, east),
      ),
      left: padding.toDouble(),
      top: padding.toDouble(),
      right: padding.toDouble(),
      bottom: padding.toDouble(),
    ),
    duration: duration,
  );

  /// Changes the logical-pixel insets used for camera calculations.
  ///
  /// Each edge in `insets` is measured inward from the corresponding edge of the
  /// [MapLibreMap]. When `animated` is `false`, the change is immediate. When it
  /// is `true`, the camera transitions for `duration`, which defaults to 300
  /// milliseconds.
  ///
  /// The returned future completes after an immediate update is accepted or an
  /// animated transition settles or is interrupted. It throws a [StateError]
  /// when MapLibre rejects the insets or [MapLibreMap.cameraPosition] controls
  /// the camera.
  ///
  /// Insets wait for any active frame snapshot. Immediate changes apply in
  /// call order with [moveCamera]. Animated changes cancel pending moves.
  /// Animated changes are ignored while rendering is explicitly paused.
  Future<void> updateContentInsets(
    EdgeInsets insets, [
    bool animated = false,
    Duration duration = const Duration(milliseconds: 300),
  ]) async {
    _ensureCameraMutationAllowed();
    if (animated && _renderingPaused) return;
    final generation = ++_cameraTransitionGeneration;
    if (animated) _cameraMutationGeneration++;
    final mutationGeneration = _cameraMutationGeneration;
    final applied = await _mutateCamera(
      isCurrent: () => animated
          ? generation == _cameraTransitionGeneration
          : mutationGeneration == _cameraMutationGeneration,
      mutate: () {
        _bridge.setContentInsets(
          top: insets.top,
          left: insets.left,
          bottom: insets.bottom,
          right: insets.right,
          animated: animated,
          duration: duration,
        );

        return true;
      },
    );
    if (applied && animated) {
      await _waitForCameraTransition(duration, generation);
    }
  }

  /// Resets the camera bearing to north while preserving its other properties.
  ///
  /// The returned future completes after the immediate camera update is
  /// requested or canceled. It does not wait for the updated map frame to render.
  /// This method throws a [StateError] while [MapLibreMap.cameraPosition]
  /// controls the camera.
  Future<void> resetNorth() async =>
      await moveCamera(CameraUpdate.bearingTo(0));

  /// Serializes native mutations without holding the queue during animations.
  ///
  /// The completion tail always succeeds so a rejected operation cannot block
  /// later requests. Requests are checked for cancellation after frame release.
  Future<bool> _mutateCamera({
    required bool Function() isCurrent,
    required bool Function() mutate,
  }) async {
    final previous = _cameraMutationTail;
    final completed = Completer<void>();
    final tail = completed.future;
    _cameraMutationTail = tail;
    try {
      if (previous != null) await previous;
      if (_disposed || !isCurrent() || (_isCameraControlled?.call() ?? false)) {
        return false;
      }
      final prepare = _beforeCameraMutation;
      if (prepare != null) await prepare();
      if (_disposed || !isCurrent() || (_isCameraControlled?.call() ?? false)) {
        return false;
      }
      final applied = mutate();
      if (applied) _cameraChanged();

      return applied;
    } finally {
      if (identical(_cameraMutationTail, tail)) _cameraMutationTail = null;
      completed.complete();
    }
  }

  bool _applyCameraUpdate(
    CameraUpdate update, {
    required Duration duration,
    required CameraAnimationInterpolation? interpolation,
    required bool flyTo,
  }) {
    if (_cameraPosition == null) return false;
    final easing = interpolation?.index ?? -1;
    switch (update.kind) {
      case .bounds:
        final bounds = update.bounds!;

        return _bridge.fitCameraBounds(
          south: bounds.southwest.latitude,
          west: bounds.west,
          north: bounds.northeast.latitude,
          east: bounds.east,
          left: update.left,
          top: update.top,
          right: update.right,
          bottom: update.bottom,
          duration: duration,
          easing: easing,
          flyTo: flyTo,
        );
      case .scroll:
        if (duration == Duration.zero) {
          _bridge.moveBy(update.dx, update.dy);

          return true;
        }
        return _bridge.moveByAnimated(
          dx: update.dx,
          dy: update.dy,
          duration: duration,
          easing: easing,
        );
      case .zoomBy || .zoomIn || .zoomOut:
        return _bridge.scaleByAnimated(
          amount: update.amount,
          focus: update.focus,
          duration: duration,
          easing: easing,
        );
      default:
        if (update.kind != .cameraPosition) {
          // MapLibre fills the omitted fields on its owner thread from the
          // camera left by earlier accepted operations. A live read here
          // would wait for that thread while it renders a frame.
          final options = update.cameraOptions;
          final target = options.target;

          return _bridge.applyPartialCamera(
            center: target == null
                ? null
                : (latitude: target.latitude, longitude: target.longitude),
            zoom: options.zoom,
            bearing: options.bearing,
            pitch: options.tilt,
            duration: duration,
            easing: easing,
            flyTo: flyTo,
          );
        }
        final next = update.cameraPosition!;
        if (duration == Duration.zero) {
          _bridge.setCameraFull(
            next.target.latitude,
            next.target.longitude,
            next.zoom,
            next.bearing,
            next.tilt,
          );

          return true;
        }
        if (flyTo) {
          return _bridge.animateCameraFull(
            latitude: next.target.latitude,
            longitude: next.target.longitude,
            zoom: next.zoom,
            bearing: next.bearing,
            pitch: next.tilt,
            duration: duration,
          );
        }
        return _bridge.easeCameraFull(
          latitude: next.target.latitude,
          longitude: next.target.longitude,
          zoom: next.zoom,
          bearing: next.bearing,
          pitch: next.tilt,
          duration: duration,
          easing: easing,
        );
    }
  }

  void _cameraChanged() {
    final callback = _onCameraChangeRequested;
    if (callback != null) {
      callback();
    } else if (_syncCameraFromBridge()) {
      notifyListeners();
    }
  }

  Future<bool> _waitForCameraTransition(
    Duration duration,
    int generation,
  ) async {
    if (_disposed ||
        _renderingPaused ||
        generation != _cameraTransitionGeneration ||
        (_isCameraControlled?.call() ?? false)) {
      return false;
    }
    if (duration == Duration.zero) return true;
    final timeout = duration + const Duration(seconds: 2);
    final stopwatch = Stopwatch()..start();
    var observedMoving = false;
    while (!_disposed && stopwatch.elapsed < timeout) {
      if (_renderingPaused ||
          generation != _cameraTransitionGeneration ||
          (_isCameraControlled?.call() ?? false)) {
        return false;
      }
      final moving = _bridge.isCameraMoving();
      observedMoving = observedMoving || moving;
      if (observedMoving && !moving) {
        _syncCameraFromBridge();

        return true;
      }
      if (!observedMoving && stopwatch.elapsed >= duration) {
        _syncCameraFromBridge();

        return true;
      }
      await Future.pause(const Duration(milliseconds: 16));
    }
    return !_disposed &&
        !_renderingPaused &&
        generation == _cameraTransitionGeneration &&
        !(_isCameraControlled?.call() ?? false) &&
        !_bridge.isCameraMoving();
  }

  /// Transfers camera ownership to a gesture.
  ///
  /// This package-internal hook cancels the native transition and causes the
  /// future from an active [animateCamera] or [easeCamera] call to complete with
  /// `false`. It does nothing after the controller is disposed.
  @internal
  void notifyCameraGestureStarted() => cancelCameraUpdates();

  /// Cancels pending controller updates and native camera transitions.
  ///
  /// This package-internal hook transfers ownership to an external camera
  /// input or gesture. Interrupted updates and transitions complete with
  /// `false`. It does not notify listeners or request a frame, and it does
  /// nothing after disposal.
  @internal
  void cancelCameraUpdates() {
    if (_disposed) return;
    _invalidateCameraUpdates();
    _bridge.cancelCameraTransitions();
  }

  void _invalidateCameraUpdates() {
    _cameraTransitionGeneration++;
    _cameraMutationGeneration++;
  }

  CameraPosition _readCameraFromBridge() {
    final camera = _bridge.getCamera();

    return CameraPosition(
      bearing: camera.bearing,
      target: LatLng(camera.latitude, camera.longitude),
      tilt: camera.pitch,
      zoom: camera.zoom,
    );
  }

  bool _syncCameraFromBridge() {
    final next = _readCameraFromBridge();
    if (next == _cameraPosition) return false;
    _cameraPosition = next;

    return true;
  }

  /// Synchronizes the cached camera after a map frame or gesture update.
  ///
  /// This method is for package code. When [frameState] is provided, it returns
  /// `true` when the camera differs from the previously adopted frame, or from
  /// the cached [cameraPosition] before the first adoption. Without frame
  /// metadata, it reads MapLibre and compares with the cached camera.
  /// When `notifyListeners` is `true`, changes to the camera, projection or
  /// viewport notify listeners. A projection change alone keeps the camera
  /// stationary and returns `false`.
  /// The caller reports viewport changes after a native frame is available
  /// so listeners can project coordinates using the updated viewport.
  /// When [frameState] is provided, both caches use its snapshot before any
  /// listeners run. Otherwise the camera is read from MapLibre.
  bool notifyCameraChanged({
    bool notifyListeners = true,
    bool viewportChanged = false,
    MapFrameState? frameState,
  }) {
    _ensureNotDisposed();
    final bool changed;
    final projectionChanged =
        frameState != null &&
        frameState.isGlobeRendering != (_frameState?.isGlobeRendering ?? false);
    if (frameState != null) {
      final previousCamera = _frameState?.camera ?? _cameraPosition;
      changed = frameState.camera != previousCamera;
      _frameState = frameState;
      _cameraPosition = frameState.camera;
    } else {
      changed = _syncCameraFromBridge();
    }
    if ((changed || viewportChanged || projectionChanged) && notifyListeners) {
      super.notifyListeners();
    }

    return changed;
  }

  void _disposeCamera() {
    _cameraTransitionGeneration++;
    _cameraMutationGeneration++;
    _cameraPosition = null;
    _frameState = null;
  }
}
