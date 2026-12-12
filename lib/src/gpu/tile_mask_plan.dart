import '../native/draw_command.dart';
import 'draw_entry.dart';

/// Assigns dense texture slots to batches and returns their mask ranges.
///
/// Each consecutive run of clipping masks replaces the previous run. Batches
/// before the first mask share that first run. Without any masks they need a
/// cleared texture. Ranges exclude their end index and omit runs that no batch samples.
List<({int start, int end})> planTileMasks(List<DrawEntry> entries) {
  final ranges = <({int start, int end})>[];
  var start = 0;
  var end = 0;
  var used = false;
  for (var index = 0; index < entries.length; index++) {
    final entry = entries[index];
    if (entry.shader == ShaderType.clippingMask &&
        entry.stencilMode == StencilModeType.clippingMask) {
      if (end != index) {
        if (end > 0 && used) {
          ranges.add((start: start, end: end));
          used = false;
        }
        start = index;
      }
      end = index + 1;
    } else if (entry.batchMemberCount > 0) {
      entry.tileMaskGroup = ranges.length;
      used = true;
    }
  }
  if (used) ranges.add((start: start, end: end));

  return ranges;
}
