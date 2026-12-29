# Resources and errors

## Include images

The binary and file renderers accept embedded data URLs. They do not
fetch network URLs. By default, `render/2` and `render_file/2` return
`{:error, :external_image}` when asked to load a separate image.

Suppose `art/cards/front.svg` refers to `../images/logo.png`. Set the
directory for relative paths and the widest directory you trust.

```elixir
{:ok, png} =
  ElixirResvg.render_file("art/cards/front.svg",
    resources_dir: "art/cards",
    resources_root: "art"
  )
```

Without `resources_root` the allowed directory is `resources_dir` itself.
Absolute image paths and paths outside the allowed tree are blocked.
Use a directory that untrusted users cannot change. Nested SVG images
ignore external image references. For optional artwork, use
`skip_missing_images: true` to omit unavailable images.

## Limit work

| Limit | Default | Scope |
| --- | --- | --- |
| `max_pixels` | 16,777,216 | Width × height of each output canvas |
| `max_depth` | 128 | Parser nesting limit, configurable from 1 to 1024 |
| Longest side | 32,768 pixels | Each output dimension |
| SVGZ expansion | 64 MiB | Each decompressed SVGZ document |

For `ElixirResvg.Canvas`, both the pixel budget and the longest side limit apply
to the output and each source image separately. Transform and clip groups can
nest up to 128 levels. Each active clip needs one byte per canvas pixel, with
a combined limit of 64 MiB. The limits do not cap the total number of commands
or path segments. Keep command construction under application control.

Image decoding, pixel import and resizing also accept `max_pixels`. Each
native image retains four bytes per pixel plus metadata. Each prepared path
can retain up to 64 KiB of cached glyph pixels in addition to its geometry.
Parsed documents retain their resolved drawing tree. Bound the number of
resources you keep per request, especially across large batches.

A 2048 × 2048 image needs 4,194,304 pixels. Set a smaller budget on
thumbnail requests to catch accidental oversizing before canvas allocation.

```elixir
svg = ~s|<svg width="2048" height="2048"/>|
{:error, :image_too_large} = ElixirResvg.render(svg, max_pixels: 1_000_000)
{:ok, thumbnail} = ElixirResvg.render(svg, width: 96, max_pixels: 1_000_000)
```

The native renderer runs on dirty CPU schedulers inside the BEAM. Canvas
limits do not bound input parsing, embedded images, filters or total memory.
For untrusted uploads, limit input size and concurrency and isolate rendering
in an OS process with resource limits. Keep paths and options under application
control. Leave `allow_dtd` off unless you need document type declarations.

## Handle failures

| Result | What to check |
| --- | --- |
| `{:error, :invalid_image}` | Check the PNG or JPEG data, dimensions, channel lengths and image references. |
| `{:error, :document_unavailable}`, `:rgb_unavailable`, `:rgba_unavailable` or `:image_unavailable` | Reinstall the native library matching your ElixirResvg version or [build from source](README.md#building-from-source). |
| `{:error, :invalid_command}` | Check canvas paths, colors, matrices, nesting and image byte lengths. |
| `{:error, :canvas_unavailable}` | Check that the native library matches your ElixirResvg version. |
| `{:error, :invalid_encoding}` | Supply UTF-8 SVG after decompression. |
| `{:error, :invalid_svg}` | Check XML, dimensions, compression, depth and document type declarations. |
| `{:error, :invalid_options}` | Remove duplicate or unknown keys and check value types. |
| `{:error, :invalid_background}` | Supply a CSS color string. |
| `{:error, :invalid_fonts}` | Check font data, paths and database references. |
| `{:error, :external_image}` | Embed the image or correct the resource directory. |
| `{:error, :image_too_large}` | Reduce output or source image dimensions, zoom or active clip count. |
| `{:error, :svgz_too_large}` | Reduce the uncompressed SVGZ document size. |
| `{:error, :allocation_failed}` or `{:error, :png_encoding_failed}` | Check available memory and the requested size. |

`render_file/2` also returns file errors such as `{:error, :enoent}`.
See [measurements and exports](measurement.md) for absent IDs and empty
drawings. The [compatibility functions](migration.md) use string errors.
