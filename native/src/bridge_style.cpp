// Runtime style inspection, mutation, and feature queries exposed to Dart.
#include "bridge_session.hpp"

#include <mln/actor/scheduler.hpp>
#include <mln/renderer/query.hpp>
#include <mln/renderer/renderer.hpp>
#include <mln/style/conversion/filter.hpp>
#include <mln/style/conversion/geojson.hpp>
#include <mln/style/conversion/geojson_options.hpp>
#include <mln/style/conversion/json.hpp>
#include <mln/style/conversion/layer.hpp>
#include <mln/style/conversion/source.hpp>
#include <mln/style/conversion/stringify.hpp>
#include <mln/style/filter.hpp>
#include <mln/style/layer.hpp>
#include <mln/style/projection.hpp>
#include <mln/style/source.hpp>
#include <mln/style/sources/geojson_source.hpp>
#include <mln/style/style.hpp>
#include <mln/util/geojson.hpp>
#include <mln/util/identity.hpp>

#include <rapidjson/stringbuffer.h>
#include <rapidjson/writer.h>

#include <atomic>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <deque>
#include <exception>
#include <functional>
#include <map>
#include <memory>
#include <optional>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

namespace {

// MapLibre Native drops the attribution of GeoJSON sources, so the bridge
// keeps it for sources added at runtime. An entry applies only while the
// source it was created for remains alive.
struct GeoJSONAttribution {
    mapbox::base::WeakPtr<mln::style::Source> source;
    std::string html;
};

struct StyleSessionState {
    std::string result;
    char error[1024]{};
    // The owner holds the only strong reference. Workers can test expiry
    // without reading the session or dereferencing a source off its thread.
    struct Update {};
    std::map<std::string, std::shared_ptr<Update>> geoJSONUpdates;
    std::map<std::string, GeoJSONAttribution> geoJSONAttributions;
};

std::map<void*, StyleSessionState> g_styleSessions;
StyleSessionState& styleSession() {
    return g_styleSessions[bridge_currentSession()];
}

#define g_styleResult styleSession().result
#define g_styleError styleSession().error

void setStyleError(const char *operation, const std::string &message) noexcept {
    std::snprintf(g_styleError, sizeof(g_styleError), "%s: %s", operation, message.c_str());
}

void clearStyleError() noexcept { g_styleError[0] = '\0'; }

bool isFilterLayer(const mln::style::Layer &layer) noexcept {
    const auto *typeInfo = layer.getTypeInfo();
    const auto *type = typeInfo ? typeInfo->type : nullptr;
    return type && (std::strcmp(type, "circle") == 0 || std::strcmp(type, "fill-extrusion") == 0 ||
                    std::strcmp(type, "fill") == 0 || std::strcmp(type, "heatmap") == 0 ||
                    std::strcmp(type, "line") == 0 || std::strcmp(type, "symbol") == 0);
}

bool ensureStyleAvailable(const char *name, bool requireLoaded) noexcept {
    if (!g_map) {
        setStyleError(name, "map is not initialized");
        return false;
    }
    if (requireLoaded && !bridge_isStyleLoaded()) {
        setStyleError(name, "style is not fully loaded");
        return false;
    }
    return true;
}

template <typename Operation>
int runStyleOperation(const char *name, Operation &&operation, bool requireLoaded = true) noexcept {
    try {
        return bridge_runOnOwnerSync([&]() -> int {
            if (!ensureStyleAvailable(name, requireLoaded))
                return 0;
            if (!bridge_prepareSynchronousMutation()) {
                setStyleError(name, "frame snapshot is currently acquired");
                return 0;
            }
            if (!operation())
                return 0;
            bridge_refreshRepaintBudget();
            clearStyleError();
            return 1;
        });
    } catch (const std::exception &error) {
        setStyleError(name, error.what());
    } catch (...) {
        setStyleError(name, "unknown exception");
    }
    return 0;
}

template <typename Operation>
const char *readStyleValue(const char *name, Operation &&operation,
                           bool requireLoaded = true) noexcept {
    try {
        return bridge_runOnOwnerSync([&]() -> const char * {
            if (!ensureStyleAvailable(name, requireLoaded))
                return nullptr;
            g_styleResult = operation();
            clearStyleError();
            return g_styleResult.c_str();
        });
    } catch (const std::exception &error) {
        setStyleError(name, error.what());
    } catch (...) {
        setStyleError(name, "unknown exception");
    }
    return nullptr;
}

template <typename Values> std::string stringArrayJSON(const Values &values) {
    rapidjson::StringBuffer buffer;
    rapidjson::Writer<rapidjson::StringBuffer> writer(buffer);
    writer.StartArray();
    for (const auto *value : values) {
        const auto id = value->getID();
        writer.String(id.c_str(), static_cast<rapidjson::SizeType>(id.size()));
    }
    writer.EndArray();
    return {buffer.GetString(), buffer.GetSize()};
}

std::string sourceAttributionsJSON(const mln::style::Style &style,
                                   const std::map<std::string, GeoJSONAttribution> &geoJSON) {
    rapidjson::StringBuffer buffer;
    rapidjson::Writer<rapidjson::StringBuffer> writer(buffer);
    writer.StartArray();
    for (const auto *source : style.getSources()) {
        auto attribution = source->getAttribution();
        if (!attribution) {
            const auto entry = geoJSON.find(source->getID());
            if (entry != geoJSON.end() && entry->second.source.get() == source) {
                attribution = entry->second.html;
            }
        }
        if (attribution && !attribution->empty()) {
            writer.String(attribution->c_str(),
                          static_cast<rapidjson::SizeType>(attribution->size()));
        }
    }
    writer.EndArray();
    return {buffer.GetString(), buffer.GetSize()};
}

std::string filterJSON(const mln::style::Filter &filter) {
    rapidjson::StringBuffer buffer;
    rapidjson::Writer<rapidjson::StringBuffer> writer(buffer);
    mln::style::conversion::stringify(writer, filter.serialize());
    return {buffer.GetString(), buffer.GetSize()};
}

// Status values passed to a GeoJSON completion callback.
constexpr int kGeoJSONApplied = 1;
constexpr int kGeoJSONDiscarded = 0;
constexpr int kGeoJSONInvalid = -1;

using GeoJSONCompletionCallback = void (*)(int status);

// Reports one status exactly once, from any thread. Releasing the last
// reference without a status reports a discarded update, so work dropped by a
// scheduler or a destroyed session still completes the caller.
class GeoJSONCompletion {
public:
    explicit GeoJSONCompletion(GeoJSONCompletionCallback callback_) : callback(callback_) {}
    ~GeoJSONCompletion() { finish(kGeoJSONDiscarded); }
    GeoJSONCompletion(const GeoJSONCompletion &) = delete;
    GeoJSONCompletion &operator=(const GeoJSONCompletion &) = delete;

    void finish(int status) noexcept {
        if (!completed.exchange(true, std::memory_order_acq_rel)) callback(status);
    }

private:
    GeoJSONCompletionCallback callback;
    std::atomic<bool> completed{false};
};

// Runs a style mutation on the owner thread. While a frame borrows renderer
// storage, the mutation waits in the deferred queue and runs before the next
// render, after every mutation accepted earlier.
void applyStyleMutationOnOwner(std::function<void()> mutation) {
#if MLN_RENDER_BACKEND_COMMAND_EXPORT
    std::deque<std::function<void()>> earlierMutations;
    {
        std::lock_guard<std::mutex> lock(g_asyncFrame.mutex);
        discardUnacquiredFrameLocked();
        if (g_asyncFrame.acquired || g_asyncFrame.rendering || g_asyncFrame.syncFrameOpen) {
            g_mapIdle.store(false, std::memory_order_relaxed);
            g_renderDirty.store(true, std::memory_order_release);
            g_asyncFrame.renderDeferred = true;
            g_asyncFrame.deferredMutations.push_back(std::move(mutation));
            return;
        }
        earlierMutations.swap(g_asyncFrame.deferredMutations);
    }
    for (auto &earlier : earlierMutations) earlier();
#endif
    mutation();
}

// Parses an optional JSON array of strings. Null, empty input, and JSON null
// mean that no list was given.
std::optional<std::vector<std::string>> stringListFromJSON(const char *json, const char *name) {
    if (!json || json[0] == '\0') return std::nullopt;
    mln::JSDocument document;
    document.Parse<0>(json);
    if (document.HasParseError()) {
        throw std::invalid_argument(mln::formatJSONParseError(document));
    }
    if (document.IsNull()) return std::nullopt;
    if (!document.IsArray()) {
        throw std::invalid_argument(std::string(name) + " must be an array of strings");
    }
    std::vector<std::string> values;
    values.reserve(document.Size());
    for (const auto &value : document.GetArray()) {
        if (!value.IsString()) {
            throw std::invalid_argument(std::string(name) + " must be an array of strings");
        }
        values.emplace_back(value.GetString(), value.GetStringLength());
    }
    return values;
}

// Null, empty input, and JSON null mean that features are not filtered.
std::optional<mln::style::Filter> filterFromJSON(const char *json) {
    if (!json || json[0] == '\0' || std::strcmp(json, "null") == 0) return std::nullopt;
    mln::style::conversion::Error error;
    auto filter = mln::style::conversion::convertJSON<mln::style::Filter>(json, error);
    if (!filter) throw std::invalid_argument(error.message);
    return std::move(*filter);
}

std::string featureCollectionJSON(mln::FeatureCollection features) {
    return mln::style::conversion::stringifyGeoJSON(mln::GeoJSON{std::move(features)});
}

std::string featureCollectionJSON(const std::vector<mln::Feature> &features) {
    mln::FeatureCollection collection;
    collection.reserve(features.size());
    for (const auto &feature : features) collection.emplace_back(feature);
    return featureCollectionJSON(std::move(collection));
}

mln::Renderer &requireRenderer() {
    auto *renderer = g_frontend ? g_frontend->getRenderer() : nullptr;
    if (!renderer) throw std::runtime_error("renderer is unavailable");
    return *renderer;
}

mln::style::GeoJSONSource &requireGeoJSONSource(const char *source_id) {
    auto *source = g_map->getStyle().getSource(source_id);
    if (!source) throw std::invalid_argument(std::string("source not found: ") + source_id);
    auto *geoJSON = source->as<mln::style::GeoJSONSource>();
    if (!geoJSON) {
        throw std::invalid_argument(std::string("source is not a GeoJSON source: ") + source_id);
    }
    return *geoJSON;
}

} // namespace

void bridge_releaseStyleSession(void* session) {
    g_styleSessions.erase(session);
}

extern "C" {

MAPLIBRE_API const char *maplibre_style_last_error(void) {
    thread_local char result[sizeof(g_styleError)] = {};
    try {
        // Capture the caller's storage, since TLS resolves on the executing thread.
        char* destination = result;
        bridge_runOnOwnerSync([destination] {
            std::memcpy(destination, g_styleError, sizeof(g_styleError));
            destination[sizeof(g_styleError) - 1] = '\0';
        });
    } catch (...) {
        result[0] = '\0';
    }
    return result;
}

MAPLIBRE_API int maplibre_style_set(const char *style_value) {
    return runStyleOperation(
        "set style",
        [&] {
            if (!style_value)
                throw std::invalid_argument("style is null");
            const std::string styleValue(style_value);
            const auto firstContent = styleValue.find_first_not_of(" \t\r\n");
            if (firstContent == std::string::npos) {
                throw std::invalid_argument("style is empty");
            }
            styleSession().geoJSONUpdates.clear();
            bridge_markStyleLoading();
            if (styleValue[firstContent] == '{') {
                g_map->getStyle().loadJSON(styleValue);
            } else {
                g_map->getStyle().loadURL(styleValue);
            }
            return true;
        },
        false);
}

MAPLIBRE_API const char *maplibre_style_get_json(void) {
    return readStyleValue("get style", [] {
        const auto &map = static_cast<const mln::Map &>(*g_map);
        return map.getStyle().getJSON();
    });
}

MAPLIBRE_API const char *maplibre_style_get_layer_ids(void) {
    return readStyleValue("get layer ids", [] {
        const auto &map = static_cast<const mln::Map &>(*g_map);
        return stringArrayJSON(map.getStyle().getLayers());
    });
}

MAPLIBRE_API const char *maplibre_style_get_source_ids(void) {
    return readStyleValue("get source ids", [] {
        const auto &map = static_cast<const mln::Map &>(*g_map);
        return stringArrayJSON(map.getStyle().getSources());
    });
}

MAPLIBRE_API const char *maplibre_style_get_source_attributions(void) {
    return readStyleValue("get source attributions", [] {
        const auto &map = static_cast<const mln::Map &>(*g_map);
        return sourceAttributionsJSON(map.getStyle(), styleSession().geoJSONAttributions);
    });
}

MAPLIBRE_API int maplibre_style_set_projection(const char *name) {
    return runStyleOperation("set projection", [&] {
        if (!name) throw std::invalid_argument("projection name is null");
        const auto type = mln::projectionTypeFromName(name);
        if (!type) throw std::invalid_argument("unknown projection");
        auto projection = std::make_unique<mln::style::Projection>();
        projection->setType(mln::ProjectionDefinition(*type));
        g_map->getStyle().setProjection(std::move(projection));
        return true;
    });
}

MAPLIBRE_API int maplibre_style_set_layer_visibility(const char *layer_id, int visible) {
    return runStyleOperation("set layer visibility", [&] {
        if (!layer_id)
            throw std::invalid_argument("layer id is null");
        auto *layer = g_map->getStyle().getLayer(layer_id);
        if (!layer) {
            setStyleError("set layer visibility", std::string("layer not found: ") + layer_id);
            return false;
        }
        layer->setVisibility(visible ? mln::style::VisibilityType::Visible
                                     : mln::style::VisibilityType::None);
        return true;
    });
}

MAPLIBRE_API int maplibre_style_get_layer_visibility(const char *layer_id, int *out_visible) {
    constexpr const char *operation = "get layer visibility";
    try {
        return bridge_runOnOwnerSync([&]() -> int {
            if (!ensureStyleAvailable(operation, true))
                return -1;
            if (!layer_id || !out_visible) {
                throw std::invalid_argument("invalid argument");
            }
            const auto &map = static_cast<const mln::Map &>(*g_map);
            const auto *layer = map.getStyle().getLayer(layer_id);
            if (!layer) {
                clearStyleError();
                return 0;
            }
            *out_visible =
                layer->getVisibility() == mln::style::VisibilityType::Visible
                    ? 1
                    : 0;
            clearStyleError();
            return 1;
        });
    } catch (const std::exception &error) {
        setStyleError(operation, error.what());
    } catch (...) {
        setStyleError(operation, "unknown exception");
    }
    return -1;
}

MAPLIBRE_API int maplibre_style_set_filter(const char *layer_id, const char *filter_json) {
    return runStyleOperation("set filter", [&] {
        if (!layer_id || !filter_json) {
            throw std::invalid_argument("invalid argument");
        }
        auto *layer = g_map->getStyle().getLayer(layer_id);
        if (!layer) {
            setStyleError("set filter", std::string("layer not found: ") + layer_id);
            return false;
        }
        if (!isFilterLayer(*layer)) {
            setStyleError("set filter",
                          std::string("layer does not support filtering: ") + layer_id);
            return false;
        }

        if (std::strcmp(filter_json, "null") == 0) {
            layer->setFilter(mln::style::Filter{});
            return true;
        }

        mln::style::conversion::Error error;
        auto filter = mln::style::conversion::convertJSON<mln::style::Filter>(filter_json, error);
        if (!filter) {
            setStyleError("set filter", error.message);
            return false;
        }
        layer->setFilter(*filter);
        return true;
    });
}

MAPLIBRE_API const char *maplibre_style_get_filter(const char *layer_id) {
    return readStyleValue("get filter", [&] {
        if (!layer_id)
            throw std::invalid_argument("layer id is null");
        const auto &map = static_cast<const mln::Map &>(*g_map);
        const auto *layer = map.getStyle().getLayer(layer_id);
        if (!layer) {
            throw std::runtime_error(std::string("layer not found: ") + layer_id);
        }
        if (!isFilterLayer(*layer)) {
            throw std::runtime_error(std::string("layer does not support filtering: ") + layer_id);
        }
        return filterJSON(layer->getFilter());
    });
}

MAPLIBRE_API int maplibre_style_add_layer(const char *layer_json,
                                          const char *before_layer_id) {
    return runStyleOperation("add layer", [&] {
        if (!layer_json)
            throw std::invalid_argument("layer json is null");
        mln::style::conversion::Error error;
        auto layer = mln::style::conversion::convertJSON<std::unique_ptr<mln::style::Layer>>(
            layer_json, error);
        if (!layer) {
            setStyleError("add layer", error.message);
            return false;
        }
        std::optional<std::string> before;
        if (before_layer_id && before_layer_id[0] != '\0')
            before = before_layer_id;
        g_map->getStyle().addLayer(std::move(*layer), before);
        return true;
    });
}

MAPLIBRE_API int maplibre_style_set_layer_properties(
    const char *layer_id, const char *properties_json) {
    return runStyleOperation("set layer properties", [&] {
        if (!layer_id || !properties_json)
            throw std::invalid_argument("invalid argument");
        auto *layer = g_map->getStyle().getLayer(layer_id);
        if (!layer) {
            setStyleError("set layer properties",
                          std::string("layer not found: ") + layer_id);
            return false;
        }
        mln::JSDocument properties;
        properties.Parse<0>(properties_json);
        if (properties.HasParseError()) {
            setStyleError("set layer properties",
                          mln::formatJSONParseError(properties));
            return false;
        }
        mln::style::conversion::Convertible convertible(
            static_cast<const mln::JSValue *>(&properties));
        if (!isObject(convertible)) {
            setStyleError("set layer properties", "properties must be an object");
            return false;
        }
        auto propertyError = eachMember(
            convertible,
            [&](const std::string &name,
                const mln::style::conversion::Convertible &value) {
                return layer->setProperty(name, value);
            });
        if (propertyError) {
            setStyleError("set layer properties", propertyError->message);
            return false;
        }
        return true;
    });
}

MAPLIBRE_API int maplibre_style_add_source(const char *source_id, const char *source_json) {
    return runStyleOperation("add source", [&] {
        if (!source_id || !source_json)
            throw std::invalid_argument("invalid argument");
        if (g_map->getStyle().getSource(source_id)) {
            setStyleError("add source", std::string("source already exists: ") + source_id);
            return false;
        }
        mln::JSDocument document;
        document.Parse<0>(source_json);
        if (document.HasParseError()) {
            setStyleError("add source", mln::formatJSONParseError(document));
            return false;
        }
        mln::style::conversion::Error error;
        auto source = mln::style::conversion::convert<std::unique_ptr<mln::style::Source>>(
            document, error, std::string(source_id));
        if (!source) {
            setStyleError("add source", error.message);
            return false;
        }
        std::string attribution;
        if ((*source)->as<mln::style::GeoJSONSource>()) {
            // MapLibre Native replaces every option with its default when one
            // is invalid, which would silently disable clustering.
            mln::style::conversion::Error optionsError;
            if (!mln::style::conversion::convert<mln::style::GeoJSONOptions>(document,
                                                                            optionsError)) {
                setStyleError("add source", optionsError.message);
                return false;
            }
            const auto member = document.FindMember("attribution");
            if (member != document.MemberEnd() && !member->value.IsNull()) {
                if (!member->value.IsString()) {
                    setStyleError("add source", "GeoJSON source attribution must be a string");
                    return false;
                }
                attribution.assign(member->value.GetString(), member->value.GetStringLength());
            }
        }
        auto weakSource = (*source)->makeWeakPtr();
        g_map->getStyle().addSource(std::move(*source));
        auto &attributions = styleSession().geoJSONAttributions;
        std::erase_if(attributions, [](const auto &entry) { return !entry.second.source; });
        if (attribution.empty()) {
            attributions.erase(source_id);
        } else {
            attributions.insert_or_assign(source_id,
                                          GeoJSONAttribution{std::move(weakSource),
                                                             std::move(attribution)});
        }
        return true;
    });
}

MAPLIBRE_API int maplibre_style_remove_source(const char *source_id) {
    return runStyleOperation("remove source", [&] {
        if (!source_id)
            throw std::invalid_argument("source id is null");
        if (!g_map->getStyle().getSource(source_id)) {
            setStyleError("remove source", std::string("source not found: ") + source_id);
            return false;
        }
        // MapLibre keeps a source that a layer still references.
        if (!g_map->getStyle().removeSource(source_id)) {
            setStyleError("remove source", std::string("source is used by a layer: ") + source_id);
            return false;
        }
        styleSession().geoJSONUpdates.erase(source_id);
        styleSession().geoJSONAttributions.erase(source_id);
        return true;
    });
}

// Replaces GeoJSON data without parsing on the calling thread. A return value
// of one means that `callback` will run exactly once on an unspecified thread,
// with one when the data was applied, zero when a newer update, source
// removal, or session teardown discarded it, and minus one when the JSON is
// not valid GeoJSON. A return value of zero means that the request was
// rejected immediately and `callback` will not run.
MAPLIBRE_API int maplibre_style_set_geojson_bytes_async(
    const char *source_id, const char *geojson, size_t length, GeoJSONCompletionCallback callback) {
    if (!callback) {
        setStyleError("set GeoJSON", "callback is null");
        return 0;
    }
    return runStyleOperation("set GeoJSON", [&] {
        if (!source_id || !geojson)
            throw std::invalid_argument("invalid argument");
        auto &source = requireGeoJSONSource(source_id);
        const std::string sourceID(source_id);
        auto &latest = styleSession().geoJSONUpdates[sourceID];
        latest = std::make_shared<StyleSessionState::Update>();
        const std::weak_ptr<StyleSessionState::Update> pending = latest;
        mln::Immutable<mln::style::GeoJSONOptions> options =
            mln::makeMutable<mln::style::GeoJSONOptions>(source.getOptions());
        auto json = std::make_shared<std::string>(geojson, length);
        auto completion = std::make_shared<GeoJSONCompletion>(callback);
        auto weakSource = source.makeWeakPtr();
        void *session = bridge_currentSession();
        mln::Scheduler::GetBackground()->scheduleAndReplyValue(
            mln::util::SimpleIdentity::Empty,
            [json, options, pending]() -> std::shared_ptr<mln::style::GeoJSONData> {
                if (pending.expired() || json->find('\0') != std::string::npos) return nullptr;
                try {
                    // The worker owns a mutable copy. Parse strings in place and
                    // release the JSON tree before building the spatial index.
                    std::optional<mln::GeoJSON> parsed;
                    {
                        mln::JSDocument document;
                        document.ParseInsitu<rapidjson::kParseValidateEncodingFlag>(json->data());
                        if (document.HasParseError() || pending.expired()) return nullptr;
                        mln::style::conversion::Error error;
                        parsed = mln::style::conversion::convert<mln::GeoJSON>(document, error);
                    }
                    if (!parsed || pending.expired()) return nullptr;
                    return mln::style::GeoJSONData::create(
                        *parsed, mln::Scheduler::GetSequenced(), options);
                } catch (...) {
                    return nullptr;
                }
            },
            [session, pending, completion, weakSource](
                std::shared_ptr<mln::style::GeoJSONData> data) {
                // A live source proves that its map and session are still alive.
                if (auto guard = weakSource.lock(); !weakSource) return;
                BridgeSessionActivation activation(session);
                if (pending.expired()) return;
                if (!data) {
                    completion->finish(kGeoJSONInvalid);
                    return;
                }
                applyStyleMutationOnOwner([weakSource, data, completion, pending]() mutable {
                    if (pending.expired()) return;
                    if (auto guard = weakSource.lock(); weakSource) {
                        weakSource->as<mln::style::GeoJSONSource>()->setGeoJSONData(std::move(data));
                        bridge_refreshRepaintBudget();
                        completion->finish(kGeoJSONApplied);
                    }
                });
            });
        return true;
    });
}

MAPLIBRE_API int maplibre_style_set_geojson_async(
    const char *source_id, const char *geojson, GeoJSONCompletionCallback callback) {
    return maplibre_style_set_geojson_bytes_async(
        source_id, geojson, geojson ? std::strlen(geojson) : 0, callback);
}

// Returns a GeoJSON FeatureCollection of features rendered in the logical
// pixel box. Equal corners query a single point. The string remains valid
// until the next style call on this thread's session.
MAPLIBRE_API const char *maplibre_style_query_rendered_features(
    double left, double top, double right, double bottom, const char *layer_ids_json,
    const char *filter_json) {
    return readStyleValue(
        "query rendered features",
        [&] {
            mln::RenderedQueryOptions options(stringListFromJSON(layer_ids_json, "layer IDs"),
                                              filterFromJSON(filter_json));
            auto &renderer = requireRenderer();
            if (left == right && top == bottom) {
                return featureCollectionJSON(
                    renderer.queryRenderedFeatures(mln::ScreenCoordinate{left, top}, options));
            }
            return featureCollectionJSON(renderer.queryRenderedFeatures(
                mln::ScreenBox{{left, top}, {right, bottom}}, options));
        },
        false);
}

// Returns a GeoJSON FeatureCollection of loaded source features, including
// features outside the viewport and features hidden by layer filters.
MAPLIBRE_API const char *maplibre_style_query_source_features(
    const char *source_id, const char *source_layers_json, const char *filter_json) {
    return readStyleValue(
        "query source features",
        [&] {
            if (!source_id)
                throw std::invalid_argument("source id is null");
            if (!g_map->getStyle().getSource(source_id)) {
                throw std::invalid_argument(std::string("source not found: ") + source_id);
            }
            mln::SourceQueryOptions options(stringListFromJSON(source_layers_json, "source layers"),
                                            filterFromJSON(filter_json));
            return featureCollectionJSON(requireRenderer().querySourceFeatures(source_id, options));
        },
        false);
}

// Reads one cluster of a clustered GeoJSON source. `query` selects the
// expansion zoom (0), the direct children (1), or the leaves (2). `limit` and
// `offset` apply only to leaves. The result is a JSON number for the expansion
// zoom and a GeoJSON FeatureCollection otherwise.
MAPLIBRE_API const char *maplibre_style_query_cluster(
    const char *source_id, uint64_t cluster_id, int query, uint32_t limit, uint32_t offset) {
    return readStyleValue(
        "query cluster",
        [&]() -> std::string {
            if (!source_id)
                throw std::invalid_argument("source id is null");
            if (!requireGeoJSONSource(source_id).getOptions().cluster) {
                throw std::invalid_argument(std::string("source is not clustered: ") + source_id);
            }
            const char *field = query == 0   ? "expansion-zoom"
                                : query == 1 ? "children"
                                : query == 2 ? "leaves"
                                             : nullptr;
            if (!field) throw std::invalid_argument("unknown cluster query");
            mln::Feature feature;
            feature.properties["cluster_id"] = cluster_id;
            std::optional<std::map<std::string, mln::Value>> arguments;
            if (query == 2) {
                arguments = std::map<std::string, mln::Value>{
                    {"limit", static_cast<uint64_t>(limit)},
                    {"offset", static_cast<uint64_t>(offset)},
                };
            }
            auto &renderer = requireRenderer();
            if (query == 0) {
                // Supercluster derives the expansion zoom from the ID alone, so
                // reading the children first rejects unknown IDs.
                renderer.queryFeatureExtensions(source_id, feature, "supercluster", "children");
            }
            const auto result =
                renderer.queryFeatureExtensions(source_id, feature, "supercluster", field, arguments);
            if (result.is<mln::FeatureCollection>()) {
                return featureCollectionJSON(result.get<mln::FeatureCollection>());
            }
            const auto &value = result.get<mln::Value>();
            if (value.is<mln::NullValue>()) {
                // The renderer has not drawn the source since it was added.
                throw std::runtime_error(std::string("cluster data is not loaded: ") + source_id);
            }
            rapidjson::StringBuffer buffer;
            rapidjson::Writer<rapidjson::StringBuffer> writer(buffer);
            mln::style::conversion::stringify(writer, value);
            return {buffer.GetString(), buffer.GetSize()};
        },
        false);
}

MAPLIBRE_API int maplibre_style_remove_layer(const char *layer_id) {
    return runStyleOperation("remove layer", [&] {
        if (!layer_id)
            throw std::invalid_argument("layer id is null");
        if (!g_map->getStyle().getLayer(layer_id)) {
            setStyleError("remove layer", std::string("layer not found: ") + layer_id);
            return false;
        }
        g_map->getStyle().removeLayer(layer_id);
        return true;
    });
}

} // extern "C"
