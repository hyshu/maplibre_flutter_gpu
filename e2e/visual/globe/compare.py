#!/usr/bin/env python3
"""Compare Flutter GPU on macOS with a separate Metal build of MapLibre Native."""

import argparse
import json
import re
import shutil
import subprocess
from html import escape
from pathlib import Path
from urllib.parse import unquote, urlparse

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
APP = HERE.parent / "gpu_app"
FONT = Path("/System/Library/Fonts/Supplemental/Arial.ttf")
EXCLUDED = {"debug-tile-borders", "map-mode-tile"}


def scenes(root, extras):
    projection = root / "render-tests/projection/globe"
    for path in sorted(projection.rglob("style.json")):
        name = path.parent.relative_to(projection).as_posix()
        if name in EXCLUDED:
            continue
        extra = name.startswith(("sky", "atmosphere/", "fill-seams/unbuffered"))
        if not extras or extra:
            yield name.replace("/", "-"), path
    if extras:
        for path in sorted((root / "render-tests/sky").glob("atmosphere-*/style.json")):
            yield "sky-" + path.parent.name, path


def prepare_sprite(style, output, ratio):
    """Make the same local sprite available to both pixel ratio selectors."""
    url = style.get("sprite")
    if ratio == 1 or not isinstance(url, str) or not url.startswith("file://"):
        return
    base = Path(unquote(urlparse(url).path))
    if all(Path(f"{base}@2x.{ext}").is_file() for ext in ("png", "json")):
        return
    # The default fixture only provides a 1x atlas. Preserve its pixelRatio
    # metadata and serve the original bytes for both resource names.
    target = output / "sprites" / base.name
    target.parent.mkdir(exist_ok=True)
    for ext in ("png", "json"):
        for suffix in ("", "@2x"):
            shutil.copyfile(f"{base}.{ext}", f"{target}{suffix}.{ext}")
    style["sprite"] = target.as_uri()


def prepare(source, build, output, extras, ratio):
    root = source / "metrics/integration"
    renderer = build / "globe-reference"
    if not renderer.is_file():
        raise FileNotFoundError(f"Build globe-reference in {build} first")
    cache = (build / "CMakeCache.txt").read_text().splitlines()
    home = next(line.split("=", 1)[1] for line in cache if line.startswith("CMAKE_HOME_DIRECTORY:"))
    if Path(home).resolve() != source:
        raise ValueError(f"The Metal reference was configured from {home}, expected {source}")
    revision = subprocess.check_output(
        ["git", "-C", source, "rev-parse", "HEAD"], text=True
    ).strip()
    cases = {}
    for name, path in scenes(root, extras):
        if name in cases:
            raise ValueError(f"Duplicate scene {name}")
        style = json.loads(path.read_text().replace("local://", root.as_uri() + "/"))
        prepare_sprite(style, output, ratio)
        symbols = [layer for layer in style["layers"] if layer["type"] == "symbol"]
        if symbols:
            # Use the same local typeface for native placement and Flutter text.
            if not FONT.is_file():
                raise FileNotFoundError(FONT)
            style.pop("glyphs", None)
            style["font-faces"] = {
                "Arial": [{"url": FONT.as_uri(), "unicode-range": ["U+0000-FFFF"]}]
            }
            for layer in symbols:
                layer.setdefault("layout", {})["text-font"] = ["Arial"]
        camera = [
            *style.get("center", [0, 0]),
            style.get("zoom", 0),
            style.get("bearing", 0),
            style.get("pitch", 0),
        ]
        data = json.dumps(style)
        (output / "scenes" / f"{name}.json").write_text(data)
        print(f"Metal {name}", flush=True)
        result = subprocess.run(
            [renderer, output / "native" / f"{name}.png", *map(str, camera), str(ratio)],
            input=data,
            text=True,
            stderr=subprocess.PIPE,
            timeout=30,
        )
        if result.returncode or "[ERROR]" in result.stderr:
            raise RuntimeError(f"Native reference failed for {name}\n{result.stderr}")
        if result.stderr:
            print(result.stderr, end="")
        cases[name] = {"symbols": bool(symbols), "camera": camera}
    if not cases:
        raise ValueError(f"No matching fixtures found in {root}")
    (output / "fixtures.json").write_text(
        json.dumps({"revision": revision, "pixelRatio": ratio, "cases": cases}, indent=2) + "\n"
    )


def framework_id(path):
    binary = path / "MapLibreBridge.framework/Versions/A/MapLibreBridge"
    text = subprocess.check_output(["xcrun", "otool", "-l", binary], text=True)
    ids = set(re.findall(r"uuid ([A-Fa-f0-9-]+)", text))
    if not ids:
        raise ValueError(f"Missing Mach-O UUID in {binary}")
    return ids


def capture(output):
    fixtures = json.loads((output / "fixtures.json").read_text())
    ratio = fixtures.get("pixelRatio", 1)
    available = {p.stem for p in (output / "scenes").glob("*.json")}
    if available != set(fixtures["cases"]):
        raise ValueError("Stale styles found. Use a separate output directory for each suite.")
    with (output / "flutter.log").open("w") as log:
        result = subprocess.run(
            [
                "flutter",
                "test",
                "--no-pub",
                "integration_test/globe_test.dart",
                "-d",
                "macos",
                f"--dart-define=GLOBE_OUTPUT={output}",
                f"--dart-define=GLOBE_DPR={ratio}",
                "-r",
                "expanded",
            ],
            cwd=APP,
            stdout=log,
            stderr=subprocess.STDOUT,
            text=True,
        )
    log = (output / "flutter.log").read_text()
    if result.returncode or re.search(r"Exception:|\[GpuRenderer\].*(?:error|failed)", log, re.I):
        raise RuntimeError(f"Flutter capture failed. See {output / 'flutter.log'}")
    embedded = APP / "build/macos/Build/Products/Debug/visual_e2e_gpu.app/Contents/Frameworks"
    package = APP.parents[2] / "darwin/maplibre_flutter_gpu/Frameworks"
    if not framework_id(embedded) <= framework_id(
        package / "MapLibreBridge.xcframework/macos-arm64_x86_64"
    ):
        raise RuntimeError("The app contains a stale bridge. Clean the macOS app build and retry.")
    recorded = set(re.findall(r"^GLOBE (\S+) camera=", log, re.M))
    if recorded != available:
        raise ValueError(f"Incomplete captures for {recorded ^ available}")


def read_pixels(path, size):
    with Image.open(path) as image:
        if image.size != (size, size):
            raise ValueError(f"Unexpected image size in {path}")
        pixels = np.array(image.convert("RGBA"), dtype=np.float32)
    pixels[:, :, :3] *= pixels[:, :, 3:] / 255
    return pixels


def compare(output):
    fixtures = json.loads((output / "fixtures.json").read_text())
    ratio = fixtures.get("pixelRatio", 1)
    size = 512 * ratio
    rows = []
    for name, details in fixtures["cases"].items():
        ref, gpu = [
            read_pixels(output / folder / f"{name}.png", size) for folder in ("native", "gpu")
        ]
        if ref[:, :, 3].any() and not gpu[:, :, 3].any():
            raise ValueError(f"Empty Flutter image for {name}")
        delta = np.abs(ref - gpu)
        peak = delta.max(axis=2)
        Image.fromarray(np.uint8(np.rint(peak))).save(output / "diff" / f"{name}.png")
        rows.append(
            {
                "name": name,
                **details,
                "mean": float(delta.mean()),
                "max": float(peak.max()),
                "over16": int((peak > 16).sum()),
                "different": int((peak > 0).sum()),
            }
        )
    rows.sort(key=lambda row: row["over16"], reverse=True)
    summary = []
    for kind, symbols in (("Map", False), ("Symbols", True)):
        group = [row for row in rows if row["symbols"] == symbols]
        if not group:
            continue
        exact = sum(row["different"] == 0 for row in group)
        minor = sum(row["different"] > 0 and row["over16"] == 0 for row in group)
        summary.append(
            {
                "kind": kind,
                "scenes": len(group),
                "identical": exact,
                "onlyMinorDifferences": minor,
                "above16": len(group) - exact - minor,
                "highestPercent": 100 * group[0]["over16"] / (size * size),
            }
        )
    report = {
        "revision": fixtures["revision"],
        "pixelRatio": ratio,
        "summary": summary,
        "results": rows,
    }
    (output / "comparison.json").write_text(json.dumps(report, indent=2) + "\n")
    html = [
        '<!doctype html><meta charset="utf-8"><title>Globe comparison</title>',
        "<style>body{font:16px system-ui;background:#141a22;color:#ecf2f9;margin:2em}",
        "table{border-spacing:0 1em}th{text-align:left;position:sticky;top:0;background:#141a22}",
        "td{max-width:20em;overflow-wrap:anywhere;padding-right:.6em}img{width:min(24vw,512px);",
        "background:#606874}small{color:#c8d8eb}</style>",
        "<h1>Globe comparison on macOS</h1>",
        f"<p>Native {escape(fixtures['revision'])} · {len(rows)} scenes · {size} × {size} · DPR {ratio}</p>",
        "<p>Each percentage counts pixels with a difference above 16 in any premultiplied RGBA channel. "
        "Images link to the full resolution captures.</p>",
        "<table><thead><tr><th>Group</th><th>Scenes</th><th>Identical</th>"
        "<th>Only differences ≤ 16</th><th>Any difference &gt; 16</th><th>Highest percentage</th></tr></thead>",
        *[
            f"<tr><td>{s['kind']}</td><td>{s['scenes']}</td><td>{s['identical']}</td>"
            f"<td>{s['onlyMinorDifferences']}</td><td>{s['above16']}</td>"
            f"<td>{s['highestPercent']:.4f}%</td></tr>"
            for s in summary
        ],
        "</table>",
        "<table><thead><tr><th>Scene</th><th>Native Metal</th><th>Flutter GPU</th><th>Peak difference</th></tr></thead>",
    ]
    for row in rows:
        name = escape(row["name"])
        fraction = 100 * row["over16"] / (size * size)
        kind = "Symbols" if row["symbols"] else "Map"
        camera = ", ".join(str(value) for value in row["camera"])
        html.append(
            f"<tr><td>{name}<p>{fraction:.4f}%<br><small>{kind} · mean {row['mean']:.3f} "
            f"· max {row['max']:.1f}<br>Camera (lon, lat, zoom, bearing, pitch)<br>{escape(camera)}</small></p></td>"
        )
        for folder in ("native", "gpu", "diff"):
            src = f"{folder}/{name}.png"
            html.append(
                f'<td><a href="{src}"><img loading="lazy" src="{src}" alt="{name} {folder}"></a></td>'
            )
        html.append("</tr>")
        print(f"{name:55} {fraction:7.4f}%   mean {row['mean']:.3f}")
    (output / "index.html").write_text("\n".join(html) + "</table>\n")
    print(output / "index.html")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, help="Native checkout containing the test fixtures")
    parser.add_argument("--build", type=Path, help="Native Metal build with globe-reference")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument(
        "--pixel-ratio",
        type=int,
        choices=[1, 2],
        default=1,
        help="Physical pixels per logical pixel",
    )
    parser.add_argument(
        "--extras", action="store_true", help="Only additional PR sky, atmosphere and seam scenes"
    )
    parser.add_argument(
        "--stage", choices=["reference", "capture", "compare", "all"], default="all"
    )
    args = parser.parse_args()
    output = args.output.resolve()
    for folder in ("native", "gpu", "scenes", "diff"):
        (output / folder).mkdir(exist_ok=True, parents=True)
    if args.stage in ("reference", "all"):
        if not args.source or not args.build:
            parser.error("Reference rendering requires --source and --build")
        prepare(args.source.resolve(), args.build.resolve(), output, args.extras, args.pixel_ratio)
    if args.stage in ("capture", "all"):
        capture(output)
    if args.stage in ("compare", "all"):
        compare(output)


if __name__ == "__main__":
    main()
