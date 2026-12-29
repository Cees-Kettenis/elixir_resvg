defmodule ElixirResvg.ResourcesTest do
  use ExUnit.Case, async: true

  alias ElixirResvg.{Canvas, Image}

  @svg ~s|<svg width="3" height="1"><rect id="a" width="1" height="1" fill="red"/><rect x="1" width="1" height="1" fill="blue" fill-opacity="0.5"/></svg>|

  test "font binaries take family mappings without admitting filesystem options" do
    font = File.read!(Path.join(__DIR__, "fixtures/triangle.ttf"))
    # Give our fixture a second family with a wider advance. A single font
    # would also pass if the renderer silently fell back to the first face.
    [_, <<_checksum::32, offset::32, _::binary>>] = :binary.split(font, "hmtx")
    <<prefix::binary-size(^offset), 600::16, rest::binary>> = font

    wider =
      <<prefix::binary, 800::16, rest::binary>>
      |> :binary.replace("Triangle", "TriOther", [:global])
      |> :binary.replace(
        :unicode.characters_to_binary("Triangle", :utf8, :utf16),
        :unicode.characters_to_binary("TriOther", :utf8, :utf16),
        [:global]
      )

    data = [font, wider]

    svg =
      ~s|<svg width="20" height="20"><text id="t" x="2" y="9" font-family="sans-serif" font-size="10">AA</text></svg>|

    for {family, width} <- [{"Triangle", 12.0}, {"TriOther", 14.0}] do
      assert {:ok, db} = ElixirResvg.font_database(data, sans_serif_family: family)
      assert {:ok, %{width: ^width, height: 8.0}} = ElixirResvg.bounds(svg, "t", fonts: db)
      assert {:ok, faces} = ElixirResvg.list_fonts(fontdb: db)
      assert Enum.all?(faces, &String.contains?(&1, "<memory>"))
    end

    for opts <- [
          [font_dirs: ["."]],
          [font_files: ["x"]],
          [skip_system_fonts: false],
          [monospace_family: ""],
          [serif_family: "a", serif_family: "b"]
        ] do
      assert {:error, :invalid_options} = ElixirResvg.font_database(data, opts)
    end
  end

  test "rejects unrelated references and invalid options before drawing" do
    assert {:error, :invalid_svg} = ElixirResvg.render(make_ref())
    assert {:error, :invalid_svg} = ElixirResvg.parse(nil)
    assert {:error, :invalid_options} = ElixirResvg.parse(@svg, background: "red")
    assert {:error, :invalid_options} = ElixirResvg.render_rgb(@svg, max_pixels: 0)
    assert {:error, :invalid_options} = Image.decode("png", width: 1)
  end

  test "a parsed tree can cross process boundaries and be measured or rendered repeatedly" do
    assert {:ok, doc} =
             Task.async(fn -> ElixirResvg.parse(:zlib.gzip(@svg), fonts: :none) end)
             |> Task.await()

    assert ElixirResvg.nodes(doc) == ElixirResvg.nodes(@svg)
    assert ElixirResvg.bounds(doc, "a") == ElixirResvg.bounds(@svg, "a")
    assert ElixirResvg.drawing_bounds(doc) == ElixirResvg.drawing_bounds(@svg)

    for opts <- [
          [],
          [width: 6],
          [height: 4, background: "white"],
          [export_id: "a"],
          [export_area_drawing: true]
        ] do
      assert {:ok, png} = ElixirResvg.render(@svg, opts)
      assert {:ok, ^png} = ElixirResvg.render(doc, opts)
      assert ElixirResvg.render_rgba(doc, opts) == ElixirResvg.render_rgba(@svg, opts)
    end

    assert {:error, :image_too_large} = ElixirResvg.render(doc, max_pixels: 2)
    assert {:error, :invalid_options} = ElixirResvg.render(doc, dpi: 72)
    assert {:error, :invalid_options} = ElixirResvg.bounds(doc, "a", fonts: :none)
    assert {:error, :invalid_options} = ElixirResvg.nodes(doc, resources_dir: ".")
    assert {:error, :invalid_svg} = ElixirResvg.parse("bad")

    assert {:error, :external_image} =
             ElixirResvg.parse(~s|<svg width="1" height="1"><image href="bad.png"/></svg>|)
  end

  @tag :tmp_dir
  test "parsed external resources use the approved snapshot", %{tmp_dir: dir} do
    path = Path.join(dir, "a.png")
    {:ok, png} = ElixirResvg.render(@svg)
    File.write!(path, png)
    svg = ~s|<svg width="3" height="1"><image href="a.png" width="3" height="1"/></svg>|
    assert {:ok, doc} = ElixirResvg.parse(svg, resources_dir: dir)
    File.rm!(path)
    assert {:ok, ^png} = ElixirResvg.render(doc)
  end

  test "separate channel planes agree with RGBA and omit opaque alpha" do
    assert {:ok, doc} = ElixirResvg.parse(@svg)
    assert {:ok, planes} = ElixirResvg.render_rgb(doc)

    assert planes == %{
             width: 3,
             height: 1,
             rgb: <<255, 0, 0, 0, 0, 255, 0, 0, 0>>,
             alpha: <<255, 128, 0>>
           }

    assert {:ok, %{alpha: nil}} = ElixirResvg.render_rgb(@svg, background: "white")
    assert {:ok, img} = Image.from_pixels(planes)
    assert {:ok, ^planes} = Image.convert(img, :rgb)
    assert {:ok, ^planes} = Canvas.render(3, 1, [{:image, img, :nearest}], format: :rgb)
    assert {:ok, native} = ElixirResvg.render_image(doc)
    assert Image.convert(native, :rgba) == ElixirResvg.render_rgba(@svg)
    assert Image.convert(native, :png) == ElixirResvg.render(@svg)
    assert {:error, :image_too_large} = ElixirResvg.render_rgb(@svg, max_pixels: 2)
  end

  test "PNG and native images can be shared and painted repeatedly" do
    {:ok, png} = ElixirResvg.render(@svg)
    {:ok, image} = Image.decode(png)
    assert %Image{width: 3, height: 1} = image

    for result <-
          Task.async_stream(1..8, fn _ -> Canvas.render(3, 1, [{:image, image, :nearest}]) end) do
      assert {:ok, {:ok, ^png}} = result
    end

    assert {:ok, rgba} = Image.convert(image, :rgba)
    assert {:ok, imported} = Image.from_pixels(rgba)
    assert {:ok, ^png} = Image.convert(imported, :png)
    assert {:error, :image_too_large} = Image.decode(png, max_pixels: 2)

    assert {:error, :image_too_large} =
             Canvas.render(1, 1, [{:image, image, :nearest}], max_pixels: 1)

    assert {:error, :invalid_image} = Image.convert(%{image | width: 1}, :rgb)
    assert {:error, :invalid_image} = Image.convert(%{image | resource: make_ref()}, :rgb)
  end

  test "resize, crop, mask and source-over compositing leave the original intact" do
    {:ok, image} = Canvas.render(1, 1, [], format: :image, background: "red")
    assert {:ok, large} = Image.resize(image, 3, 2, sampling: :nearest)
    assert {:ok, row} = Image.crop(large, {1, 1, 2, 1})
    assert {:ok, masked} = Image.apply_mask(row, <<0, 128>>)
    assert {:ok, %{data: <<0::32, 255, 0, 0, 128>>}} = Image.convert(masked, :rgba)

    assert {:ok, masked_again} = Image.apply_mask(row, masked)
    assert Image.convert(masked, :rgba) == Image.convert(masked_again, :rgba)

    {:ok, base} = Canvas.render(2, 1, [], format: :image, background: "white")
    assert {:ok, result} = Image.composite(base, masked, {-1, 0})

    assert {:ok, %{rgb: <<255, 127, 127, 255, 255, 255>>, alpha: nil}} =
             Image.convert(result, :rgb)

    assert {:ok, %{rgb: <<255, 255, 255, 255, 255, 255>>}} = Image.convert(base, :rgb)
    assert {:ok, %{alpha: nil}} = Image.convert(row, :rgb)
    assert {:error, :invalid_image} = Image.apply_mask(row, <<0>>)
    assert {:error, :invalid_image} = Image.apply_mask(row, image)
    assert {:error, :image_too_large} = Image.resize(image, 3, 2, max_pixels: 5)
    assert {:error, :invalid_options} = Image.resize(image, 2, 2, sampling: :bad)
    assert {:error, :invalid_options} = Image.crop(large, {2, 1, 2, 1})
    assert {:error, :invalid_options} = Image.crop(large, {0, 0, 0, 1})
  end

  test "JPEG input is bounded and malformed images are rejected" do
    # Synthetic 2x1 white image generated with ImageMagick.
    jpeg =
      Base.decode64!(
        "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAMCAgICAgMCAgIDAwMDBAYEBAQEBAgGBgUGCQgKCgkICQkKDA8MCgsOCwkJDRENDg8QEBEQCgwSExIQEw8QEBD/2wBDAQMDAwQDBAgEBAgQCwkLEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBD/wAARCAABAAIDAREAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AVMH/2Q=="
      )

    assert {:ok, image} = Image.decode(jpeg)

    assert {:ok, %{width: 2, height: 1, rgb: <<255, 255, 255, 255, 255, 255>>, alpha: nil}} =
             Image.convert(image, :rgb)

    assert {:error, :image_too_large} = Image.decode(jpeg, max_pixels: 1)

    for bad <- ["bad", <<255, 216>>, <<137, "PNG">>] do
      assert {:error, :invalid_image} = Image.decode(bad)
    end

    for bad <- [
          %{},
          %{width: 1, height: 2, rgb: <<0::48>>, alpha: <<0>>},
          %{width: 1, height: 1, data: <<0>>}
        ] do
      assert {:error, :invalid_image} = Image.from_pixels(bad)
    end
  end

  test "prepared paths work for fills, strokes and clips" do
    segments = [{:rect, 1, 1, 4, 4}]
    {:ok, ref} = Canvas.prepare_path(segments)

    render = fn path ->
      Canvas.render(8, 8, [
        {:clip, path, :even_odd, [{:fill, path, {255, 0, 0, 255}, :nonzero}]},
        {:stroke, path, {0, 0, 0, 255}, 1}
      ])
    end

    assert {:ok, png} = render.(segments)
    assert {:ok, ^png} = render.(ref)
    assert {:error, :invalid_command} = Canvas.prepare_path([:close])
    assert {:error, :invalid_command} = render.(make_ref())
  end

  test "a shared glyph stays deterministic when renderers use different colors concurrently" do
    assert {:ok, glyph} = Canvas.prepare_path([{:rect, 0, 0, 1, 1}])

    draw = fn i ->
      command = {:glyph, glyph, {1, 0, 0, 1, 0, 0}, {i, 0, 0, 255}}
      assert {:ok, %{data: <<^i, 0, 0, 255>>}} = Canvas.render(1, 1, [command], format: :rgba)
      :ok
    end

    for result <- Task.async_stream(0..31, draw, max_concurrency: 4),
        do: assert(result == {:ok, :ok})
  end

  test "glyph reuse respects scale, phase, paint, clipping and off-canvas edges" do
    path = [{:move_to, 0, 1}, {:quad_to, 3, 9, 5, 0}, {:line_to, 3, 1}, :close]
    {:ok, ref} = Canvas.prepare_path(path)

    for x <- [0, 3, 1.25, 2.25, -0.25, 10.75],
        scale <- [1, 1.2],
        color <- [{255, 0, 0, 255}, {13, 125, 210, 127}] do
      matrix = {scale, 0, 0, scale, x, 1}
      expected = [{:transform, matrix, [{:fill, path, color, :nonzero}]}]
      assert {:ok, png} = Canvas.render(16, 16, expected, background: "white")

      assert {:ok, ^png} =
               Canvas.render(16, 16, [{:glyph, ref, matrix, color}], background: "white")
    end

    glyph = {:glyph, ref, {1, 0, 0, 1, 0, 0}, {0, 0, 0, 255}}
    clip = {:clip, [{:rect, 8, 8, 4, 4}], :nonzero, [glyph]}
    assert Canvas.render(16, 16, [clip]) == Canvas.render(16, 16, [])
  end
end
