# Migrating from resvg_nif

Replace the `:resvg` dependency with [ElixirResvg](README.md#installation)
and rebuild your application. To keep existing calls, add an alias where
you currently use `Resvg`.

```elixir
alias ElixirResvg, as: Resvg

svg = ~s|<svg width="16" height="16"><circle cx="8" cy="8" r="6"/></svg>|
{:ok, png} = Resvg.svg_string_to_png_binary(svg, resources_dir: ".")
```

## Existing calls

| Function | Success |
| --- | --- |
| `svg_to_png(input_path, output_path, opts)` | `:ok` |
| `svg_string_to_png(svg, output_path, opts)` | `:ok` |
| `svg_string_to_png_binary(svg, opts)` | `{:ok, png_binary}` |
| `svg_string_to_png_buffer(svg, opts)` | `{:ok, byte_list}` |
| `init_fontdb(opts)` | `{:ok, reference}` |
| `list_fonts(opts)` | `{:ok, face_descriptions}` |
| `query_all(input_path, opts)` | A list of top-level `ElixirResvg.Native.Node` structs |

These functions accept keyword options and return `{:error, message}` on
failure. Update fully qualified struct names and rebuild any cached font
handles. Unknown and duplicate options return errors.

## Check output before switching

- Compatibility rendering rounds the original dimensions before scaling.
  `render/2` keeps fractional geometry and rounds the final dimensions up.
- Compatibility functions allow document type declarations and skip
  unavailable images. File-based compatibility calls and `query_bbox/2`
  resolve relative images from the input directory. Set `allow_dtd: false`
  and `skip_missing_images: false` for stricter handling. Shared assets
  outside that directory need an explicit [resource root](resources.md).
- The newer Rust engine can change text metrics, gradients, masks and
  markers. Compare representative PNGs with the same fonts and dimensions.
- Use `nodes/2` when you need nested IDs. Use `render/2` for binary output
  with atom errors and `bounds/3` to measure an element without a temp file.
