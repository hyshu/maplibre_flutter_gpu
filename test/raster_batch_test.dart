import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_flutter_gpu/src/gpu/draw_entry.dart';
import 'package:maplibre_flutter_gpu/src/gpu/pass_executor.dart';
import 'package:maplibre_flutter_gpu/src/gpu/resource_cache.dart';
import 'package:maplibre_flutter_gpu/src/native/draw_command.dart';

class _Buffer extends Fake implements GpuBufferEntry {
  @override
  bool isRasterTileQuad = true;
}

DrawEntry _tile(int index) {
  final tile = DrawEntry(
    0,
    ShaderType.raster,
    DrawModeType.triangles,
    0,
    1,
    4,
    6,
    _Buffer(),
    _Buffer(),
    null,
    TextureFilterType.linear,
    0,
    StencilModeType.disabled,
  );
  tile
    ..rasterArraySlice = index
    ..drawableUniformOffset = index * 512
    ..propsUniformOffset = index * 512 + 256;

  return tile;
}

void main() {
  test('raster instances stop at a state or geometry change', () {
    for (final change in <void Function(DrawEntry)>[
      (tile) => tile.rasterArraySlice = null,
      (tile) => tile.vertexBuffer!.isRasterTileQuad = false,
      (tile) => tile.indexBuffer!.isRasterTileQuad = false,
      (tile) => tile.layer++,
      (tile) => tile.textureFilter = TextureFilterType.nearest,
      (tile) => tile.depthNear = 0.25,
      (tile) => tile.depthFar = 0.5,
      (tile) => tile.drawableUniformOffset++,
      (tile) => tile.propsUniformOffset++,
      (tile) => tile.drawMode = DrawModeType.lines,
    ]) {
      final tiles = List.generate(4, _tile);
      change(tiles[2]);
      expect(
        rasterInstanceEnd(tiles, 0, 4, stencilMode: StencilModeType.disabled),
        2,
      );
    }
  });

  test('stencil references split only clipped raster runs', () {
    final tiles = List.generate(4, _tile);
    tiles[2].stencilReference = 3;
    expect(
      rasterInstanceEnd(tiles, 1, 4, stencilMode: StencilModeType.disabled),
      4,
    );
    expect(
      rasterInstanceEnd(tiles, 1, 4, stencilMode: StencilModeType.clippingTest),
      2,
    );
  });

  test('a nonstandard first mesh draws alone', () {
    final tiles = List.generate(3, _tile);
    tiles.first.indexBuffer!.isRasterTileQuad = false;
    expect(
      rasterInstanceEnd(tiles, 0, 3, stencilMode: StencilModeType.disabled),
      1,
    );
  });
}
