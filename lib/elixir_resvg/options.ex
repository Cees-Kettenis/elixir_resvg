defmodule ElixirResvg.Options do
  @moduledoc "SVG parsing, font selection and output options for ElixirResvg."

  alias ElixirResvg.Native

  @type shape_rendering :: :optimize_speed | :crisp_edges | :geometric_precision
  @type text_rendering :: :optimize_speed | :optimize_legibility | :geometric_precision
  @type image_rendering ::
          :optimize_speed
          | :optimize_quality
          | :smooth
          | :high_quality
          | :crisp_edges
          | :pixelated
  @type resvg_options :: [
          width: pos_integer(),
          height: pos_integer(),
          zoom: number(),
          dpi: number(),
          background: String.t(),
          languages: [String.t()],
          shape_rendering: shape_rendering(),
          text_rendering: text_rendering(),
          image_rendering: image_rendering(),
          resources_dir: Path.t(),
          resources_root: Path.t(),
          skip_missing_images: boolean(),
          font_family: String.t(),
          font_size: number(),
          serif_family: String.t(),
          sans_serif_family: String.t(),
          cursive_family: String.t(),
          fantasy_family: String.t(),
          monospace_family: String.t(),
          font_files: [Path.t()],
          font_dirs: [Path.t()],
          skip_system_fonts: boolean(),
          fontdb: reference(),
          fonts: :system | :none | reference(),
          style_sheet: String.t(),
          max_depth: pos_integer(),
          allow_dtd: boolean(),
          max_pixels: pos_integer(),
          export_id: String.t(),
          export_area_page: boolean(),
          export_area_drawing: boolean()
        ]

  @defaults [
    width: nil,
    height: nil,
    zoom: 1.0,
    dpi: 96,
    background: nil,
    languages: ["en"],
    shape_rendering: :geometric_precision,
    text_rendering: :optimize_legibility,
    image_rendering: :optimize_quality,
    resources_dir: nil,
    resources_root: nil,
    skip_missing_images: false,
    font_family: "Times New Roman",
    font_size: 12,
    serif_family: nil,
    sans_serif_family: nil,
    cursive_family: nil,
    fantasy_family: nil,
    monospace_family: nil,
    font_files: [],
    font_dirs: [],
    skip_system_fonts: false,
    fontdb: nil,
    fonts: :system,
    style_sheet: nil,
    max_depth: 128,
    allow_dtd: false,
    max_pixels: 16_777_216,
    export_id: nil,
    export_area_page: false,
    export_area_drawing: false
  ]
  defstruct @defaults

  @families ~w(serif_family sans_serif_family cursive_family fantasy_family monospace_family)a
  @font_keys [:font_files, :font_dirs | @families]
  @output_keys ~w(width height zoom background max_pixels export_id export_area_drawing export_area_page)a
  @shape %{
    optimize_speed: "optimizeSpeed",
    geometric_precision: "geometricPrecision",
    crisp_edges: "crispEdges"
  }
  @text %{
    optimize_speed: "optimizeSpeed",
    geometric_precision: "geometricPrecision",
    optimize_legibility: "optimizeLegibility"
  }
  @image %{
    optimize_speed: "optimizeSpeed",
    optimize_quality: "optimizeQuality",
    smooth: "smooth",
    high_quality: "high-quality",
    crisp_edges: "crisp-edges",
    pixelated: "pixelated"
  }

  @doc false
  def prepare(options, mode, defaults \\ []) do
    with true <- Keyword.keyword?(options),
         {:ok, pairs} <- Keyword.validate(options, keys(mode)),
         true <- mode != :bounds or not Enum.any?(@output_keys, &Keyword.has_key?(pairs, &1)),
         true <- Enum.all?(pairs, &valid?/1),
         opts = struct!(__MODULE__, Keyword.merge(defaults, pairs)),
         true <- opts.resources_root == nil or opts.resources_dir != nil,
         true <- not opts.export_area_page or opts.export_id != nil,
         true <- not opts.export_area_drawing or opts.export_id == nil,
         true <- opts.fontdb == nil or not Keyword.has_key?(pairs, :fonts) do
      {:ok,
       %{
         opts
         | dpi: opts.dpi / 1,
           font_size: opts.font_size / 1,
           zoom: opts.zoom / 1,
           shape_rendering: @shape[opts.shape_rendering],
           text_rendering: @text[opts.text_rendering],
           image_rendering: @image[opts.image_rendering]
       }}
    else
      _ -> {:error, :invalid_options}
    end
  end

  @doc false
  def fonts(opts, build \\ false) do
    cond do
      build and (opts.fontdb != nil or is_reference(opts.fonts)) ->
        {:error, :invalid_options}

      opts.fontdb ->
        {:ok, opts.fontdb}

      is_reference(opts.fonts) ->
        {:ok, opts.fonts}

      build or Enum.any?(@font_keys, &(Map.fetch!(opts, &1) not in [nil, []])) ->
        Native.font_database([], %{
          opts
          | skip_system_fonts: opts.skip_system_fonts or opts.fonts == :none
        })

      opts.skip_system_fonts ->
        {:ok, :none}

      true ->
        {:ok, opts.fonts}
    end
  end

  defp keys(:image), do: [:max_pixels]
  defp keys(:families), do: @families
  defp keys(:parse), do: Keyword.keys(@defaults) -- (@output_keys -- [:width, :height])
  defp keys(:document), do: @output_keys
  defp keys(:document_query), do: []
  defp keys(_), do: Keyword.keys(@defaults)

  defp valid?({:fonts, v}), do: v in [:system, :none] or is_reference(v)
  defp valid?({:fontdb, v}), do: is_reference(v)
  defp valid?({:max_pixels, v}), do: v in 1..1_073_741_824
  defp valid?({:max_depth, v}), do: v in 1..1024
  defp valid?({k, v}) when k in [:width, :height], do: v in 1..4_294_967_295

  defp valid?({k, v}) when k in [:dpi, :zoom, :font_size],
    do: is_number(v) and v > 0 and v <= 4_294_967_295

  defp valid?({k, v})
       when k in [
              :skip_missing_images,
              :skip_system_fonts,
              :allow_dtd,
              :export_area_page,
              :export_area_drawing
            ],
       do: is_boolean(v)

  defp valid?({k, v}) when k in [:font_files, :font_dirs, :languages], do: strings?(v)
  defp valid?({:shape_rendering, v}), do: is_map_key(@shape, v)
  defp valid?({:text_rendering, v}), do: is_map_key(@text, v)
  defp valid?({:image_rendering, v}), do: is_map_key(@image, v)
  defp valid?({_, v}), do: string?(v)
  defp strings?([]), do: true
  defp strings?([v | rest]), do: string?(v) and strings?(rest)
  defp strings?(_), do: false

  defp string?(v),
    do: is_binary(v) and v != "" and String.valid?(v) and not String.contains?(v, <<0>>)
end
