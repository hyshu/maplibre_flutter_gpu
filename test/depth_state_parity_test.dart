import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_flutter_gpu/src/frame/draw_flags.dart';
import 'package:maplibre_flutter_gpu/src/widgets/map_gpu_painter.dart';

import 'support/source_files.dart';

void main() {
  test('resolved native depth flags remain independent of paint flags', () {
    const depthTest = 1 << 22;
    const depthWrite = 1 << 23;

    expect(drawCommandUsesDepth(0), isFalse);
    expect(drawCommandWritesDepth(0), isFalse);
    expect(drawCommandUsesDepth(depthTest), isTrue);
    expect(drawCommandWritesDepth(depthTest), isFalse);
    expect(drawCommandUsesDepth(depthTest | depthWrite), isTrue);
    expect(drawCommandWritesDepth(depthTest | depthWrite), isTrue);

    // The highest paint-property flag must not alias render state.
    const fillOutlineOpacity = 1 << 21;
    expect(drawCommandUsesDepth(fillOutlineOpacity), isFalse);
    expect(drawCommandWritesDepth(fillOutlineOpacity), isFalse);
  });

  test(
    'native resolves depth and depth-tested commands bypass x/y-only merge',
    () {
      final flags = File(
        'vendor/maplibre-native/include/mln/command_export/draw_command.hpp',
      ).readAsStringSync();
      final drawable = File(
        'vendor/maplibre-native/src/mln/command_export/drawable.cpp',
      ).readAsStringSync();
      final merge = SourceFiles.nativeCommands;

      expect(flags, contains('DepthTest = 1u << 22'));
      expect(flags, contains('DepthWrite = 1u << 23'));
      expect(drawable, contains('parameters.depthModeFor3D()'));
      expect(drawable, contains('parameters.depthModeForSublayer'));
      expect(
        drawable,
        contains('depthMode.func != gfx::DepthFunctionType::Always'),
      );
      expect(
        drawable,
        contains('depthMode.mask == gfx::DepthMaskType::ReadWrite'),
      );
      expect(
        merge,
        contains('DrawCommandFlags::DepthTest | DrawCommandFlags::DepthWrite'),
      );
      expect(merge, contains('if ((cmd.flags & depthFlags) != 0) continue;'));
    },
  );

  test('only isolated strata in a single native pass discard attachments', () {
    ({bool discard, bool transient}) policy({
      TargetPlatform platform = TargetPlatform.iOS,
      bool callback = false,
      bool separate = false,
      int strata = 1,
    }) => gpuDepthStencilPolicy(
      platform: platform,
      hasGpuCallback: callback,
      submitEachRenderPass: separate,
      stratumCount: strata,
    );

    const retain = (discard: false, transient: false);
    expect(policy(callback: true), retain);
    expect(policy(separate: true), retain);
    expect(policy(strata: 2), retain);
    for (final platform in TargetPlatform.values) {
      expect(policy(platform: platform), (
        discard: true,
        transient: platform == TargetPlatform.iOS,
      ));
    }
  });

  test('logical passes can discard both aspects in a single native pass', () {
    final renderer = SourceFiles.renderer;
    expect(
      renderer,
      contains('if (discardDepthStencil && _singlePassRecorder != null)'),
    );
    expect(renderer, contains('depthStoreAction = .dontCare'));
    expect(renderer, contains('stencilStoreAction = .dontCare'));
    expect(renderer, contains('depthStoreAction = .store'));
    expect(renderer, contains('stencilStoreAction = .store'));
  });

  test('renderer shares depth/stencil while preserving read-only depth', () {
    final renderer = SourceFiles.renderer;

    expect(renderer, contains('drawCommandUsesDepth(first.flags)'));
    expect(renderer, contains('drawCommandWritesDepth(first.flags)'));
    expect(renderer, contains('final mainDepthStencilTexture ='));
    expect(renderer, contains('gpu.RenderPass? activePass;'));
    expect(renderer, contains('activeDepthWrite != plan.depthWrite'));
    expect(renderer, contains('depthStencilTexture: mainDepthStencilTexture'));
    expect(renderer, contains('? prepareDepthStencilTexture(texture)'));
    expect(renderer, contains('depthStoreAction: .store'));
    expect(renderer, contains('stencilStoreAction: .store'));
    expect(renderer, contains('setDepthWriteEnable(depthWrite)'));
  });
}
