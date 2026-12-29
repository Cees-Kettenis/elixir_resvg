defmodule ElixirResvg.CanvasTest do
  use ExUnit.Case, async: true

  alias ElixirResvg.Canvas

  test "rejects invalid sizes and unrelated or duplicate options" do
    for opts <- [
          [:invalid],
          [format: :jpg],
          [fonts: :none],
          [width: 1],
          [max_pixels: 0],
          [format: :png, format: :rgba],
          [background: false]
        ] do
      assert {:error, :invalid_options} = Canvas.render(1, 1, [], opts)
    end

    for size <- [0, -1, 1.5, nil, 4_294_967_296] do
      assert {:error, :invalid_options} = Canvas.render(size, 1, [])
      assert {:error, :invalid_options} = Canvas.render(1, size, [])
    end
  end

  doctest Canvas

  @red {255, 0, 0, 255}
  @blue {0, 0, 255, 255}
  @unit [{:rect, 0, 0, 1, 1}]

  test "matches SVG output for filled and stroked curves with a hole" do
    path = [
      {:move_to, 2, 2},
      {:line_to, 8, 2},
      {:quad_to, 12, 2, 12, 6},
      {:cubic_to, 12, 12, 2, 12, 2, 8},
      :close,
      {:rect, 4, 4, 2, 2}
    ]

    svg =
      ~s|<svg width="16" height="16"><path d="M2 2 L8 2 Q12 2 12 6 C12 12 2 12 2 8 Z M4 4 h2 v2 h-2 Z" fill="red" fill-rule="evenodd" stroke="blue" stroke-width="1.5"/></svg>|

    commands = [{:fill, path, @red, :even_odd}, {:stroke, path, @blue, 1.5}]
    assert {:ok, png} = ElixirResvg.render(svg, background: "white")
    assert {:ok, ^png} = Canvas.render(16, 16, commands, background: "white")
    assert {:ok, rgba} = ElixirResvg.render_rgba(svg)
    assert {:ok, ^rgba} = Canvas.render(16, 16, commands, format: :rgba)
  end

  test "nested clips intersect, transforms compose and following commands restore state" do
    fill = {:fill, [{:rect, 0, 0, 5, 1}], @red, :nonzero}
    inner = {:clip, [{:rect, 1, 0, 3, 1}], :nonzero, [fill]}
    outer = {:clip, [{:rect, 0, 0, 2, 1}], :nonzero, [inner]}
    scaled = {:transform, {2, 0, 0, 1, 0, 0}, [outer]}
    commands = [{:transform, {1, 0, 0, 1, 1, 0}, [scaled]}, {:fill, @unit, @blue, :nonzero}]
    assert {:ok, %{data: data}} = Canvas.render(6, 1, commands, format: :rgba)
    assert data == <<0, 0, 255, 255, 0::64, 255, 0, 0, 255, 255, 0, 0, 255, 0::32>>
  end

  test "images accept straight RGBA from another process and preserve alpha" do
    fill = {:fill, @unit, {255, 0, 0, 128}, :nonzero}

    assert {:ok, image} =
             Task.async(fn -> Canvas.render(1, 1, [fill], format: :rgba) end) |> Task.await()

    assert image == %{width: 1, height: 1, data: <<255, 0, 0, 128>>}

    for quality <- [:nearest, :bilinear, :bicubic] do
      commands = [{:transform, {1, 0, 0, 1, 1, 0}, [{:image, image, quality}]}]

      assert {:ok, %{data: <<0::32, 255, 0, 0, 128>>}} =
               Canvas.render(2, 1, commands, format: :rgba)
    end

    assert {:ok, %{data: <<255, 127, 127, 255>>}} =
             Canvas.render(1, 1, [{:image, image, :nearest}],
               background: "white",
               format: :rgba
             )
  end

  test "validates background, canvas and image dimensions before allocating pixels" do
    assert {:error, :invalid_background} = Canvas.render(1, 1, [], background: "bogus")
    assert {:error, :image_too_large} = Canvas.render(32769, 1, [])
    assert {:error, :image_too_large} = Canvas.render(1, 2, [], max_pixels: 1)
    image = %{width: 2, height: 1, data: <<0::64>>}

    assert {:error, :image_too_large} =
             Canvas.render(1, 1, [{:image, image, :nearest}], max_pixels: 1)

    assert {:ok, %{data: <<0::32>>}} = Canvas.render(1, 1, [], max_pixels: 1, format: :rgba)
  end

  test "malformed commands, improper lists and excessive nesting return errors" do
    nested = Enum.reduce(1..128, [], fn _, acc -> [{:transform, {1, 0, 0, 1, 0, 0}, acc}] end)
    assert {:ok, _} = Canvas.render(1, 1, nested)

    for bad <- [
          nil,
          [:unknown],
          [{:fill, @unit, @red, :nonzero} | :bad],
          [{:fill, [], @red, :nonzero}],
          [{:fill, @unit, {256, 0, 0, 255}, :nonzero}],
          [{:stroke, @unit, @blue, -1}],
          [{:fill, [{:line_to, 1, 1}], @blue, :even_odd}],
          [{:clip, [{:rect, 1, 2, -3, 4}], :nonzero, []}],
          [{:transform, {1, 2, 2, 4, 0, 0}, []}],
          [{:transform, {1, 0, 0, 1, 0, 0}, nested}],
          [{:image, %{width: 1, height: 1, data: <<0, 0, 0>>}, :nearest}]
        ] do
      assert {:error, :invalid_command} = Canvas.render(1, 1, bad)
    end
  end
end
