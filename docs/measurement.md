# Measurements and exports

Measurements use the SVG's original coordinates. Rendering at a larger
size leaves them unchanged. An element ID is a plain string such as `"sun"`,
without a leading `#`.

## Inspect the banner

From the repository root, load the [README artwork](https://github.com/Cees-Kettenis/elixir_resvg/blob/main/assets/readme-banner.svg)
and find its named elements.

```elixir
svg = File.read!("assets/readme-banner.svg")
{:ok, nodes} = ElixirResvg.nodes(svg)
Enum.map(nodes, & &1.id)
# ["sun", "stars", "far", "ridge"]

{:ok, %{x: 510.0, y: 36.0, width: 186.0, height: 180.0}} =
  ElixirResvg.bounds(svg, "sun")
```

Use `bounds/3` for an element's transformed stroke bounds. Use
`drawing_bounds/2` for the whole drawing, including filter regions. For
a file, `query_bbox/2` uses the [compatibility defaults](migration.md).
An empty drawing or a missing element gives `{:ok, nil}`.

`nodes/2` walks named renderable elements in drawing order, including
nested groups. Its layer bounds are rounded to three decimal places and
can differ from stroke bounds when filters or clipping are involved.

## Export one element

```elixir
{:ok, icon} = ElixirResvg.render(svg, export_id: "sun")
File.write!("sun.png", icon)

{:ok, layer} = ElixirResvg.render(svg, export_id: "sun", export_area_page: true)
File.write!("sun-layer.png", layer)
```

The first image is 186 × 180. The second keeps the sun in its original
position on a transparent 1200 × 264 canvas. Both omit the mountains.
An unknown ID returns `{:error, :node_not_found}`.

To remove empty margins around the entire drawing, set
`export_area_drawing: true` without an ID. A drawing with no measurable
area returns `{:error, :empty_drawing}`. Apply `width`, `height` or `zoom`
to the chosen export area when rendering.
