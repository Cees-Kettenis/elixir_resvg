# Fonts and text

By default, ElixirResvg indexes system fonts when it first needs text.
Two hosts can pick different fallback fonts. For reproducible PNGs and
measurements, load the same font files on every host.

## Reuse a database

Replace `MyFont.ttf` with a TrueType or OpenType font that covers the text.

```elixir
{:ok, fonts} = ElixirResvg.font_database([File.read!("MyFont.ttf")])

svg = """
<svg xmlns="http://www.w3.org/2000/svg" width="120" height="32">
  <text id="label" x="4" y="22" font-size="18">Total</text>
</svg>
"""

{:ok, box} = ElixirResvg.bounds(svg, "label", fonts: fonts)
{:ok, png} = ElixirResvg.render(svg, fonts: fonts)
```

This database contains only the supplied fonts. Its first family is the
default serif fallback. Use `ElixirResvg.font_database(bytes, sans_serif_family: "Inter")`
to map generic families without staging font files. The second argument
accepts `serif_family`, `sans_serif_family`, `monospace_family`, `cursive_family`
and `fantasy_family`. Filesystem options are rejected.

Share the returned reference across calls and processes within
the same BEAM instance. Recreate it after a restart.

## Load files or directories

```elixir
{:ok, db} =
  ElixirResvg.init_fontdb(
    font_dirs: ["priv/fonts"],
    skip_system_fonts: true,
    sans_serif_family: "Inter"
  )

{:ok, faces} = ElixirResvg.list_fonts(fontdb: db)
{:ok, png} = ElixirResvg.render(svg, fontdb: db, font_family: "Inter")
```

Use `font_files` for individual files and `font_dirs` for recursive directory
scans. A supplied `fontdb` takes precedence over those paths and generic
family mappings. Choose either `fonts` or `fontdb` in a single call.

For text without an explicit family or size, `font_family` defaults to
`"Times New Roman"` and `font_size` to 12. Map CSS generic families when
building a database with `serif_family`, `sans_serif_family`,
`monospace_family`, `cursive_family` and `fantasy_family`.

If a label disappears, inspect `list_fonts/1`, confirm the SVG family name
and check glyph coverage. To deliberately omit text, pass `fonts: :none`
without additional font sources.
