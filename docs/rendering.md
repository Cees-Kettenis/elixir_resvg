# Rendering

Use `render/2` for a binary or `render_file/2` for a path. Both detect
gzip-compressed SVGZ and return PNG bytes. Save the result with `File.write/2`
or send it in a response with content type `image/png`.

## Fit an image inside a box

```elixir
svg = """
<svg xmlns="http://www.w3.org/2000/svg" width="120" height="60">
  <rect class="bar" x="10" y="15" width="100" height="30" rx="6"/>
</svg>
"""

{:ok, thumbnail} =
  ElixirResvg.render(svg,
    width: 96,
    height: 96,
    background: "#f4efff",
    style_sheet: ".bar { fill: #663399 }"
  )

File.write!("thumbnail.png", thumbnail)
```

This produces a 96 × 48 PNG. The image keeps its proportions and the
background fills the output canvas. To produce a square with padding, put
the drawing in a square SVG viewport.

| Option | Effect |
| --- | --- |
| `width` or `height` | Set one dimension in pixels. The other scales proportionally. |
| `width` and `height` | Fit inside both dimensions. |
| `zoom` | Multiply the intrinsic size when neither dimension is set. |
| `dpi` | Convert physical units such as `in` and `pt`. Defaults to 96. |
| `background` | Fill the canvas with a CSS color. Defaults to transparent. |
| `style_sheet` | Inject CSS text. To read a CSS file, pass its contents. |
| `languages` | Select alternatives using `systemLanguage`. Defaults to `["en"]`. |

Fractional dimensions round up after scaling. For predictable sizing,
give the root SVG a `viewBox` or explicit dimensions. Drawings without a
`viewBox` can use the requested size as a viewport for percentage lengths.

## Read individual pixels

Use `render_rgba/2` to get the pixels directly. This skips PNG compression
and decoding.

```elixir
svg = ~s|<svg width="2" height="1"><rect width="1" height="1" fill="red"/></svg>|
{:ok, %{width: 2, height: 1, data: rgba}} = ElixirResvg.render_rgba(svg)
<<255, 0, 0, 255, 0, 0, 0, 0>> = rgba
```

The binary holds four bytes per pixel in red, green, blue, alpha order.
Each row runs left to right with no padding, starting at the top. Colours use
straight alpha. A half-transparent red pixel has red 255 and alpha 128.
The same sizing, background and [resource limits](resources.md) apply to
both output formats. Each returned RGBA binary occupies `4 * width * height` bytes.

## Draw without SVG

See [output formats and reusable images](graphics.md#choose-the-output) for PNG,
RGBA, RGB with optional alpha, and native image output.

Use `ElixirResvg.Canvas.render/4` when you already have paths and pixels.
It draws a batch of commands in order with tiny-skia, without creating or
parsing SVG.

```elixir
alias ElixirResvg.Canvas

triangle = [{:move_to, 0, 0}, {:line_to, 40, 0}, {:line_to, 20, 32}, :close]
ink = {35, 48, 85, 255}
mark = [{:fill, triangle, {80, 180, 220, 255}, :nonzero}, {:stroke, triangle, ink, 2}]

commands = [
  {:transform, {1, 0, 0, 1, 8, 8}, mark},
  {:clip, [{:rect, 56, 8, 20, 32}], :nonzero,
   [{:transform, {1, 0, 0, 1, 56, 8}, mark}]}
]

{:ok, png} = Canvas.render(104, 48, commands, background: "white")
{:ok, pixels} = Canvas.render(104, 48, commands, format: :rgba)
{:ok, copy} = Canvas.render(104, 48, [{:image, pixels, :nearest}])
```

Coordinates start at the top left in pixels, with y increasing downwards.
Colors are `{red, green, blue, alpha}` with each channel in `0..255`.
The default background is transparent.

| Command | Effect |
| --- | --- |
| `{:fill, path, color, rule}` | Fill with the `:nonzero` or `:even_odd` winding rule. |
| `{:stroke, path, color, width}` | Draw a solid line with positive width, butt caps and miter joins. |
| `{:glyph, path, matrix, color}` | Position a [prepared outline](graphics.md#repeat-a-glyph) using nonzero winding. |
| `{:image, pixels, sampling}` | Draw a native image or straight-alpha RGBA map at the origin with `:nearest`, `:bilinear` or `:bicubic` sampling. |
| `{:transform, {a, b, c, d, e, f}, commands}` | Map each point to `{a*x + c*y + e, b*x + d*y + f}` within the nested commands. |
| `{:clip, path, rule, commands}` | Intersect the current clip with the path for the nested commands. |

Start a path with `{:move_to, x, y}` or `{:rect, x, y, width, height}`.
Rectangles use positive dimensions. Add lines, quadratic curves
(`{:quad_to, cx, cy, x, y}`) or cubic curves
(`{:cubic_to, cx1, cy1, cx2, cy2, x, y}`). Use `:close` to join the start
and end of a contour. For text, supply glyph outlines as paths.
See [resources and errors](resources.md) for canvas limits.

## Rendering hints

The first value in each row is the default. These hints apply when the SVG
leaves the choice to the renderer.

| Option | Values |
| --- | --- |
| `shape_rendering` | `:geometric_precision`, `:crisp_edges`, `:optimize_speed` |
| `text_rendering` | `:optimize_legibility`, `:geometric_precision`, `:optimize_speed` |
| `image_rendering` | `:optimize_quality`, `:optimize_speed`, `:smooth`, `:high_quality`, `:crisp_edges`, `:pixelated` |

## SVG support

The [resvg 0.51 renderer](https://github.com/linebender/resvg/blob/v0.51.0/CHANGELOG.md)
supports linear-light gradients and masks, SVG 2 symbol sizing, inline text
paths, `pathLength` for dashes, and `plus-lighter` blending. Rendering is static.
Scripts and animations do not run. A successful render can omit unsupported
content or text with missing fonts.

Some thin strokes can disappear on canvases only one or two pixels high.
Try a larger output size for small icons. For crops and individual elements,
see [measurements and exports](measurement.md).
