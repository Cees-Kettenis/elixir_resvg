![A vector sunset turning into pixels](assets/readme-banner.svg)

# ElixirResvg

[![CI](https://github.com/Cees-Kettenis/elixir_resvg/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Cees-Kettenis/elixir_resvg/actions/workflows/ci.yml)
[![Elixir 1.17+](https://img.shields.io/badge/Elixir-1.17%2B-663399)](https://elixir-lang.org/)
[![elixir_resvg 0.51.3](https://img.shields.io/badge/elixir__resvg-0.51.3-663399)](https://hex.pm/packages/elixir_resvg/0.51.3)
[![resvg 0.51.0](https://img.shields.io/badge/resvg-0.51.0-34495e)](https://github.com/linebender/resvg/releases/tag/v0.51.0)
[![MIT license](https://img.shields.io/badge/license-MIT-14806b)](https://github.com/Cees-Kettenis/elixir_resvg/blob/main/LICENSE)

Render SVG and SVGZ to PNG or raw pixels in Elixir with [resvg](https://github.com/linebender/resvg).
You can turn a chart into a thumbnail, measure a label, or export one icon
from a larger drawing. The renderer runs inside the BEAM and accepts binaries
or files.

[User guide](docs/README.md) · [Releases](https://github.com/Cees-Kettenis/elixir_resvg/releases) · [Contributing](CONTRIBUTING.md)

## Installation

Add ElixirResvg to `deps` in `mix.exs` and run `mix deps.get`.

```elixir
{:elixir_resvg, "~> 0.51.3"}
```

Use Elixir 1.17 or later. When Mix compiles the dependency, it downloads
and verifies a prebuilt library for Linux (x86-64 or ARM64 with glibc),
macOS (Intel or Apple Silicon) or x64 Windows (MSVC or GNU).
See the [installation guide](docs/README.md) for the supported targets.

## Render your first PNG

Paste this into `iex -S mix` to write a 400 × 200 image.

```elixir
svg = """
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 50">
  <rect width="100" height="50" rx="8" fill="#271950"/>
  <circle id="sun" cx="50" cy="25" r="16" fill="#ffbd83"/>
</svg>
"""

{:ok, png} = ElixirResvg.render(svg, width: 400)
File.write!("sunset.png", png)
```

The same SVG can supply a separate icon. Use its ID to get the original
bounds and render just the circle against a transparent background.

```elixir
{:ok, %{x: 34.0, y: 9.0, width: 32.0, height: 32.0}} =
  ElixirResvg.bounds(svg, "sun")

{:ok, icon} = ElixirResvg.render(svg, export_id: "sun", width: 64)
File.write!("sun.png", icon)
```

## Guides

| Task | Guide |
| --- | --- |
| Resize a drawing, apply CSS or change the background | [Rendering](docs/rendering.md) |
| Reuse an SVG, draw glyphs or process pixels | [Native graphics](docs/graphics.md) |
| Inspect IDs, measure content or crop a single element | [Measurements and exports](docs/measurement.md) |
| Use the same fonts on a laptop and a server | [Fonts and text](docs/fonts.md) |
| Resolve local images, handle errors or set limits | [Resources and errors](docs/resources.md) |
| Switch an existing application from `resvg_nif` | [Migration](docs/migration.md) |

For untrusted input, review the [resource limits](docs/resources.md) before deployment.

## License

[MIT](https://github.com/Cees-Kettenis/elixir_resvg/blob/main/LICENSE).
The compatibility API, font database reuse and PNG transfer adapt code from
[Mrdotb's resvg_nif](https://github.com/mrdotb/resvg_nif/tree/v0.6.0).
