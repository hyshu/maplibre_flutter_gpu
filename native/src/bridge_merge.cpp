// Batches compatible fill and background commands across tile boundaries.
#include "bridge_session.hpp"
#include "commands/merge_session.hpp"

#if MLN_RENDER_BACKEND_COMMAND_EXPORT
#include <algorithm>
#include <cstring>
#include <unordered_map>
#include <utility>

static uint64_t fnv(const void* d, size_t n) {
    uint64_t h = 14695981039346656037ULL;
    auto p = static_cast<const uint8_t*>(d);
    for (size_t i = 0; i < n; i++) { h ^= p[i]; h *= 1099511628211ULL; }
    return h;
}

void bridge_mergeCommands(mln::command_export::FrameData& fd) {
    using namespace mln::command_export;
    using namespace maplibre_bridge::commands;
    auto& storage = mergeSession();
    constexpr uint32_t depthFlags =
        DrawCommandFlags::DepthTest | DrawCommandFlags::DepthWrite;
    bridge_resetMergeStorage();

    auto& commands = fd.commands;
    if (commands.empty()) return;

    // Only shader families supported by Flutter GPU may reach publication.
    commands.erase(std::remove_if(commands.begin(), commands.end(), [](const DrawCommand& c) {
        return c.shaderType != ShaderType::Fill &&
               c.shaderType != ShaderType::FillOutline &&
               c.shaderType != ShaderType::FillOutlineTriangulated &&
               c.shaderType != ShaderType::Background &&
               c.shaderType != ShaderType::FillExtrusion &&
               c.shaderType != ShaderType::Line &&
               c.shaderType != ShaderType::LineSDF &&
               c.shaderType != ShaderType::LineGradient &&
               c.shaderType != ShaderType::LinePattern &&
               c.shaderType != ShaderType::Circle &&
               c.shaderType != ShaderType::Raster &&
               c.shaderType != ShaderType::ColorRelief &&
               c.shaderType != ShaderType::GlobeDepth &&
               c.shaderType != ShaderType::Sky &&
               c.shaderType != ShaderType::Atmosphere &&
               c.shaderType != ShaderType::ClippingMask &&
               c.shaderType != ShaderType::BackgroundPattern &&
               c.shaderType != ShaderType::Heatmap &&
               c.shaderType != ShaderType::HeatmapTexture &&
               c.shaderType != ShaderType::RenderTarget &&
               c.shaderType != ShaderType::HillshadePrepare &&
               c.shaderType != ShaderType::Hillshade;
    }), commands.end());

    if (commands.empty()) return;

    // Fill-extrusion keeps its native packed bytes but receives a deterministic
    // content identity. Only DD line vertices still use bridge-side expansion.
    assignPackedFillExtrusionBufferIds(commands);
    prepareLineGpuVertices(commands);
    // Tile batches and preprojected fills cannot represent a curved surface.
    if (std::any_of(commands.begin(), commands.end(), [](const DrawCommand& command) {
            return (command.flags & DrawCommandFlags::Globe) != 0 ||
                   command.shaderType == ShaderType::Sky || command.shaderType == ShaderType::Atmosphere ||
                   command.shaderType == ShaderType::GlobeDepth;
        })) return;
    if (g_tileBatchingEnabled.load(std::memory_order_relaxed)) batchTileCommands(fd);

    if (commands.size() <= 1) return;

    const bool hasOrderedStencil = std::any_of(commands.begin(), commands.end(), [&](const DrawCommand& command) {
        const CommandPayloadView view(fd.payload, command);
        const auto& data = view.get();
        return (data.stencil && data.stencil->mode != StencilModeType::Disabled) ||
               (data.renderTarget && data.renderTarget->id != 0);
    });
    if (hasOrderedStencil) return;

    std::stable_sort(commands.begin(), commands.end(),
        [](const DrawCommand& a, const DrawCommand& b) {
            if (a.layerIndex != b.layerIndex) return a.layerIndex < b.layerIndex;
            return a.subLayerIndex < b.subLayerIndex;
        });

    // Group constant fills and backgrounds by layer, sublayer, and paint.
    // Data-driven fill attributes must remain attached to their original
    // vertices, so those commands bypass this path. Depth-tested commands
    // also bypass it because this screen-space encoding preserves only x/y.
    // MapLibre's projected z/w carries the layer depth offset and varies with
    // position on pitched maps.
    // Pre-transform vertices to NDC, quantize to the signed 8192-step grid,
    // then store that grid coordinate directly as the GPU float2 input.
    // Merged commands (flags=1) are drawn with the FillMerged shader variant
    // because screen-space vertices are not tile-local.
    struct GK {
        uint32_t layer;
        int32_t subLayer;
        ShaderType s;
        uint64_t ph;
        bool operator==(const GK& o) const {
            return layer == o.layer && subLayer == o.subLayer && s == o.s && ph == o.ph;
        }
    };
    struct GKH {
        size_t operator()(const GK& k) const {
            return size_t(k.layer) * 2654435761u ^
                   std::hash<int32_t>()(k.subLayer) * 131u ^
                   size_t(k.s) * 31u ^
                   (std::hash<uint64_t>()(k.ph) * 37u);
        }
    };
    std::vector<DrawCommand> result;
    result.reserve(commands.size());

    auto expandVertices = [&](const DrawCommand& cmd, std::vector<MergedVertex>& verts) {
        const CommandPayloadView view(fd.payload, cmd);
        const float* mat = reinterpret_cast<const float*>(view.get().drawableUBO.data());
        const auto* src = static_cast<const uint8_t*>(cmd.vertexData);
        const uint32_t stride = cmd.vertexStride;
        for (uint32_t i = 0; i < cmd.vertexCount; i++) {
            uint32_t packed = *reinterpret_cast<const uint32_t*>(src + i * stride);
            float fx = static_cast<float>(static_cast<int16_t>(packed & 0xFFFF));
            float fy = static_cast<float>(static_cast<int16_t>(packed >> 16));
            float cx = mat[0]*fx + mat[4]*fy + mat[12];
            float cy = mat[1]*fx + mat[5]*fy + mat[13];
            float cw = mat[3]*fx + mat[7]*fy + mat[15];
            if (cw != 0.0f) { cx /= cw; cy /= cw; }
            int16_t ox = static_cast<int16_t>(std::clamp(cx * 8192.0f + (cx >= 0 ? 0.5f : -0.5f), -32767.0f, 32767.0f));
            int16_t oy = static_cast<int16_t>(std::clamp(cy * 8192.0f + (cy >= 0 ? 0.5f : -0.5f), -32767.0f, 32767.0f));
            verts.push_back({
                static_cast<float>(ox),
                static_cast<float>(oy),
            });
        }
    };

    std::unordered_map<GK, std::vector<size_t>, GKH> groups;
    for (size_t ci = 0; ci < commands.size(); ci++) {
        auto& cmd = commands[ci];
        if (cmd.shaderType == ShaderType::Fill) {
            if ((cmd.flags & DrawCommandFlags::FillDataDrivenMask) != 0) continue;
        } else if (cmd.shaderType != ShaderType::Background) {
            continue;
        }
        if ((cmd.flags & depthFlags) != 0) continue;
        const CommandPayloadView view(fd.payload, cmd);
        const auto& data = view.get();
        if (!view.valid() || data.drawableUBO.size() < 64 || data.drawableUBO.size() > 80) continue;
        if (data.stencil && data.stencil->mode != StencilModeType::Disabled) continue;
        const auto pn = data.propsUBO.size();
        uint64_t ph = fnv(data.propsUBO.data(), pn) ^ (static_cast<uint64_t>(pn) << 56);
        GK key{
            cmd.layerIndex,
            cmd.subLayerIndex,
            cmd.shaderType,
            ph,
        };
        auto it = groups.find(key);
        if (it != groups.end()) {
            const auto& first = commands[it->second[0]];
            const CommandPayloadView firstView(fd.payload, first);
            const auto firstProps = firstView.get().propsUBO;
            if (firstProps.size() == pn &&
                (pn == 0 || std::memcmp(firstProps.data(), data.propsUBO.data(), pn) == 0)) {
                it->second.push_back(ci);
                continue;
            }
        }
        groups[key] = {ci};
    }

    std::vector<bool> consumed(commands.size(), false);
    struct SubBatch { size_t vi, ii; uint32_t vCount; };
    std::unordered_map<size_t, std::vector<SubBatch>> mergedBatches;

    auto setupMergedMatrix = [&](DrawCommand& cmd) {
        const CommandPayloadView view(fd.payload, cmd);
        auto data = view.get();
        alignas(float) std::array<uint8_t, 80> drawable{};
        std::memcpy(drawable.data(), data.drawableUBO.data(), data.drawableUBO.size());
        std::memset(drawable.data(), 0, 64);
        auto* m = reinterpret_cast<float*>(drawable.data());
        m[0] = 1.0f/8192.0f; m[5] = 1.0f/8192.0f; m[10] = 1.0f;
        m[15] = 1.0f;
        data.drawableUBO = {drawable.data(), data.drawableUBO.size()};
        fd.setPayload(cmd, data);
    };

    for (auto& [key, idxs] : groups) {
        if (idxs.size() <= 1) continue;
        for (size_t i = 1; i < idxs.size(); i++) consumed[idxs[i]] = true;

        auto& subs = mergedBatches[idxs[0]];
        size_t vi = storage.vertices.size();
        size_t ii = storage.indices.size();
        storage.vertices.emplace_back();
        storage.indices.emplace_back();
        uint32_t bv = 0;

        for (size_t ci : idxs) {
            auto& cmd = commands[ci];
            if (bv + cmd.vertexCount > 65535) {
                subs.push_back({vi, ii, bv});
                vi = storage.vertices.size();
                ii = storage.indices.size();
                storage.vertices.emplace_back();
                storage.indices.emplace_back();
                bv = 0;
            }
            expandVertices(cmd, storage.vertices[vi]);
            auto& vb = storage.vertices[vi];
            auto& ib = storage.indices[ii];
            uint32_t base = bv;
            for (uint32_t i = 0; i + 2 < cmd.indexCount; i += 3) {
                uint32_t i0 = cmd.indexData[i] + base;
                uint32_t i1 = cmd.indexData[i+1] + base;
                uint32_t i2 = cmd.indexData[i+2] + base;
                if (vb[i0] == vb[i1] || vb[i1] == vb[i2] || vb[i0] == vb[i2])
                    continue;
                ib.push_back(static_cast<uint16_t>(i0));
                ib.push_back(static_cast<uint16_t>(i1));
                ib.push_back(static_cast<uint16_t>(i2));
            }
            bv += cmd.vertexCount;
        }
        if (bv > 0) subs.push_back({vi, ii, bv});
    }

    for (size_t ci = 0; ci < commands.size(); ci++) {
        if (consumed[ci]) continue;
        auto mIt = mergedBatches.find(ci);
        if (mIt != mergedBatches.end()) {
            for (auto& sb : mIt->second) {
                DrawCommand merged = commands[ci];
                merged.vertexData = storage.vertices[sb.vi].data();
                merged.vertexCount = sb.vCount;
                merged.vertexStride = sizeof(MergedVertex);
                merged.indexData = storage.indices[sb.ii].data();
                merged.indexCount = static_cast<uint32_t>(storage.indices[sb.ii].size());
                merged.flags = DrawCommandFlags::CrossTileMerged;
                setupMergedMatrix(merged);
                result.push_back(merged);
            }
        } else {
            result.push_back(commands[ci]);
        }
    }

    commands = std::move(result);
    if (!mergedBatches.empty()) fd.compactPayload();
}

extern "C" {
// Dart enables batching only when its renderer can draw batched commands.
MAPLIBRE_API void maplibre_set_tile_batching(int enabled) {
    g_tileBatchingEnabled.store(enabled != 0, std::memory_order_relaxed);
}
} // extern "C"
#endif // MLN_RENDER_BACKEND_COMMAND_EXPORT
