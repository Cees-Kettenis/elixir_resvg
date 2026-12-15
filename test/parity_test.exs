defmodule ElixirResvg.ParityTest do
  use ExUnit.Case, async: true
  alias ElixirResvg, as: Resvg

  @font Path.expand("fixtures/triangle.ttf", __DIR__)
  @red ~s|<rect width="1" height="1" fill="red"/>|
  defp svg(body, width \\ 1, height \\ 1) do
    ~s|<svg xmlns="http://www.w3.org/2000/svg" width="#{width}" height="#{height}">#{body}</svg>|
  end

  defp size({:ok, <<137, "PNG\r\n", 26, 10, 13::32, "IHDR", w::32, h::32, _::binary>>}),
    do: {w, h}

  defp pixel(body, opts \\ []) do
    {:ok, <<_::binary-size(33), n::32, "IDAT", stream::binary-size(n), _::binary>>} =
      Resvg.render(svg(body), opts)

    <<_filter, rgba::binary-size(4)>> = :zlib.uncompress(stream)
    rgba
  end

  @tag :tmp_dir
  test "all four output paths agree for compressed and regular inputs", %{tmp_dir: dir} do
    input = Path.join(dir, "test.svgz")
    output = Path.join(dir, "output.png")
    src = svg(@red)
    compressed = :zlib.gzip(src)
    File.write!(input, compressed)
    opts = [resources_dir: dir, zoom: 3.0]
    assert {:ok, png} = Resvg.svg_string_to_png_binary(src, opts)
    assert size({:ok, png}) == {3, 3}
    assert {:ok, ^png} = Resvg.render(compressed, opts)
    assert {:ok, buffer} = Resvg.svg_string_to_png_buffer(src, opts)
    assert :binary.list_to_bin(buffer) == png
    assert :ok = Resvg.svg_string_to_png(src, output, opts)
    assert File.read!(output) == png
    File.rm!(output)
    assert :ok = Resvg.svg_to_png(input, output, opts)
    assert File.read!(output) == png
    assert {:error, :invalid_svg} = Resvg.render(<<31, 139, 0>>)

    assert {:error, "Error background: invalid value"} =
             Resvg.svg_to_png(input, output, background: "bad-color")

    assert File.read!(output) == png
    assert {:error, msg} = Resvg.svg_to_png(Path.join(dir, "missing"), output)
    assert is_binary(msg)
    assert {:error, _} = Resvg.svg_string_to_png(src, dir)
  end

  test "legacy dimensions use integer scaling while render keeps fractional geometry" do
    src = svg("", "100pt", "60pt")
    assert size(Resvg.svg_string_to_png_binary(src, dpi: 256)) == {356, 213}
    assert size(Resvg.render(src, dpi: 256)) == {356, 214}
    assert size(Resvg.render(svg("", "1in", "1in"), dpi: 72, zoom: 2)) == {144, 144}

    assert size(Resvg.svg_string_to_png_binary(svg("", 10, 20), width: 4, height: 2, zoom: 3)) ==
             {1, 2}

    assert size(Resvg.svg_string_to_png_binary(svg("", 10, 20), width: 3)) == {3, 6}
    assert size(Resvg.svg_string_to_png_binary(svg("", 10, 20), height: 1)) == {1, 1}
    assert size(Resvg.render(~s|<svg width="20" viewBox="0 0 8 4"/>|)) == {20, 10}
  end

  test "CSS, language selection, shape, text and image hints" do
    assert pixel("", background: "red") == <<255, 0, 0, 255>>

    assert pixel(~s|<rect class="t" width="1" height="1"/>|, style_sheet: ".t { fill: blue }") ==
             <<0, 0, 255, 255>>

    conditional =
      ~s|<switch><rect systemLanguage="nl" width="1" height="1" fill="blue"/>#{@red}</switch>|

    assert pixel(conditional) == <<255, 0, 0, 255>>
    assert pixel(conditional, languages: ["nl"]) == <<0, 0, 255, 255>>

    for image <- ~w(optimize_quality optimize_speed smooth high_quality crisp_edges pixelated)a,
        shape <- ~w(optimize_speed geometric_precision crisp_edges)a,
        text <- ~w(optimize_speed geometric_precision optimize_legibility)a do
      assert {:ok, _} =
               Resvg.render(svg(@red),
                 image_rendering: image,
                 shape_rendering: shape,
                 text_rendering: text
               )
    end

    for opts <- [
          [image_rendering: :unknown],
          [shape_rendering: :smooth],
          [text_rendering: :pixelated],
          [dpi: 0],
          [zoom: -1],
          [max_depth: 0],
          [languages: [nil]],
          [font_dirs: [<<255>>]],
          [export_area_page: true],
          [export_id: "x", export_area_drawing: true]
        ] do
      assert {:error, :invalid_options} = Resvg.render(svg(@red), opts)
    end
  end

  test "legacy XML declarations, explicit depth and modern defaults" do
    xml = "<!DOCTYPE svg>" <> svg(@red)
    assert {:ok, _} = Resvg.svg_string_to_png_binary(xml)
    assert {:error, :invalid_svg} = Resvg.render(xml)
    nested = svg("<g><g><g>#{@red}</g></g></g>")
    assert {:error, :invalid_svg} = Resvg.render(nested, max_depth: 2)
    assert {:ok, _} = Resvg.render(nested, max_depth: 6)
  end

  @tag :tmp_dir
  test "relative images resolve only under a trusted root", %{tmp_dir: dir} do
    root = Path.join(dir, "icons")
    File.mkdir!(root)
    input = Path.join(root, "icon.svg")
    output = Path.join(dir, "result.png")
    {:ok, png} = Resvg.render(svg(@red))
    File.write!(Path.join(root, "dot.png"), png)
    File.write!(Path.join(dir, "outside.png"), png)
    image = fn path -> svg(~s|<image href="#{path}" width="1" height="1"/>|) end
    File.write!(input, image.("dot.png"))
    assert {:error, :external_image} = Resvg.render_file(input)
    assert {:ok, ^png} = Resvg.render_file(input, resources_dir: root)
    assert :ok = Resvg.svg_to_png(input, output)
    assert File.read!(output) == png

    for path <- [
          "../outside.png",
          Path.join(dir, "outside.png"),
          "https://example.invalid/",
          "absent"
        ] do
      assert {:error, :external_image} = Resvg.render(image.(path), resources_dir: root)
    end

    assert {:ok, ^png} =
             Resvg.render(image.("../outside.png"), resources_dir: root, resources_root: dir)

    assert {:error, :external_image} =
             Resvg.render(image.("dot.png"),
               resources_dir: root,
               resources_root: Path.join(dir, "missing")
             )

    assert {:error, :invalid_options} = Resvg.render(image.("dot.png"), resources_root: dir)

    assert Resvg.render(image.("https://example.invalid/"), skip_missing_images: true) ==
             Resvg.render(svg(""))

    if match?({:unix, _}, :os.type()) do
      File.ln_s!("../outside.png", Path.join(root, "link.png"))
      assert {:error, :external_image} = Resvg.render(image.("link.png"), resources_dir: root)
    end

    File.write!(Path.join(root, "nested.svgz"), :zlib.gzip(svg(@red)))
    assert {:ok, ^png} = Resvg.render(image.("nested.svgz"), resources_dir: root)
  end

  test "loads and reuses faces by directory, file, family, bytes and handle" do
    opts = [skip_system_fonts: true, font_files: [@font]]
    assert {:ok, []} = Resvg.list_fonts(skip_system_fonts: true)
    assert {:ok, [face]} = Resvg.list_fonts(opts)
    assert String.starts_with?(face, @font <> ": ")
    assert face =~ "Triangle"

    assert {:ok, [^face]} =
             Resvg.list_fonts(skip_system_fonts: true, font_dirs: [Path.dirname(@font)])

    assert {:ok, db} = Resvg.init_fontdb(opts)
    assert {:ok, [^face]} = Resvg.list_fonts(fontdb: db)
    assert {:ok, mem} = Resvg.font_database([File.read!(@font)])
    assert {:ok, [memory_face]} = Resvg.list_fonts(fontdb: mem)
    assert memory_face =~ "Triangle"
    text = svg(~s|<text id="t" y="9">A</text>|, 10, 10)
    assert {:ok, %{width: 6.0}} = Resvg.bounds(text, "t", fontdb: db, font_size: 10)
    assert {:ok, png} = Resvg.render(text, opts)
    assert {:ok, ^png} = Resvg.svg_string_to_png_binary(text, fontdb: db, font_files: ["ignored"])
    assert {:ok, ^png} = Resvg.render(text, fonts: mem)
    assert {:ok, ^png} = Resvg.render(text, opts ++ [font_family: "Triangle"])

    for {key, family} <- [
          serif_family: "serif",
          sans_serif_family: "sans-serif",
          monospace_family: "monospace",
          cursive_family: "cursive",
          fantasy_family: "fantasy"
        ] do
      styled = String.replace(text, "<text ", ~s|<text font-family="#{family}" |)

      assert {:ok, ^png} =
               Resvg.render(
                 styled,
                 (opts ++ [{:serif_family, "missing"}, {key, "Triangle"}]) |> Keyword.new()
               )
    end

    assert {:error, msg} = Resvg.init_fontdb(font_files: ["missing"])
    assert msg =~ "Error loading font file"
    assert {:error, :invalid_fonts} = Resvg.render(text, font_files: ["missing"])
  end

  @tag :tmp_dir
  test "top-level, recursive and drawing bounds and transformed element export", %{tmp_dir: dir} do
    group =
      ~s|<g id="g" transform="translate(2 3) scale(2)"><rect id="r" width="1" height="1" fill="red"/></g>|

    input = svg(group, 8, 8)
    path = Path.join(dir, "named.svg")
    File.write!(path, input)
    assert [%Resvg.Native.Node{id: "g"}] = Resvg.query_all(path)

    assert {:ok, [%{id: "g"}, %{id: "r", x: 2.0, y: 3.0, width: 2.0, height: 2.0}]} =
             Resvg.nodes(input)

    assert {:ok, %{x: 2.0, y: 3.0, width: 2.0, height: 2.0}} = Resvg.drawing_bounds(input)
    assert Resvg.query_bbox(path) == Resvg.drawing_bounds(input)
    both = svg(group <> ~s|<rect width="1" height="1" fill="blue"/>|, 8, 8)

    assert Resvg.render(both, export_id: "r", export_area_page: true, zoom: 2) ==
             Resvg.render(input, zoom: 2)

    assert Resvg.render(both, export_id: "r", width: 5) == Resvg.render(svg(@red), width: 5)
    assert Resvg.render(input, export_area_drawing: true) == Resvg.render(svg(@red), zoom: 2)
    assert {:error, :node_not_found} = Resvg.render(input, export_id: "missing")
    assert {:ok, nil} = Resvg.drawing_bounds(svg(""))
    assert {:error, :empty_drawing} = Resvg.render(svg(""), export_area_drawing: true)
  end

  test "linear-light gradients and masks, plus-lighter blending and SVG 2 symbols" do
    gradient =
      ~s|<linearGradient id="g" color-interpolation="linearRGB"><stop/><stop offset="1" stop-color="white"/></linearGradient><rect width="1" height="1" fill="url(#g)"/>|

    assert <<v, v, v, 255>> = pixel(gradient)
    assert v in 187..189

    mask =
      ~s|<mask id="m" color-interpolation="linearRGB"><rect width="1" height="1" fill="#808080"/></mask><rect width="1" height="1" mask="url(#m)"/>|

    assert <<0, 0, 0, a>> = pixel(mask)
    assert a in 54..56

    assert pixel(
             @red <>
               ~s|<rect style="mix-blend-mode:plus-lighter" width="1" height="1" fill="blue"/>|
           ) == <<255, 0, 255, 255>>

    assert pixel(~s|<symbol id="dot" width="1" height="1">#{@red}</symbol><use href="#dot"/>|) ==
             <<255, 0, 0, 255>>
  end

  test "pathLength scales both dashes and their offset" do
    line = fn attrs -> svg(~s|<path d="M0 1H20" stroke="red" #{attrs}/>|, 20, 4) end
    scaled = line.(~s|pathLength="10" stroke-dasharray="3 2" stroke-dashoffset="1"|)
    actual = line.(~s|stroke-dasharray="6 4" stroke-dashoffset="2"|)
    assert {:ok, png} = Resvg.render(scaled)
    assert {:ok, ^png} = Resvg.render(actual)
    refute {:ok, png} == Resvg.render(svg("", 20, 4))
  end

  test "textPath geometry and text in embedded SVGs use the supplied font database" do
    {:ok, db} = Resvg.init_fontdb(font_files: [@font], skip_system_fonts: true)

    text =
      svg(
        ~s|<text font-size="10" font-weight="425"><textPath path="M2 9H20">A</textPath></text>|,
        20,
        10
      )

    assert {:ok, %{width: width}} = Resvg.drawing_bounds(text, fontdb: db)
    assert_in_delta width, 6, 0.01

    nested =
      svg(
        ~s|<image width="20" height="10" href="data:image/svg+xml;base64,#{Base.encode64(text)}"/>|,
        20,
        10
      )

    assert {:ok, rendered} = Resvg.render(text, fontdb: db)
    assert {:ok, ^rendered} = Resvg.render(nested, fontdb: db)
    refute {:ok, rendered} == Resvg.render(nested, fonts: :none)
  end
end
