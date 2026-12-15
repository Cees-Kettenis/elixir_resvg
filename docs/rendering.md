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
