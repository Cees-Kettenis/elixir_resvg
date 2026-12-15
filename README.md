# ElixirResvg

Render SVG and SVGZ to PNG, measure drawings and export individual elements.
The package version matches [Rust resvg](https://github.com/linebender/resvg).
Version 0.51.0 uses resvg and usvg 0.51.0.

## Installation

Add the GitHub release to your dependencies and run `mix deps.get`.

```elixir
{:elixir_resvg, github: "Cees-Kettenis/elixir_resvg", tag: "v0.51.0"}
```

Git dependencies build from source. They require Elixir 1.17 or later, Rust with Cargo and a platform
linker. The development toolchain uses Rust 1.98.0. Packaged builds with
precompiled assets target x86-64 Linux (glibc), Intel macOS and x64 Windows
(MSVC). Set `ELIXIR_RESVG_BUILD=1` before compilation to build from source.

## Render and measure

```elixir
svg = """
<svg xmlns="http://www.w3.org/2000/svg" width="100" height="50">
  <rect id="bar" x="10" y="5" width="80" height="40" fill="#194e70"/>
</svg>
"""

{:ok, png} = ElixirResvg.render(svg, width: 400)
File.write!("bar.png", png)

{:ok, %{x: 10.0, y: 5.0, width: 80.0, height: 40.0}} =
  ElixirResvg.bounds(svg, "bar")

{:ok, cropped} = ElixirResvg.render(svg, export_id: "bar")
```

The PNG is 400 × 200 pixels. The cropped image is 80 × 40. Pass an ID
without the leading hash. Use `render_file/2` to read from disk.

| Function | Result |
| --- | --- |
| `bounds(svg, id, opts)` | Absolute stroke bounds for a named element |
| `drawing_bounds(svg, opts)` | Drawing bounds including filter regions |
| `query_bbox(path, opts)` | Drawing bounds from a file |
| `nodes(svg, opts)` | Named elements in drawing order, including nested elements |

These return `{:ok, value}` on success. Missing bounds give `{:ok, nil}`.
Bounds use SVG coordinates before output scaling. Omit output options when
measuring. For a missing export ID, rendering returns `{:error, :node_not_found}`.

## Rendering options

- `width` or `height` scales proportionally. Set both to fit within a box.
  Dimensions take precedence over `zoom`. Output dimensions round up.
  `dpi` defaults to 96 and affects physical units.
- `background` accepts CSS colors such as `"red"` and `"#194e70"`.
  The default is transparent.
- `export_id` isolates a node. Set `export_area_page: true` to retain
  its position on the full canvas. To crop the whole drawing, use
  `export_area_drawing: true` without an ID.
- `style_sheet` accepts CSS text. `languages` selects content with
  `systemLanguage` and defaults to `["en"]`.
- `shape_rendering` accepts `:geometric_precision`, `:crisp_edges` or
  `:optimize_speed`. `text_rendering` accepts `:optimize_legibility`,
  `:geometric_precision` or `:optimize_speed`.
- `image_rendering` accepts `:optimize_quality`, `:optimize_speed`,
  `:smooth`, `:high_quality`, `:crisp_edges` and `:pixelated`.

The [upstream renderer](https://github.com/linebender/resvg/blob/v0.51.0/CHANGELOG.md)
handles linear-light gradients and masks, SVG 2 symbols, path lengths,
inline text paths, variable font weights, filters and blending. At very
small sizes, some strokes can disappear on one- or two-pixel-high canvases.

## Fonts

System fonts are indexed on first use. Use `fonts: :none` to omit text.
For consistent results, reuse a database of supplied fonts across calls
and processes in the same VM.

```elixir
{:ok, fonts} = ElixirResvg.font_database([File.read!("MyFont.ttf")])
{:ok, png} = ElixirResvg.render(svg, fonts: fonts)
```

Alternatively, use `init_fontdb/1` with `font_files`, `font_dirs` and
`skip_system_fonts: true`. Pass the result as `fontdb: db`. The database
takes precedence over font paths and generic family mappings. Inspect
faces with `list_fonts(fontdb: db)`.

Use `font_family` and `font_size` for text without a specified family or
size. Map generic families with `serif_family`, `sans_serif_family`,
`monospace_family`, `cursive_family` and `fantasy_family`. Missing fonts
can cause text to disappear.

## Migrating from resvg_nif

Use `alias ElixirResvg, as: Resvg` to keep the existing function calls.
These functions return string error messages. The rendering functions
retain the original wrapper's integer sizing before scaling.

| Function | Success |
| --- | --- |
| `svg_to_png(input_path, output_path, opts)` | `:ok` |
| `svg_string_to_png(svg, output_path, opts)` | `:ok` |
| `svg_string_to_png_binary(svg, opts)` | `{:ok, png_binary}` |
| `svg_string_to_png_buffer(svg, opts)` | `{:ok, byte_list}` |
| `init_fontdb(opts)` | `{:ok, reference}` |
| `list_fonts(opts)` | `{:ok, face_descriptions}` |
| `query_all(input_path, opts)` | List of top-level `ElixirResvg.Native.Node` structs |

Options are keyword lists. Unknown and duplicate keys return errors.
The newer renderer can change pixels and text metrics. Rebuild font
handles with this package and update any fully qualified struct names.

## Input and resource limits

Use UTF-8 SVG or gzip-compressed SVGZ. By default, `render/2` and
`render_file/2` reject document type declarations and external image
lookups. Embed images as data URLs or supply a trusted `resources_dir`.
For shared assets, set `resources_root` to an ancestor that contains both
the base directory and the images. Use directories that untrusted users
cannot modify. Absolute image paths and network requests are disabled.

The compatibility functions allow document type declarations and skip
unavailable images. File-based compatibility calls and `query_bbox/2`
use the input directory for relative images. Override these defaults with
`allow_dtd: false` and `skip_missing_images: false` for strict handling.

The canvas defaults to at most 16,777,216 pixels. Set `max_pixels` to
change it. Neither side can exceed 32,768 pixels. `max_depth` defaults to
128 and accepts 1 through 1024. SVGZ decompression is limited to 64 MiB
per document. These limits do not bound total native memory or CPU time.
The renderer runs inside the BEAM. Isolate untrusted workloads in a
separate OS process with resource limits.

## Development

Run `mix deps.get` and `mix test`. For upgrades, update the Mix and Cargo
versions and the exact resvg dependency together. Refresh the Cargo lockfile.
Linux CI compares the wrapper with the matching upstream CLI and SVG fixtures.
To run the same check locally, pass the CLI and upstream test directory to
`mix run scripts/parity.exs /path/to/resvg /path/to/crates/resvg/tests`.

CI builds the three native archives and a Hex package with SHA-256 checksums.
Before publishing the package, attach the unchanged native archives to the
matching GitHub release under `v<version>` and verify a clean install.

## License

[MIT](LICENSE). The compatibility API, font database reuse and PNG transfer
adapt code from [Mrdotb's resvg_nif](https://github.com/mrdotb/resvg_nif/tree/v0.6.0).
