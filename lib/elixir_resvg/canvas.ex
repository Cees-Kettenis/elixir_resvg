defmodule ElixirResvg.Canvas do
  @moduledoc """
  Draws a list of commands directly onto a pixel canvas with tiny-skia.
  No SVG markup, font lookup or file access is involved.

  Coordinates start at the top left, in pixels. Positive y points down.
  Supply glyphs as paths and images as native images or raw pixel maps.
  Commands run in order in one native call on a dirty CPU scheduler.
  """

  alias ElixirResvg.{Native, Options}

  @type color :: {byte(), byte(), byte(), byte()}
  @type matrix :: {number(), number(), number(), number(), number(), number()}
  @type rule :: :nonzero | :even_odd
  @type segment ::
          {:move_to, number(), number()}
          | {:line_to, number(), number()}
          | {:quad_to, number(), number(), number(), number()}
          | {:cubic_to, number(), number(), number(), number(), number(), number()}
          | {:rect, number(), number(), number(), number()}
          | :close
  @opaque prepared_path :: reference()
  @type path :: [segment(), ...] | prepared_path()
  @type command ::
          {:glyph, prepared_path(), matrix(), color()}
          | {:fill, path(), color(), rule()}
          | {:stroke, path(), color(), number()}
          | {:image, ElixirResvg.rgba() | ElixirResvg.rgb() | ElixirResvg.Image.t(),
             ElixirResvg.Image.sampling()}
          | {:transform, matrix(), [command()]}
          | {:clip, path(), rule(), [command()]}
  @type options :: [
          format: :png | :rgba | :rgb | :image,
          background: String.t(),
          max_pixels: pos_integer()
        ]

  @doc """
  Prepares path segments once for repeated fills, strokes, clips or glyphs.

  Use `{:glyph, path, matrix, color}` to reuse small rasterized glyphs at
  matching scales, fractional positions and colors. The cache belongs to
  the path and holds up to four placements of at most 64 by 64 pixels.
  """
  @spec prepare_path([segment(), ...]) ::
          {:ok, prepared_path()} | {:error, :invalid_command | :canvas_unavailable}
  def prepare_path(segments) do
    Native.prepare_path(segments)
  catch
    :error, :nif_not_loaded -> {:error, :canvas_unavailable}
  end

  @doc """
  Renders a canvas of exactly `width` by `height` pixels.

  Returns PNG bytes by default. Set `format: :rgba` to get a map with
  `:width`, `:height` and straight-alpha `:data`. The background defaults
  to transparent. Choose `:rgb` for separate RGB and alpha planes or `:image`
  for a reusable `ElixirResvg.Image`. The `:max_pixels` limit applies to the canvas and each image.

      iex> fill = {:fill, [{:rect, 0, 0, 1, 1}], {255, 0, 0, 255}, :nonzero}
      iex> ElixirResvg.Canvas.render(1, 1, [fill], format: :rgba)
      {:ok, %{width: 1, height: 1, data: <<255, 0, 0, 255>>}}

  See the [drawing commands](rendering.html#draw-without-svg) for path,
  transformation and clipping examples.
  """
  @spec render(pos_integer(), pos_integer(), [command()], options()) ::
          {:ok, binary() | ElixirResvg.rgba() | ElixirResvg.rgb() | ElixirResvg.Image.t()}
          | {:error, ElixirResvg.error() | :invalid_command | :canvas_unavailable}
  def render(width, height, commands, options \\ []) do
    with true <- Keyword.keyword?(options),
         {:ok, opts} <- Keyword.validate(options, [:background, :max_pixels, format: :png]),
         {format, settings} when format in [:png, :rgba, :rgb, :image] <-
           Keyword.pop!(opts, :format),
         {:ok, output} <- Options.prepare([width: width, height: height] ++ settings, :render) do
      draw(output, commands, format)
    else
      _ -> {:error, :invalid_options}
    end
  end

  defp draw(%{width: w, height: h} = opts, commands, format) do
    Native.draw(w, h, commands, opts.background, opts.max_pixels, format)
  catch
    :error, :nif_not_loaded -> {:error, :canvas_unavailable}
  end
end
