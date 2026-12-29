defmodule ElixirResvg do
  @moduledoc """
  Renders SVG and SVGZ binaries to PNG or RGBA and measures elements in SVG coordinates.

  For paths, pixel images and clipping commands, see `ElixirResvg.Canvas`.

  Start with `render/2` for a binary or `render_file/2` for a path. Use
  `bounds/3` to measure an element and `drawing_bounds/2` for the whole drawing.

  ## Example

      iex> svg = ~s|<svg width="8" height="4"><rect id="box" width="6" height="3"/></svg>|
      iex> {:ok, png} = ElixirResvg.render(svg, width: 80)
      iex> binary_part(png, 0, 4)
      <<137, "PNG">>
      iex> ElixirResvg.bounds(svg, "box")
      {:ok, %{x: 0.0, y: 0.0, width: 6.0, height: 3.0}}

  See the [rendering guide](rendering.html) and [resource limits](resources.html).
  """

  alias ElixirResvg.{Native, Options}

  @legacy [allow_dtd: true, skip_missing_images: true]

  @type fonts :: :system | :none | reference()
  @type png_buffer :: [0..255]
  @type png_binary :: binary()
  @opaque document :: reference()
  @type source :: binary() | document()
  @type rgb :: %{
          width: pos_integer(),
          height: pos_integer(),
          rgb: binary(),
          alpha: binary() | nil
        }
  @type rgba :: %{width: pos_integer(), height: pos_integer(), data: binary()}
  @type option :: {atom(), term()}
  @type error ::
          :invalid_svg
          | :invalid_encoding
          | :invalid_fonts
          | :invalid_options
          | :invalid_background
          | :external_image
          | :image_too_large
          | :svgz_too_large
          | :node_not_found
          | :empty_drawing
          | :allocation_failed
          | :png_encoding_failed
  @type box :: %{x: float(), y: float(), width: float(), height: float()}
  @typep result(value) :: {:ok, value} | {:error, error()}
  @typep message :: {:error, String.t()}

  @doc """
  Parses SVG or SVGZ once for repeated rendering and geometry queries.

  Pass fonts, stylesheet, DPI and file access options here. Width and height
  set the fallback viewport for documents without intrinsic dimensions.
  Subsequent calls can select an output size or export area independently.
  """
  @spec parse(binary(), Options.resvg_options()) ::
          result(document()) | {:error, :document_unavailable}
  def parse(svg, options \\ []) do
    with true <- is_binary(svg),
         {:ok, opts} <- Options.prepare(options, :parse),
         {:ok, fonts} <- Options.fonts(opts) do
      atoms(Native.parse_svg(svg, fonts, opts))
    else
      false -> {:error, :invalid_svg}
      error -> atoms(error)
    end
  end

  @doc "Renders SVG bytes or a parsed document. Set :export_id to isolate one element."
  @spec render(source(), Options.resvg_options()) :: result(png_binary())
  def render(svg, options \\ []), do: atoms(render_binary(svg, options, [], :current))

  @doc """
  Renders SVG bytes or a parsed document to straight-alpha RGBA pixels.

  Uses the same options and canvas limits as `render/2`. The data contains
  four bytes per pixel in red, green, blue, alpha order. Rows run from top
  to bottom with no padding.
  """
  @spec render_rgba(source(), Options.resvg_options()) ::
          result(rgba()) | {:error, :rgba_unavailable}
  def render_rgba(svg, options \\ []) do
    with {:ok, {width, height, data}} <- atoms(render_binary(svg, options, [], :rgba)) do
      {:ok, %{width: width, height: height, data: data}}
    end
  end

  @doc """
  Renders directly to packed RGB and a separate 8-bit alpha mask.
  Opaque output has `alpha: nil`. Both planes use top-to-bottom row order.
  """
  @spec render_rgb(source(), Options.resvg_options()) ::
          result(rgb()) | {:error, :rgb_unavailable}
  def render_rgb(svg, options \\ []), do: atoms(render_binary(svg, options, [], :rgb))

  @doc "Renders SVG bytes or a parsed document directly into a reusable native image."
  @spec render_image(source(), Options.resvg_options()) ::
          result(ElixirResvg.Image.t()) | {:error, :image_unavailable}
  def render_image(svg, options \\ []), do: atoms(render_binary(svg, options, [], :image))

  defp render_binary(svg, options, defaults, mode) do
    with {:ok, opts, fonts} <- prepare_source(svg, options, :render, defaults) do
      case mode do
        :image -> Native.render_image(svg, fonts, opts, opts)
        :rgb -> Native.render_rgb(svg, fonts, opts, opts)
        :rgba -> Native.render_rgba(svg, fonts, opts, opts)
        _ -> Native.render(svg, fonts, opts, opts, mode == :legacy)
      end
    end
  end

  @doc "Reads an SVG or SVGZ file. Provide :resources_dir explicitly to enable local images."
  @spec render_file(Path.t(), Options.resvg_options()) ::
          result(png_binary()) | {:error, File.posix()}
  def render_file(path, options \\ []) do
    with {:ok, svg} <- File.read(path), do: render(svg, options)
  end

  @doc "Returns absolute stroke bounds before scaling, or {:ok, nil} for a missing element."
  @spec bounds(source(), String.t(), Options.resvg_options()) ::
          result(box() | nil) | {:error, :invalid_id}
  def bounds(svg, id, options \\ []) do
    if is_binary(id) and id != "" and String.valid?(id) do
      atoms(measure(svg, id, options, :bounds, []))
    else
      {:error, :invalid_id}
    end
  end

  @doc "Measures the drawing, including strokes and filter regions, without rendering pixels."
  @spec drawing_bounds(source(), Options.resvg_options()) :: result(box() | nil)
  def drawing_bounds(svg, options \\ []), do: atoms(measure(svg, nil, options, :bounds, []))

  defp measure(svg, id, options, mode, defaults) do
    with {:ok, opts, fonts} <- prepare_source(svg, options, mode, defaults),
         {:ok, {x, y, width, height}} <- Native.bounds(svg, id, fonts, opts) do
      {:ok, %{x: x, y: y, width: width, height: height}}
    end
  end

  @doc "Lists named elements in drawing order, including nested elements and layer bounds."
  @spec nodes(source(), Options.resvg_options()) :: result([Native.Node.t()])
  def nodes(svg, options \\ []), do: atoms(collect(svg, options, [], true))

  defp collect(svg, options, defaults, recursive) do
    with {:ok, opts, fonts} <- prepare_source(svg, options, :query, defaults) do
      Native.nodes(svg, fonts, opts, recursive)
    end
  end

  @doc """
  Builds an in-memory font database without system fonts or filesystem access.
  Accepts generic family mappings such as `sans_serif_family: "Inter"`.
  """
  @spec font_database([binary()], Options.resvg_options()) :: result(reference())
  def font_database(data, options \\ []) do
    with true <- font_list?(data),
         {:ok, opts} <- Options.prepare(options, :families, skip_system_fonts: true) do
      atoms(Native.font_database(data, opts))
    else
      false -> {:error, :invalid_fonts}
      error -> error
    end
  end

  @doc "Builds a reusable font database from paths and family mappings for the :fontdb option."
  @spec init_fontdb(Options.resvg_options()) :: {:ok, reference()} | message()
  def init_fontdb(options \\ []) do
    result = with {:ok, opts} <- Options.prepare(options, :fonts), do: Options.fonts(opts, true)
    messages(result)
  end

  @doc "Lists font faces in a database or selected by the font options."
  @spec list_fonts(Options.resvg_options()) :: {:ok, [String.t()]} | message()
  def list_fonts(options \\ []) do
    result =
      with {:ok, opts} <- Options.prepare(options, :fonts),
           {:ok, fonts} <- Options.fonts(opts),
           do: Native.list_fonts(fonts)

    messages(result)
  end

  @doc "Writes a PNG. Relative image paths default to the input file's directory."
  @spec svg_to_png(Path.t(), Path.t(), Options.resvg_options()) :: :ok | message()
  def svg_to_png(path, output, options \\ []) do
    result =
      with {:ok, svg} <- read_svg(path),
           {:ok, png} <- render_binary(svg, options, file_defaults(path), :legacy),
           do: File.write(output, png)

    messages(result)
  end

  @doc "Renders an SVG binary directly to a PNG file."
  @spec svg_string_to_png(binary(), Path.t(), Options.resvg_options()) :: :ok | message()
  def svg_string_to_png(svg, output, options \\ []) do
    result =
      with {:ok, png} <- svg_string_to_png_binary(svg, options), do: File.write(output, png)

    messages(result)
  end

  @doc "Returns PNG bytes in a binary using the resvg_nif conventions."
  @spec svg_string_to_png_binary(binary(), Options.resvg_options()) ::
          {:ok, png_binary()} | message()
  def svg_string_to_png_binary(svg, options \\ []),
    do: messages(render_binary(svg, options, @legacy, :legacy))

  @doc "Returns a list of PNG bytes. Prefer a binary for large outputs."
  @spec svg_string_to_png_buffer(binary(), Options.resvg_options()) ::
          {:ok, png_buffer()} | message()
  def svg_string_to_png_buffer(svg, options \\ []) do
    with {:ok, png} <- svg_string_to_png_binary(svg, options), do: {:ok, :binary.bin_to_list(png)}
  end

  @doc "Returns top-level named elements from a file. Use nodes/2 for recursive queries."
  @spec query_all(Path.t(), Options.resvg_options()) :: [Native.Node.t()] | message()
  def query_all(path, options \\ []) do
    result =
      with {:ok, svg} <- read_svg(path),
           {:ok, nodes} <- collect(svg, options, file_defaults(path), false),
           do: nodes

    messages(result)
  end

  @doc "Returns drawing bounds for a file, or {:ok, nil} if the drawing is empty."
  @spec query_bbox(Path.t(), Options.resvg_options()) :: {:ok, box() | nil} | message()
  def query_bbox(path, options \\ []) do
    result =
      with {:ok, svg} <- read_svg(path),
           do: measure(svg, nil, options, :query, file_defaults(path))

    messages(result)
  end

  defp file_defaults(path), do: [{:resources_dir, Path.dirname(Path.expand(path))} | @legacy]

  defp read_svg(path) do
    case File.read(path) do
      {:error, :enoent} ->
        {:error, "Error loading svg file: No such file or directory (os error 2)"}

      {:error, reason} ->
        {:error, "Error loading svg file: #{:file.format_error(reason)}"}

      result ->
        result
    end
  end

  defp atoms({:error, reason}) when is_binary(reason), do: {:error, :invalid_fonts}
  defp atoms(result), do: result
  defp messages({:error, :invalid_background}), do: {:error, "Error background: invalid value"}

  defp messages({:error, reason}) when is_atom(reason),
    do: {:error, reason |> Atom.to_string() |> String.replace("_", " ")}

  defp messages(result), do: result
  defp font_list?([]), do: true
  defp font_list?([font | rest]) when is_binary(font), do: font_list?(rest)
  defp font_list?(_), do: false

  defp prepare_source(svg, options, mode, defaults) when is_binary(svg) do
    with {:ok, opts} <- Options.prepare(options, mode, defaults),
         {:ok, fonts} <- Options.fonts(opts),
         do: {:ok, opts, fonts}
  end

  defp prepare_source(ref, options, mode, []) when is_reference(ref) do
    if Native.is_document(ref) do
      mode = if mode == :render, do: :document, else: :document_query
      with {:ok, opts} <- Options.prepare(options, mode), do: {:ok, opts, :none}
    else
      {:error, :invalid_svg}
    end
  catch
    :error, :nif_not_loaded -> {:error, :invalid_svg}
  end

  defp prepare_source(_, _, _, _), do: {:error, :invalid_svg}
end
