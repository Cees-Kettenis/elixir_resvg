# User guide

## Installation

For a source build, add the [Git dependency](https://github.com/Cees-Kettenis/elixir_resvg#installation).
You need Rust with Cargo and a linker on the build machine. CI uses Rust
1.98.0. At runtime the application loads a native library. It does not
launch a browser or a separate `resvg` command.

For a build without a Rust toolchain, download `elixir_resvg-0.51.0.tar`
and `SHA256SUMS` from the [GitHub release](https://github.com/Cees-Kettenis/elixir_resvg/releases/tag/v0.51.0).
Verify the archive against the checksum list. From your application root,
unpack the Mix package into a dedicated directory.

```bash
mkdir -p vendor/elixir_resvg
tar -xOf elixir_resvg-0.51.0.tar contents.tar.gz | tar -xz -C vendor/elixir_resvg
```

Use the unpacked package as a path dependency and run `mix deps.get`.

```elixir
{:elixir_resvg, path: "vendor/elixir_resvg"}
```

During compilation the package downloads the matching native archive from
GitHub Releases and verifies its SHA-256 checksum. The build machine needs
access to GitHub or a populated RustlerPrecompiled cache.

| Platform | Precompiled target |
| --- | --- |
| Linux with glibc | `x86_64-unknown-linux-gnu` |
| macOS on Intel | `x86_64-apple-darwin` |
| Windows with MSVC | `x86_64-pc-windows-msvc` |

For a local build of the packaged source, set `ELIXIR_RESVG_BUILD=1` before
compiling. Recompile the dependency when switching build modes.

## Choose an operation

| Starting point | Function | Returns on success |
| --- | --- | --- |
| SVG or SVGZ bytes | `ElixirResvg.render/2` | `{:ok, png}` |
| A file path | `ElixirResvg.render_file/2` | `{:ok, png}` |
| An element ID | `ElixirResvg.bounds/3` | `{:ok, box}` or `{:ok, nil}` |
| A whole drawing | `ElixirResvg.drawing_bounds/2` | `{:ok, box}` or `{:ok, nil}` |
| A drawing with nested IDs | `ElixirResvg.nodes/2` | `{:ok, nodes}` |
| Font binaries | `ElixirResvg.font_database/1` | `{:ok, reference}` |

Start with [rendering](rendering.md) or [measure the banner](measurement.md).
For consistent text, see [fonts](fonts.md). Before accepting uploads, read
[resources and errors](resources.md). Existing `resvg_nif` applications can
use the [migration guide](migration.md).
