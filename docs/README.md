# User guide

## Installation

Add ElixirResvg to your application's dependencies. Use Elixir 1.17 or later.

```elixir
{:elixir_resvg, "~> 0.51.3"}
```

Run `mix deps.get` and `mix compile`. During compilation, RustlerPrecompiled
downloads the matching library from [GitHub Releases](https://github.com/Cees-Kettenis/elixir_resvg/releases),
checks its SHA-256 digest against the bundled checksums and caches the archive.
The build machine needs access to GitHub or a populated cache. Rendering runs
inside the BEAM and needs neither a network connection nor a Rust toolchain.

| Platform | Precompiled target |
| --- | --- |
| Linux on x86-64 with glibc 2.35+ | `x86_64-unknown-linux-gnu` |
| Linux on ARM64 with glibc 2.35+ | `aarch64-unknown-linux-gnu` |
| macOS on Intel | `x86_64-apple-darwin` |
| macOS on Apple Silicon | `aarch64-apple-darwin` |
| Windows x64 with MSVC | `x86_64-pc-windows-msvc` |
| Windows x64 with GNU | `x86_64-pc-windows-gnu` |

Windows defaults to MSVC. Alpine Linux (musl) has no precompiled archive.

### Building from source

To compile the Rust code yourself, install Rust, Cargo and a platform linker.
Add `{:rustler, "~> 0.38.0", runtime: false}` to your application's dependencies,
run `mix deps.get` and set `ELIXIR_RESVG_BUILD=true` before compilation.
Run `mix deps.compile elixir_resvg --force` when switching build modes.

## Choose an operation

ElixirResvg 0.51.3 uses the Rust resvg 0.51.0 engine. Both precompiled and
source builds support [reusable drawings and images](graphics.md).

| Starting point | Function | Returns on success |
| --- | --- | --- |
| SVG or SVGZ bytes | `ElixirResvg.render/2` | `{:ok, png}` |
| SVG or SVGZ bytes | `ElixirResvg.render_rgba/2` | `{:ok, %{width: w, height: h, data: rgba}}` |
| Repeated SVG exports | `ElixirResvg.parse/2` | `{:ok, document}` |
| Separate color and alpha | `ElixirResvg.render_rgb/2` | `{:ok, %{width: w, height: h, rgb: rgb, alpha: alpha}}` |
| Drawing commands | `ElixirResvg.Canvas.render/4` | `{:ok, png}` or a requested pixel format or native image |
| PNG or JPEG bytes | `ElixirResvg.Image.decode/2` | `{:ok, image}` |
| A file path | `ElixirResvg.render_file/2` | `{:ok, png}` |
| An element ID | `ElixirResvg.bounds/3` | `{:ok, box}` or `{:ok, nil}` |
| A whole drawing | `ElixirResvg.drawing_bounds/2` | `{:ok, box}` or `{:ok, nil}` |
| A drawing with nested IDs | `ElixirResvg.nodes/2` | `{:ok, nodes}` |
| Font binaries | `ElixirResvg.font_database/1` | `{:ok, reference}` |

Start with [rendering](rendering.md) or [measure the banner](measurement.md).
For consistent text, see [fonts](fonts.md). Before accepting uploads, read
[resources and errors](resources.md). Existing `resvg_nif` applications can
use the [migration guide](migration.md).
