// The Flutter map uses continuous mode. In static mode neighboring tiles can
// both draw the same translucent point at a tile boundary.
#include <mln/gfx/backend_scope.hpp>
#include <mln/gfx/headless_frontend.hpp>
#include <mln/map/bound_options.hpp>
#include <mln/map/map.hpp>
#include <mln/map/map_options.hpp>
#include <mln/style/style.hpp>
#include <mln/util/image.hpp>
#include <mln/util/run_loop.hpp>

#include <chrono>
#include <fstream>
#include <iostream>
#include <iterator>
#include <thread>

namespace {

struct IdleObserver final : mln::MapObserver {
    bool idle = false;
    void onDidBecomeIdle() override { idle = true; }
};

} // namespace

int main(int argc, char** argv) {
    if (argc != 8) {
        std::cerr << "Expected output path, longitude, latitude, zoom, bearing, pitch and pixel ratio\n";
        return 2;
    }
    try {
        using namespace std::chrono_literals;
        const std::string style{std::istreambuf_iterator<char>(std::cin), std::istreambuf_iterator<char>()};
        mln::util::RunLoop loop;
        IdleObserver observer;
        const float ratio = std::stof(argv[7]);
        mln::HeadlessFrontend frontend({512, 512}, ratio);
        mln::Map map(frontend,
                     observer,
                     mln::MapOptions()
                         .withMapMode(mln::MapMode::Continuous)
                         .withSize(frontend.getSize())
                         .withPixelRatio(ratio),
                     mln::ResourceOptions().withCachePath(":memory:"));
        map.setBounds(mln::BoundOptions().withMaxPitch(85));
        map.getStyle().loadJSON(style);
        map.jumpTo(mln::CameraOptions()
                       .withCenter(mln::LatLng{std::stod(argv[3]), std::stod(argv[2])})
                       .withZoom(std::stod(argv[4]))
                       .withBearing(std::stod(argv[5]))
                       .withPitch(std::stod(argv[6])));
        const auto deadline = std::chrono::steady_clock::now() + 15s;
        while (!observer.idle || !map.isFullyLoaded()) {
            if (std::chrono::steady_clock::now() >= deadline) {
                std::cerr << "Map did not become idle\n";
                return 1;
            }
            frontend.renderOnce(map);
            std::this_thread::sleep_for(2ms);
        }
        mln::gfx::BackendScope scope{*frontend.getBackend()};
        std::ofstream out(argv[1], std::ios::binary);
        out << mln::encodePNG(frontend.readStillImage());
        out.close();
        return out ? 0 : 1;
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
