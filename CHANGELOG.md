# Changelog

## 0.51.3

- Add precompiled libraries for ARM64 Linux with glibc, Apple Silicon and
  x64 Windows with GNU. The rendering API and resvg 0.51.0 are unchanged.

## 0.51.2

ElixirResvg adds new drawing and image APIs while keeping
[resvg and usvg 0.51.0](https://github.com/linebender/resvg/releases/tag/v0.51.0).

- Render straight-alpha RGBA or packed RGB with a separate optional alpha plane.
- Parse an SVG once and reuse it for measurements and exports.
- Draw paths, glyphs and images in one canvas call and reuse prepared paths.
- Decode PNG and JPEG images, resize, crop, mask and composite them in memory.
- Map generic font families when loading fonts from binaries.
- Reduce copying when returning PNG and RGBA binaries to Elixir.

## 0.51.0

First release, built with [resvg and usvg 0.51.0](https://github.com/linebender/resvg/releases/tag/v0.51.0).

- Download verified native builds for x86-64 Linux, Intel macOS and Windows during compilation.
- Render SVG and SVGZ to PNG from binaries or files.
- Measure drawings and named elements, list nested IDs and export individual layers.
- Load fonts from binaries, files or directories and reuse them across processes.
- Control local image access, output size and parser depth.
- Migrate existing applications with the [resvg_nif compatibility API](docs/migration.md).
