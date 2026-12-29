# Reuse drawings and images

ElixirResvg 0.51.2 adds reusable SVG documents, pixel buffers and drawing
commands. You can pass native images between operations and encode a PNG
only when you need one.

## Parse once for different exports

When you need several sizes or measurements of the same SVG, keep the parsed
document. Each call paints at its requested resolution.

```elixir
svg = """
<svg width="40" height="20">
  <circle id="mark" cx="10" cy="10" r="8" fill="#1369ad"/>
</svg>
"""

{:ok, doc} = ElixirResvg.parse(svg, fonts: :none)
{:ok, bounds} = ElixirResvg.bounds(doc, "mark")
{:ok, icon} = ElixirResvg.render(doc, export_id: "mark", width: 32)
{:ok, banner} = ElixirResvg.render(doc, width: 320, background: "white")
```

Set fonts, style sheets, languages, DPI, external image access and parser limits
when you call `parse/2`. Width and height at parse time specify the fallback
viewport. Approved external images are resolved during parsing. Parse again
after changing a source file, a font or a layout option.

On a parsed document, `bounds/3`, `drawing_bounds/2` and `nodes/2` need no
options. Rendering accepts `width`, `height`, `zoom`, `background`, `max_pixels`,
`export_id`, `export_area_page` and `export_area_drawing`.

## Choose the output

| SVG function | Canvas format | Result inside `{:ok, result}` |
| --- | --- | --- |
| `render/2` | `:png` | PNG binary |
| `render_rgba/2` | `:rgba` | Width, height and packed straight-alpha RGBA in `data` |
| `render_rgb/2` | `:rgb` | Width, height, packed `rgb` and separate `alpha` |
| `render_image/2` | `:image` | Native image for further processing or placement |

For applications that store color and transparency separately, request both
planes directly. Each pixel contributes three consecutive RGB bytes and one
alpha byte. Rows run from top to bottom without padding. When every pixel is
opaque, `alpha` is `nil`.

```elixir
{:ok, %{width: w, height: h, rgb: rgb, alpha: alpha}} = ElixirResvg.render_rgb(doc)
true = byte_size(rgb) == w * h * 3
true = is_nil(alpha) or byte_size(alpha) == w * h
```

## Reuse images

Use `ElixirResvg.Image.decode/2` for PNG or JPEG bytes, `Image.from_pixels/2`
for an RGB or RGBA map, or `ElixirResvg.render_image/2` to rasterize a vector
drawing once. Reuse the result across placements, including on other pages.

```elixir
alias ElixirResvg.{Canvas, Image}

{:ok, logo} = ElixirResvg.render_image(doc, width: 80)
{:ok, cropped} = Image.crop(logo, {0, 0, 40, 40})
{:ok, small} = Image.resize(cropped, 16, 16, sampling: :bicubic)
{:ok, faded} = Image.apply_mask(small, :binary.copy(<<128>>, 16 * 16))
{:ok, base} = Canvas.render(64, 32, [], background: "white", format: :image)
{:ok, merged} = Image.composite(base, faded, {8, 8})
{:ok, png} = Image.convert(merged, :png)

place = {:image, small, :nearest}
{:ok, pair} = Canvas.render(32, 16, [place, {:transform, {1, 0, 0, 1, 16, 0}, [place]}])
```

Cropping takes `{left, top, width, height}` in whole pixels. The entire rectangle
must fit. Resize uses exact dimensions, with `:nearest`, `:bilinear` (default)
or `:bicubic` sampling. A mask can also be another image of the same size,
in which case only its alpha channel contributes. Compositing clips to the
background. All operations preserve the original image.

Native images hold 8-bit premultiplied pixels. Conversion to straight alpha
can round partially transparent colors. Fully transparent pixels export black RGB.
Keep the original binary if hidden color values matter.

## Repeat a glyph

Prepare an outline once. Use the reference for fills, strokes or clips, or
place it with a matrix and a color using the `:glyph` command.

```elixir
outline = [{:move_to, 0, 8}, {:line_to, 4, 0}, {:line_to, 8, 8}, :close]
{:ok, glyph} = Canvas.prepare_path(outline)

marks = for x <- [1, 11, 21], do: {:glyph, glyph, {1, 0, 0, 1, x, 1}, {20, 30, 40, 255}}
{:ok, strip} = Canvas.render(30, 10, marks)
```

The caller supplies glyph outlines and positions. The renderer uses nonzero
winding and keeps up to four small rasters per prepared path. Integer offsets
can reuse a raster when color, scale and fractional position match. Larger
glyphs, rotations with off-axis components, skew and clipping use the vector
outline directly. See [drawing commands](rendering.md#draw-without-svg).

## Resource lifetime

Documents, images, paths and font databases can cross processes on the same
BEAM node. Keep references only as long as needed. Each resource is reclaimed
when its last reference is garbage collected. Rebuild resources after a restart.
See [resources and errors](resources.md) for pixel limits and memory costs.
