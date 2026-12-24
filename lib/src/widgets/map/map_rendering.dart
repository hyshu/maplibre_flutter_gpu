part of '../maplibre_map.dart';

extension _MapRendering on _MapLibreMapState {
  void _scheduleRepaint() {
    if (_renders.isRepaintPending ||
        !_initialized ||
        !_renders.isRenderingAllowed) {
      return;
    }
    final bridge = _bridge;
    final needsRepaint = bridge.frameNeedsRepaint;
    final cameraMoving = bridge.isCameraMoving();
    final flingAnimating = _gestures.isFlinging;
    final mapIdle = bridge.isMapIdle();
    if (isMapRenderSettled(
      styleLoaded: _style.isLoaded,
      mapIdle: mapIdle,
      cameraMoving: cameraMoving,
      flingAnimating: flingAnimating,
    )) {
      widget.onMapIdle?.call();

      return;
    }
    if (!shouldScheduleFrame(
      needsRepaint: needsRepaint,
      cameraMoving: cameraMoving,
      flingAnimating: flingAnimating,
      supportsEventDrivenRendering: bridge.supportsEventDrivenRendering,
      styleLoaded: _style.isLoaded,
      mapIdle: mapIdle,
    )) {
      return;
    }
    final needsContinuousFrame = needsRepaint || cameraMoving || flingAnimating;
    final interval = needsContinuousFrame
        ? const Duration(milliseconds: 16)
        : const Duration(milliseconds: 150);
    _renders.scheduleRepaint(interval);
  }

  void _onNativeRenderRequested() {
    if (!mounted || !_initialized) return;
    if (!_rendered) {
      // Only the startup pump may render before the painter is mounted.
      _style.wakeStartupIfReady(_bridge.isStyleLoaded);

      return;
    }
    _renders.scheduleNativeRender();
  }

  void _finishScheduledRender() {
    if (!_renders.isRenderingAllowed) return;
    _emitProgrammaticCameraIdleIfSettled();
    if (!mounted || !_initialized) return;
    if (isMapRenderSettled(
      styleLoaded: _style.isLoaded,
      mapIdle: _bridge.isMapIdle(),
      cameraMoving: _bridge.isCameraMoving(),
      flingAnimating: _gestures.isFlinging,
    )) {
      widget.onMapIdle?.call();

      return;
    }
    scheduleRepaint();
  }

  void _onProgrammaticCameraChange() {
    if (!mounted || !_initialized) return;
    _gestures.stopFling();
    // A sequence of camera jumps can settle between consecutive frames.
    // Only pre-render after a quiet period so continuous input stays coalesced.
    final afterPause =
        !_cameraChangeInterval.isRunning ||
        _cameraChangeInterval.elapsedMilliseconds >= 100;
    _cameraChangeInterval
      ..reset()
      ..start();
    if (afterPause &&
        !_programmaticCameraIdlePending &&
        _rendered &&
        _renders.isRenderingAllowed &&
        !_renders.isRepaintPending &&
        !_applyingFrameSnapshot &&
        _pendingFrameSnapshot == null &&
        _bridge.supportsAsyncRendering) {
      _bridge.renderFrameAsync();
    }
    _programmaticCameraIdlePending = true;
    // Coalesce camera updates and native render requests into one frame.
    _renders.scheduleNativeRender(force: true);
  }

  void _emitProgrammaticCameraIdleIfSettled() {
    if (!_renders.isRenderingAllowed ||
        !_programmaticCameraIdlePending ||
        _bridge.isCameraMoving()) {
      return;
    }
    _programmaticCameraIdlePending = false;
    widget.onCameraIdle?.call();
  }

  void _renderFrame() {
    // Leave startup snapshots to the synchronous initialization pump.
    if (!_initialized || !_rendered) return;
    if (!_renders.isRenderingAllowed) {
      _renders.deferToResume();

      return;
    }
    final bridge = _bridge;
    final usesAsyncRendering = bridge.supportsAsyncRendering;
    NativeFrameSnapshotLease? acquiredSnapshot;
    if (usesAsyncRendering) {
      final pendingSnapshot = _pendingFrameSnapshot;
      if (pendingSnapshot?.isActive ?? false) {
        // Repaint an applied snapshot without advancing frame state again.
        _gpuFrame.value++;
        bridge.renderFrameAsync();

        return;
      }
      _pendingFrameSnapshot = null;
      acquiredSnapshot = bridge.acquireFrameSnapshot();
      if (acquiredSnapshot == null) {
        bridge.renderFrameAsync();

        return;
      }
      if (acquiredSnapshot.generation == _lastProcessedFrameGeneration) {
        acquiredSnapshot.release();
        bridge.renderFrameAsync();

        return;
      }
      _pendingFrameSnapshot = acquiredSnapshot;
    } else {
      final nativeRender = SymbolProfileCounters.enabled
          ? (Stopwatch()..start())
          : null;
      bridge.frameBegin();
      bridge.renderFrame();
      bridge.frameEnd();
      if (nativeRender != null) {
        SymbolProfileCounters.add(
          SymbolProfileCounters.nativeRenderMicros,
          nativeRender.elapsedMicroseconds,
        );
      }
    }
    _applyingFrameSnapshot = true;
    SymbolProfileCounters.add(SymbolProfileCounters.nativeRenderCalls);
    try {
      final wasStyleLoaded = _style.isLoaded;
      final controller = _controller;
      final camera = bridge.frameGetCamera();
      final transform = camera == null ? null : bridge.frameGetMapTransform();
      _gpuRenderer!.frameSeq++;
      final frame = camera == null
          ? null
          : MapFrameState(
              camera: CameraPosition(
                target: LatLng(camera.latitude, camera.longitude),
                zoom: camera.zoom,
                bearing: camera.bearing,
                tilt: camera.pitch,
              ),
              logicalSize: _viewport.logicalSize,
              physicalSize: Size(
                _viewport.physicalWidth.toDouble(),
                _viewport.physicalHeight.toDouble(),
              ),
              devicePixelRatio: _viewport.devicePixelRatio,
              sequence: _gpuRenderer!.frameSeq,
              isGlobeRendering: transform == null && bridge.isGlobeRendering,
              mapTransform: transform == null
                  ? null
                  : MapLibreGpuMapTransform(
                      viewProjectionMatrix: transform.viewProjectionMatrix,
                      worldSize: transform.worldSize,
                      originX: transform.originX,
                      originY: transform.originY,
                      zoom: transform.zoom,
                    ),
            );
      // The native camera can advance after rendering. Use only metadata from
      // this exported frame, which stays pinned during async frame adoption.
      final location = widget.userLocation;
      _userLocationProjection.value = frame == null || location == null
          ? null
          : frame.isGlobeRendering
          ? UserLocationProjection.captureGlobe(
              location: location,
              frame: frame,
              project: bridge.wrappedLatLonsToScreen,
            )
          : UserLocationProjection.capture(
              location: location,
              frame: frame,
              transform: transform,
            );
      final cameraChanged =
          controller?.notifyCameraChanged(
            notifyListeners: widget.trackCameraPosition,
            viewportChanged: _viewportNotificationPending,
            frameState: frame,
          ) ??
          false;
      if (!mounted || !_initialized || !_renders.isRenderingAllowed) return;
      _viewportNotificationPending = false;
      _gpuRenderer!.zoom =
          frame?.camera.zoom ??
          controller?.cameraPosition?.zoom ??
          bridge.getCameraZoom();
      final labelSync = SymbolProfileCounters.enabled
          ? (Stopwatch()..start())
          : null;
      final labelsChanged = _labels.syncFromNative(bridge);
      if (labelSync != null) {
        SymbolProfileCounters.add(
          SymbolProfileCounters.labelSyncMicros,
          labelSync.elapsedMicroseconds,
        );
        if (labelsChanged) {
          SymbolProfileCounters.add(SymbolProfileCounters.labelsChangedFrames);
        }
      }
      final nextNativeCommandLayerIndices = _gpuRenderer!.commandLayerIndices(
        bridge.frameGetMetadata(),
      );
      final spriteAtlasChanged = _labels.hasDifferentSpriteAtlas(
        _style.spriteAtlas,
      );
      final labelsNeedProjection =
          labelsChanged ||
          spriteAtlasChanged ||
          (cameraChanged && _labels.entries.isNotEmpty);
      if (labelsNeedProjection) {
        final projection = SymbolProfileCounters.enabled
            ? (Stopwatch()..start())
            : null;
        _labels.cacheScreenPositions(bridge, _style.spriteAtlas);
        if (projection != null) {
          SymbolProfileCounters.add(
            SymbolProfileCounters.labelProjectionMicros,
            projection.elapsedMicroseconds,
          );
        }
      }
      final usesSingleGpuSurface =
          widget.gpuMapRenderCallback != null ||
          widget.gpuRenderCallback != null ||
          widget.symbolCompositingMode == .fastOverlay;
      final nextSymbolGpuStratumSlots = usesSingleGpuSurface
          ? const <int>[0]
          : symbolGpuStratumSlots(
              _labels.symbolLayerIndices,
              nativeCommandLayerIndices: nextNativeCommandLayerIndices,
            );
      final symbolGpuTopologyChanged = !listEquals(
        _symbolGpuStratumSlots,
        nextSymbolGpuStratumSlots,
      );
      _nativeCommandLayerIndices = nextNativeCommandLayerIndices;
      _symbolGpuStratumSlots = nextSymbolGpuStratumSlots;
      if (frame != null) {
        _frameState.value = frame;
        widget.onFrame?.call(frame);
      }
      if (!mounted || !_initialized || !_renders.isRenderingAllowed) return;
      if (cameraChanged && widget.onCameraMove != null) {
        final pos = frame?.camera ?? controller?.cameraPosition;
        if (pos != null) widget.onCameraMove?.call(pos);
        if (!mounted || !_initialized || !_renders.isRenderingAllowed) return;
      }
      if (acquiredSnapshot != null) {
        _lastProcessedFrameGeneration = acquiredSnapshot.generation;
      }
      _gpuFrame.value++;
      // Read frame state before style completion can change camera constraints.
      _updateStyleLoadedState();
      if (!mounted || !_initialized || !_renders.isRenderingAllowed) return;
      if (!wasStyleLoaded && _style.isLoaded) {
        _updateMapState(() {});
      } else {
        if (labelsChanged || spriteAtlasChanged || symbolGpuTopologyChanged) {
          SymbolProfileCounters.add(SymbolProfileCounters.fullSymbolUpdates);
          _symbolVersion.value++;
        } else if (labelsNeedProjection) {
          SymbolProfileCounters.add(SymbolProfileCounters.relayoutUpdates);
          _symbolLayoutVersion.value++;
        } else {
          SymbolProfileCounters.add(SymbolProfileCounters.noSymbolChangeFrames);
        }
        if (cameraChanged &&
            (widget.compassEnabled || widget.scaleControlEnabled)) {
          _controlsVersion.value++;
        }
      }
      // Queue native work after all synchronous frame state has been read.
      if (usesAsyncRendering) {
        bridge.renderFrameAsync();
      }
    } catch (_) {
      if (identical(_pendingFrameSnapshot, acquiredSnapshot)) {
        _pendingFrameSnapshot = null;
      }
      acquiredSnapshot?.release();
      rethrow;
    } finally {
      _finishApplyingFrameSnapshot();
    }
  }
}
