defmodule ElixirResvgTest do
  use ExUnit.Case, async: true
  doctest ElixirResvg

  defp svg(body, width \\ 20, height \\ 10) do
    ~s|<svg xmlns="http://www.w3.org/2000/svg" width="#{width}" height="#{height}">#{body}</svg>|
  end

  defp size({:ok, <<137, "PNG\r\n", 26, 10, 13::32, "IHDR", w::32, h::32, _::binary>>}),
    do: {w, h}

  # The first pixel has no neighbours, so all PNG filters give the same RGBA.
  defp pixel(<<_header::binary-size(33), n::32, "IDAT", stream::binary-size(n), _::binary>>) do
    <<_filter, rgba::binary-size(4)>> = :zlib.uncompress(stream)
    rgba
  end

  test "writes a red pixel and preserves it through an embedded PNG" do
    input = svg(~s|<rect width="1" height="1" fill="red"/>|, 1, 1)
    assert {:ok, png} = ElixirResvg.render(input)
    assert pixel(png) == <<255, 0, 0, 255>>
    image = ~s|<image width="1" height="1" href="data:image/png;base64,#{Base.encode64(png)}"/>|
    assert {:ok, embedded} = ElixirResvg.render(svg(image, 1, 1))
    assert pixel(embedded) == pixel(png)
    assert {:ok, blank} = ElixirResvg.render(svg("", 1, 1))
    assert pixel(blank) == <<0, 0, 0, 0>>
  end

  test "returns straight RGBA in row order, including transparent pixels" do
    input =
      svg(
        """
        <rect width="1" height="1" fill="red" fill-opacity="0.5"/>
        <rect x="1" width="1" height="1" fill="lime"/>
        <rect y="1" width="1" height="1" fill="blue"/>
        """,
        2,
        2
      )

    assert {:ok, %{width: 2, height: 2, data: data}} =
             Task.async(fn -> ElixirResvg.render_rgba(input) end) |> Task.await()

    assert data == <<255, 0, 0, 128, 0, 255, 0, 255, 0, 0, 255, 255, 0, 0, 0, 0>>
  end

  test "matches PNG channels, element sizing, backgrounds and canvas limits" do
    input = svg(~s|<rect id="r" x="3" width="2" height="2" fill="#bc7633" opacity="0.4"/>|)
    options = [export_id: "r", width: 1]
    assert {:ok, png} = ElixirResvg.render(input, options)
    assert {:ok, %{width: 1, height: 1, data: data}} = ElixirResvg.render_rgba(input, options)
    assert data == pixel(png)

    assert {:ok, %{width: 9, height: 5, data: pixels}} =
             ElixirResvg.render_rgba(:zlib.gzip(svg("")), width: 9, background: "#112233")

    assert pixels == :binary.copy(<<17, 34, 51, 255>>, 45)
    assert {:error, :image_too_large} = ElixirResvg.render_rgba(input, max_pixels: 199)

    assert {:error, :external_image} =
             ElixirResvg.render_rgba(svg(~s|<image href="test.png" width="1" height="1"/>|))
  end

  test "scales proportionally and fits inside the more restrictive dimension" do
    image = svg("")
    assert size(ElixirResvg.render(image)) == {20, 10}
    assert size(ElixirResvg.render(image, width: 9)) == {9, 5}
    assert size(ElixirResvg.render(image, height: 8)) == {16, 8}
    assert size(ElixirResvg.render(image, width: 50, height: 5)) == {10, 5}
    assert size(ElixirResvg.render(image, width: 1, height: 4)) == {1, 1}
  end

  test "limits the final canvas before allocation" do
    assert size(ElixirResvg.render(svg(""), max_pixels: 200)) == {20, 10}
    assert {:error, :image_too_large} = ElixirResvg.render(svg(""), max_pixels: 199)
    assert {:error, :image_too_large} = ElixirResvg.render(svg("", 4097, 4096))
    assert {:error, :image_too_large} = ElixirResvg.render(svg("", 1, 32769))
    assert size(ElixirResvg.render(svg("", 1, 32768))) == {1, 32768}
    assert size(ElixirResvg.render(svg("", 50000, 50000), width: 2)) == {2, 2}
  end

  @tag :tmp_dir
  test "file rendering returns the same PNG and propagates file errors", %{tmp_dir: dir} do
    path = Path.join(dir, "test.svg")
    assert {:error, :enoent} = ElixirResvg.render_file(path)
    File.write!(path, svg(""))
    assert size(ElixirResvg.render_file(path, width: 4)) == {4, 2}
    assert ElixirResvg.render_file(path) == ElixirResvg.render(svg(""))
  end

  test "returns transformed bounds including stroke and distinguishes missing IDs" do
    image =
      svg("""
      <g transform="translate(3 4)">
        <rect id="r" x="2" y="3" width="10" height="5" stroke="red" stroke-width="2"/>
      </g>
      """)

    assert {:ok, %{x: 4.0, y: 6.0, width: 12.0, height: 7.0}} = ElixirResvg.bounds(image, "r")
    assert {:ok, nil} = ElixirResvg.bounds(image, "missing")

    for id <- [nil, "", <<255>>],
        do: assert({:error, :invalid_id} = ElixirResvg.bounds(image, id))
  end

  test "shares supplied fonts across processes without falling back to the host" do
    # Original test font made with FontTools. Its only glyph is a 600 x 800 triangle.
    font = File.read!(Path.join(__DIR__, "fixtures/triangle.ttf"))
    assert {:ok, fonts} = ElixirResvg.font_database([font])
    assert is_reference(fonts)
    text = svg(~s|<text x="2" y="9" id="t" font-size="10">A</text>|)
    assert {:ok, nil} = ElixirResvg.bounds(text, "t", fonts: :none)
    assert {:ok, empty} = ElixirResvg.font_database([])
    assert {:ok, nil} = ElixirResvg.bounds(text, "t", fonts: empty)
    assert {:ok, %{width: 6.0, height: 8.0}} = ElixirResvg.bounds(text, "t", fonts: fonts)
    assert {:ok, rendered} = ElixirResvg.render(text, fonts: fonts)
    refute {:ok, rendered} == ElixirResvg.render(text, fonts: :none)

    for result <- Task.async_stream(1..8, fn _ -> ElixirResvg.render(text, fonts: fonts) end) do
      assert {:ok, {:ok, ^rendered}} = result
    end
  end

  test "rejects malformed SVG, invalid XML and invalid UTF-8" do
    for input <- [nil, "", "<svg>", "<html/>", "<!DOCTYPE svg>" <> svg("")] do
      assert {:error, :invalid_svg} = ElixirResvg.render(input)
      assert {:error, :invalid_svg} = ElixirResvg.bounds(input, "a")
    end

    assert {:error, :invalid_encoding} = ElixirResvg.render(<<255>>)
  end

  test "rejects external image references for measurement and rendering" do
    for href <- ["image.png", "file:///absent.png", "https://example.invalid/img.png"] do
      image = svg(~s|<image href="#{href}" width="1" height="1"/>|)
      assert {:error, :external_image} = ElixirResvg.render(image)
      assert {:error, :external_image} = ElixirResvg.bounds(image, "a")
    end
  end

  test "rejects bad font input and unrelated references" do
    for data <- [nil, [123], ["bad"], ["bad" | nil]] do
      assert {:error, :invalid_fonts} = ElixirResvg.font_database(data)
    end

    assert {:error, :invalid_fonts} = ElixirResvg.render(svg(""), fonts: make_ref())
  end

  test "rejects invalid options before calling Rust" do
    for opts <- [
          nil,
          %{},
          [:bad],
          [width: 1, width: 2],
          [width: 0],
          [height: -1],
          [width: 1.5],
          [width: 4_294_967_296],
          [max_pixels: 0],
          [fonts: :all],
          [other: true]
        ] do
      assert {:error, :invalid_options} = ElixirResvg.render(svg(""), opts)
      assert {:error, :invalid_options} = ElixirResvg.render_rgba(svg(""), opts)
    end

    assert {:error, :invalid_options} = ElixirResvg.bounds(svg(""), "r", width: 2)
  end
end
