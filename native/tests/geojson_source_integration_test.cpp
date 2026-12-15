#include "bridge_state.hpp"
#include "command_frame_test_support.hpp"
#include "labels/label_export.hpp"

#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <string>
#include <thread>

extern "C" {
void* maplibre_session_create();
void maplibre_session_select(void*);
void maplibre_session_release(void*);
int maplibre_init(int, int, float, const char*);
int maplibre_is_style_loaded();
const char* maplibre_style_last_error();
const char* maplibre_style_get_source_attributions();
int maplibre_style_add_source(const char*, const char*);
int maplibre_style_remove_source(const char*);
int maplibre_style_add_layer(const char*, const char*);
int maplibre_style_remove_layer(const char*);
int maplibre_style_set_geojson_bytes_async(const char*, const char*, size_t, void (*)(int));
int maplibre_style_set_geojson_async(const char*, const char*, void (*)(int));
const char* maplibre_style_query_rendered_features(double, double, double, double, const char*, const char*);
const char* maplibre_style_query_source_features(const char*, const char*, const char*);
const char* maplibre_style_query_cluster(const char*, uint64_t, int, uint32_t, uint32_t);
void maplibre_set_camera_full(double, double, double, double, double);
void maplibre_frame_begin();
void maplibre_frame_end();
int maplibre_render_frame();
int maplibre_frame_get_command_count();
const void* maplibre_frame_get_commands();
int maplibre_get_label_static_count();
const void* maplibre_get_label_static_records();
int maplibre_get_label_static_stride();
const void* maplibre_get_label_static_blob();
void maplibre_destroy();
void maplibre_shutdown_all();
}

using namespace mln::command_export;
using maplibre_bridge::labels::kFeatureIdNumeric;
using maplibre_bridge::labels::LabelStaticExport;

namespace {

constexpr int kPending = 2;
std::atomic<int> g_first{kPending};
std::atomic<int> g_second{kPending};

void render() {
    maplibre_frame_begin();
    MAPLIBRE_TEST_CHECK(maplibre_render_frame() == 0);
    maplibre_frame_end();
}

template <typename Ready>
bool renderUntil(Ready ready) {
    for (int attempt = 0; attempt < 400; ++attempt) {
        render();
        if (ready()) return true;
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    return false;
}

int awaitStatus(std::atomic<int>& status) {
    MAPLIBRE_TEST_CHECK(renderUntil([&] { return status.load() != kPending; }));
    return status.exchange(kPending);
}

int circleCount() {
    int circles = 0;
    const auto* commands = static_cast<const DrawCommand*>(maplibre_frame_get_commands());
    for (int i = 0; i < maplibre_frame_get_command_count(); ++i) {
        if (commands[i].shaderType == ShaderType::Circle) circles += commands[i].indexCount / 6;
    }
    return circles;
}

int featureCount(const std::string& json) {
    int count = 0;
    for (auto at = json.find("\"type\":\"Feature\""); at != std::string::npos;
         at = json.find("\"type\":\"Feature\"", at + 1)) {
        ++count;
    }
    return count;
}

// Thirty points within a few hundred meters and one distant point.
std::string points(int clustered) {
    std::string features;
    for (int i = 0; i < clustered; ++i) {
        features += "{\"type\":\"Feature\",\"properties\":{\"value\":1},\"geometry\":{\"type\":\"Point\","
                    "\"coordinates\":[" + std::to_string(20.0 + (i % 6) * 0.001) + "," +
                    std::to_string(20.0 + (i / 6) * 0.001) + "]}},";
    }
    features += "{\"type\":\"Feature\",\"id\":\"lonely\",\"properties\":{\"value\":1},"
                "\"geometry\":{\"type\":\"Point\",\"coordinates\":[30,30]}}";
    return "{\"type\":\"FeatureCollection\",\"features\":[" + features + "]}";
}

} // namespace

int main() {
    const auto glyphs = "file://" + std::filesystem::current_path().string() +
                        "/e2e/visual/shared/assets/resources/glyphs/{fontstack}/{range}.pbf";
    const auto style = R"({"version":8,"glyphs":")" + glyphs +
                       R"(","transition":{"duration":0,"delay":0},"sources":{},"layers":[]})";
    auto* session = maplibre_session_create();
    MAPLIBRE_TEST_CHECK(session);
    maplibre_session_select(session);
    MAPLIBRE_TEST_CHECK(maplibre_init(512, 512, 1, style.c_str()) == 0);
    maplibre_set_camera_full(25, 25, 3, 0, 0);
    MAPLIBRE_TEST_CHECK(renderUntil([] { return maplibre_is_style_loaded() != 0; }));

    const char* source = R"({"type":"geojson","cluster":true,"clusterRadius":50,"clusterMaxZoom":14,
        "clusterProperties":{"sum":["+",["get","value"]]},"attribution":"<b>Points</b>",
        "data":{"type":"FeatureCollection","features":[]}})";
    MAPLIBRE_TEST_CHECK(maplibre_style_add_source("points", source) == 1);
    MAPLIBRE_TEST_CHECK(maplibre_style_add_source("points", source) == 0);
    MAPLIBRE_TEST_CHECK(std::strstr(maplibre_style_last_error(), "source already exists"));
    MAPLIBRE_TEST_CHECK(std::string(maplibre_style_get_source_attributions()) ==
                        R"(["<b>Points</b>"])");

    // Invalid GeoJSON options reject the source instead of disabling clustering.
    MAPLIBRE_TEST_CHECK(maplibre_style_add_source("invalid", R"({"type":"geojson","cluster":true,
        "clusterProperties":{"sum":["bogus",["get","value"]]},
        "data":{"type":"FeatureCollection","features":[]}})") == 0);
    MAPLIBRE_TEST_CHECK(std::strstr(maplibre_style_last_error(), "clusterProperties"));
    MAPLIBRE_TEST_CHECK(maplibre_style_add_source("invalid", R"({"type":"geojson","attribution":1,
        "data":{"type":"FeatureCollection","features":[]}})") == 0);
    MAPLIBRE_TEST_CHECK(std::strstr(maplibre_style_last_error(), "attribution must be a string"));
    MAPLIBRE_TEST_CHECK(maplibre_style_remove_source("invalid") == 0);
    MAPLIBRE_TEST_CHECK(std::strstr(maplibre_style_last_error(), "source not found"));
    MAPLIBRE_TEST_CHECK(maplibre_style_add_source("unattributed", R"({"type":"geojson","attribution":null,
        "data":{"type":"FeatureCollection","features":[]}})") == 1);
    MAPLIBRE_TEST_CHECK(std::string(maplibre_style_get_source_attributions()) ==
                        R"(["<b>Points</b>"])");
    MAPLIBRE_TEST_CHECK(maplibre_style_remove_source("unattributed") == 1);
    MAPLIBRE_TEST_CHECK(maplibre_style_add_layer(
                            R"({"id":"clusters","type":"circle","source":"points","filter":["has","point_count"]})",
                            nullptr) == 1);
    MAPLIBRE_TEST_CHECK(
        maplibre_style_add_layer(
            R"({"id":"singles","type":"circle","source":"points","filter":["!",["has","point_count"]]})",
            nullptr) == 1);
    MAPLIBRE_TEST_CHECK(maplibre_style_add_layer(
                            R"({"id":"count","type":"symbol","source":"points","filter":["has","point_count"],
                                "layout":{"text-field":["get","point_count_abbreviated"],"text-font":["NotoCJK"]}})",
                            nullptr) == 1);

    const auto data = points(30);
    const auto padded = data + "trailing bytes";
    MAPLIBRE_TEST_CHECK(maplibre_style_set_geojson_bytes_async(
                            "points", padded.data(), data.size(), [](int status) { g_first.store(status); }) == 1);
    MAPLIBRE_TEST_CHECK(awaitStatus(g_first) == 1);
    MAPLIBRE_TEST_CHECK(renderUntil([] { return circleCount() == 2 && maplibre_get_label_static_count() == 1; }));

    const std::string clusters =
        maplibre_style_query_rendered_features(0, 0, 512, 512, R"(["clusters"])", nullptr);
    MAPLIBRE_TEST_CHECK(featureCount(clusters) == 1);
    MAPLIBRE_TEST_CHECK(clusters.find("\"point_count\":30") != std::string::npos);
    MAPLIBRE_TEST_CHECK(clusters.find("\"sum\":30") != std::string::npos);
    const auto idAt = clusters.find("\"cluster_id\":");
    MAPLIBRE_TEST_CHECK(idAt != std::string::npos);
    const auto clusterId = std::stoull(clusters.substr(idAt + 13));
    const std::string empty = maplibre_style_query_rendered_features(256, 256, 256, 256, nullptr, nullptr);
    MAPLIBRE_TEST_CHECK(featureCount(empty) == 0);
    const std::string singles =
        maplibre_style_query_source_features("points", nullptr, R"(["!",["has","point_count"]])");
    MAPLIBRE_TEST_CHECK(featureCount(singles) == 1 && singles.find("\"lonely\"") != std::string::npos);
    MAPLIBRE_TEST_CHECK(maplibre_style_query_rendered_features(0, 0, 1, 1, nullptr, "[\"bogus\"]") == nullptr);

    const std::string zoom = maplibre_style_query_cluster("points", clusterId, 0, 0, 0);
    MAPLIBRE_TEST_CHECK(std::stoi(zoom) > 3);
    MAPLIBRE_TEST_CHECK(featureCount(maplibre_style_query_cluster("points", clusterId, 1, 0, 0)) > 0);
    MAPLIBRE_TEST_CHECK(featureCount(maplibre_style_query_cluster("points", clusterId, 2, 3, 1)) == 3);
    MAPLIBRE_TEST_CHECK(maplibre_style_query_cluster("points", 999999, 0, 0, 0) == nullptr);
    MAPLIBRE_TEST_CHECK(std::strstr(maplibre_style_last_error(), "query cluster"));

    // Cluster labels carry the numeric cluster ID.
    MAPLIBRE_TEST_CHECK(maplibre_get_label_static_stride() == sizeof(LabelStaticExport));
    LabelStaticExport label;
    std::memcpy(&label, maplibre_get_label_static_records(), sizeof(label));
    const auto* blob = static_cast<const char*>(maplibre_get_label_static_blob());
    MAPLIBRE_TEST_CHECK((label.styleFlags & kFeatureIdNumeric) != 0);
    MAPLIBRE_TEST_CHECK(std::string(blob + label.featureIdOffset, label.featureIdLength) ==
                        std::to_string(clusterId));

    const auto embeddedNull = data + '\0' + data;
    MAPLIBRE_TEST_CHECK(maplibre_style_set_geojson_bytes_async(
                            "points", embeddedNull.data(), embeddedNull.size(),
                            [](int status) { g_first.store(status); }) == 1);
    MAPLIBRE_TEST_CHECK(awaitStatus(g_first) == -1);

    auto malformed = data;
    malformed[malformed.find("lonely")] = static_cast<char>(0xff);
    MAPLIBRE_TEST_CHECK(maplibre_style_set_geojson_bytes_async(
                            "points", malformed.data(), malformed.size(),
                            [](int status) { g_first.store(status); }) == 1);
    MAPLIBRE_TEST_CHECK(awaitStatus(g_first) == -1);

    const auto smaller = points(12);
    for (const char* superseded : {data.c_str(), R"({"type":"Nope"})"}) {
        // Accept both updates before the owner can receive either parse result.
        bridge_runOnOwnerSync([&] {
            MAPLIBRE_TEST_CHECK(maplibre_style_set_geojson_async(
                                    "points", superseded, [](int status) { g_first.store(status); }) == 1);
            MAPLIBRE_TEST_CHECK(maplibre_style_set_geojson_async(
                                    "points", smaller.c_str(), [](int status) { g_second.store(status); }) == 1);
        });
        MAPLIBRE_TEST_CHECK(awaitStatus(g_second) == 1);
        MAPLIBRE_TEST_CHECK(awaitStatus(g_first) == 0);
    }
    MAPLIBRE_TEST_CHECK(renderUntil([] {
        const char* features = maplibre_style_query_rendered_features(0, 0, 512, 512, R"(["clusters"])", nullptr);
        return features && std::strstr(features, R"("point_count":12)");
    }));

    MAPLIBRE_TEST_CHECK(maplibre_style_set_geojson_async(
                            "points", R"({"type":"Nope"})", [](int status) { g_first.store(status); }) == 1);
    MAPLIBRE_TEST_CHECK(awaitStatus(g_first) == -1);
    MAPLIBRE_TEST_CHECK(maplibre_style_set_geojson_async(
                            "missing", data.c_str(), [](int status) { g_first.store(status); }) == 0);
    MAPLIBRE_TEST_CHECK(std::strstr(maplibre_style_last_error(), "source not found"));

    MAPLIBRE_TEST_CHECK(maplibre_style_remove_source("points") == 0);
    MAPLIBRE_TEST_CHECK(std::strstr(maplibre_style_last_error(), "used by a layer"));
    for (const char* layer : {"count", "singles", "clusters"}) {
        MAPLIBRE_TEST_CHECK(maplibre_style_remove_layer(layer) == 1);
    }
    MAPLIBRE_TEST_CHECK(maplibre_style_remove_source("points") == 1);
    MAPLIBRE_TEST_CHECK(std::string(maplibre_style_get_source_attributions()) == "[]");
    MAPLIBRE_TEST_CHECK(renderUntil([] { return circleCount() == 0; }));

    // Teardown completes an update that is still parsing.
    MAPLIBRE_TEST_CHECK(maplibre_style_add_source("late", source) == 1);
    const auto large = points(20000);
    MAPLIBRE_TEST_CHECK(maplibre_style_set_geojson_async(
                            "late", large.c_str(), [](int status) { g_first.store(status); }) == 1);
    maplibre_destroy();
    maplibre_session_release(session);
    for (int attempt = 0; attempt < 500 && g_first.load() == kPending; ++attempt) {
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    MAPLIBRE_TEST_CHECK(g_first.load() != kPending);
    maplibre_shutdown_all();
    std::puts("GeoJSON sources, attribution, clusters, feature queries, and label feature IDs passed");
}
