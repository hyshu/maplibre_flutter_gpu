#include "../Headers/MapLibreBridge.h"

// Every FFI entry point must appear here. MapLibreBridge.framework exports
// exactly these symbols, and the retained table keeps each one reachable when
// the framework is linked with dead stripping.
#define MAPLIBRE_FFI_SYMBOLS(X) \
    X(maplibre_session_create) \
    X(maplibre_session_select) \
    X(maplibre_session_release) \
    X(maplibre_init) \
    X(maplibre_is_idle) \
    X(maplibre_is_style_loaded) \
    X(maplibre_set_render_request_callback) \
    X(maplibre_set_rendering_paused) \
    X(maplibre_set_rendering_paused_async) \
    X(maplibre_process_events) \
    X(maplibre_frame_needs_repaint) \
    X(maplibre_get_physical_memory) \
    X(maplibre_get_available_memory) \
    X(maplibre_get_memory_usage) \
    X(maplibre_set_tile_cache_size) \
    X(maplibre_reduce_memory_use) \
    X(maplibre_render_frame) \
    X(maplibre_async_render_supported) \
    X(maplibre_render_frame_async) \
    X(maplibre_frame_acquire) \
    X(maplibre_frame_release) \
    X(maplibre_repack_vertices_v1) \
    X(maplibre_set_camera) \
    X(maplibre_set_camera_full) \
    X(maplibre_camera_preserves_frame) \
    X(maplibre_set_max_pitch) \
    X(maplibre_set_min_pitch) \
    X(maplibre_set_tile_lod) \
    X(maplibre_set_prefetch_zoom_delta) \
    X(maplibre_set_tile_batching) \
    X(maplibre_camera_ease_to) \
    X(maplibre_camera_fly_to) \
    X(maplibre_camera_apply_partial) \
    X(maplibre_camera_move_by_animated) \
    X(maplibre_camera_scale_by_animated) \
    X(maplibre_camera_fit_bounds) \
    X(maplibre_is_camera_moving) \
    X(maplibre_cancel_camera_transitions) \
    X(maplibre_set_content_insets) \
    X(maplibre_set_content_insets_with_duration) \
    X(maplibre_set_bounds) \
    X(maplibre_set_constrain_mode) \
    X(maplibre_get_camera) \
    X(maplibre_get_camera_lat) \
    X(maplibre_get_camera_lon) \
    X(maplibre_get_camera_zoom) \
    X(maplibre_get_camera_bearing) \
    X(maplibre_get_camera_pitch) \
    X(maplibre_get_visible_region) \
    X(maplibre_get_meters_per_pixel_at_latitude) \
    X(maplibre_drag_by) \
    X(maplibre_set_globe_free_bearing) \
    X(maplibre_is_globe_rendering) \
    X(maplibre_is_location_occluded) \
    X(maplibre_move_by) \
    X(maplibre_scale_by) \
    X(maplibre_rotate_by) \
    X(maplibre_pitch_by) \
    X(maplibre_lat_lon_to_screen) \
    X(maplibre_project_coordinates) \
    X(maplibre_screen_to_lat_lon) \
    X(maplibre_set_size) \
    X(maplibre_get_drawable_count) \
    X(maplibre_get_drawable_name) \
    X(maplibre_get_drawable_summary) \
    X(maplibre_destroy) \
    X(maplibre_shutdown_all) \
    X(maplibre_frame_begin) \
    X(maplibre_frame_end) \
    X(maplibre_request_label_extraction) \
    X(maplibre_frame_get_command_count) \
    X(maplibre_frame_get_commands) \
    X(maplibre_frame_get_command_stride) \
    X(maplibre_frame_get_clear_color) \
    X(maplibre_frame_get_metadata) \
    X(maplibre_frame_get_map_transform) \
    X(maplibre_frame_get_camera) \
    X(maplibre_get_label_static_count) \
    X(maplibre_get_label_static_records) \
    X(maplibre_get_label_static_stride) \
    X(maplibre_get_label_static_blob) \
    X(maplibre_get_label_static_blob_size) \
    X(maplibre_get_label_static_version) \
    X(maplibre_get_label_static_content_version) \
    X(maplibre_get_label_dynamic_count) \
    X(maplibre_get_label_dynamic_records) \
    X(maplibre_get_label_dynamic_stride) \
    X(maplibre_get_label_dynamic_blob) \
    X(maplibre_get_label_dynamic_blob_size) \
    X(maplibre_get_label_dynamic_version) \
    X(maplibre_get_label_count) \
    X(maplibre_get_labels) \
    X(maplibre_get_label_stride) \
    X(maplibre_get_label_blob) \
    X(maplibre_get_label_blob_size) \
    X(maplibre_reproject_labels) \
    X(maplibre_project_wrapped_coordinates) \
    X(maplibre_get_labels_version) \
    X(maplibre_style_last_error) \
    X(maplibre_style_set) \
    X(maplibre_style_get_json) \
    X(maplibre_style_get_layer_ids) \
    X(maplibre_style_get_source_ids) \
    X(maplibre_style_get_source_attributions) \
    X(maplibre_style_set_projection) \
    X(maplibre_style_set_layer_visibility) \
    X(maplibre_style_get_layer_visibility) \
    X(maplibre_style_set_filter) \
    X(maplibre_style_get_filter) \
    X(maplibre_style_add_layer) \
    X(maplibre_style_set_layer_properties) \
    X(maplibre_style_remove_layer) \
    X(maplibre_style_add_source) \
    X(maplibre_style_remove_source) \
    X(maplibre_style_set_geojson_bytes_async) \
    X(maplibre_style_set_geojson_async) \
    X(maplibre_style_query_rendered_features) \
    X(maplibre_style_query_source_features) \
    X(maplibre_style_query_cluster)

extern "C" {

#define DECLARE_FFI_SYMBOL(name) void name(void);
MAPLIBRE_FFI_SYMBOLS(DECLARE_FFI_SYMBOL)
#undef DECLARE_FFI_SYMBOL

}

namespace {

using FfiSymbol = void (*)(void);

__attribute__((used)) const FfiSymbol kRetainedFfiSymbols[] = {
#define RETAIN_FFI_SYMBOL(name) &name,
    MAPLIBRE_FFI_SYMBOLS(RETAIN_FFI_SYMBOL)
#undef RETAIN_FFI_SYMBOL
};

}  // namespace

extern "C" __attribute__((used, visibility("default")))
const void* maplibre_flutter_gpu_force_link(void) {
    return kRetainedFfiSymbols;
}
