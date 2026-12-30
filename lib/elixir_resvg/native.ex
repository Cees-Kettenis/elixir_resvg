defmodule ElixirResvg.Native do
  @moduledoc false

  defmodule Node do
    @moduledoc "An SVG element's ID and bounding box in document coordinates."
    defstruct [:id, :x, :y, :width, :height]

    @type t :: %__MODULE__{
            id: String.t(),
            x: float(),
            y: float(),
            width: float(),
            height: float()
          }
  end

  version = Mix.Project.config()[:version]
  github_url = Mix.Project.config()[:source_url]

  @external_resource "checksum-Elixir.ElixirResvg.Native.exs"
  use RustlerPrecompiled,
    otp_app: :elixir_resvg,
    version: version,
    base_url: "#{github_url}/releases/download/v#{version}",
    targets: ~w(
      x86_64-unknown-linux-gnu
      aarch64-unknown-linux-gnu
      x86_64-apple-darwin
      aarch64-apple-darwin
      x86_64-pc-windows-msvc
      x86_64-pc-windows-gnu
    ),
    nif_versions: ["2.15"],
    force_build: System.get_env("ELIXIR_RESVG_BUILD") in ["1", "true"]

  def render(_svg, _fonts, _parse, _output, _legacy_size), do: :erlang.nif_error(:nif_not_loaded)
  def parse_svg(_svg, _fonts, _parse), do: {:error, :document_unavailable}
  def is_document(_ref), do: :erlang.nif_error(:nif_not_loaded)
  def render_image(_svg, _fonts, _parse, _output), do: {:error, :image_unavailable}
  def render_rgb(_svg, _fonts, _parse, _output), do: {:error, :rgb_unavailable}
  def render_rgba(_svg, _fonts, _parse, _output), do: {:error, :rgba_unavailable}

  def prepare_path(_path), do: :erlang.nif_error(:nif_not_loaded)

  def draw(_width, _height, _commands, _background, _max_pixels, _format),
    do: :erlang.nif_error(:nif_not_loaded)

  def image_new(_data, _max_pixels), do: :erlang.nif_error(:nif_not_loaded)
  def image_op(_image, _operation), do: :erlang.nif_error(:nif_not_loaded)

  def bounds(_svg, _id, _fonts, _opts), do: :erlang.nif_error(:nif_not_loaded)
  def nodes(_svg, _fonts, _opts, _recursive), do: :erlang.nif_error(:nif_not_loaded)
  def font_database(_data, _opts), do: :erlang.nif_error(:nif_not_loaded)
  def list_fonts(_fonts), do: :erlang.nif_error(:nif_not_loaded)
end
