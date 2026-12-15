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

  @external_resource "precompiled_url.txt"
  @external_resource "checksum-Elixir.ElixirResvg.Native.exs"
  if File.regular?("precompiled_url.txt") do
    use RustlerPrecompiled,
      otp_app: :elixir_resvg,
      version: Mix.Project.config()[:version],
      base_url: File.read!("precompiled_url.txt") |> String.trim(),
      targets: ~w(x86_64-unknown-linux-gnu x86_64-pc-windows-msvc x86_64-apple-darwin),
      nif_versions: ["2.15"],
      force_build: System.get_env("ELIXIR_RESVG_BUILD") in ["1", "true"]
  else
    use Rustler, otp_app: :elixir_resvg
  end

  def render(_svg, _fonts, _parse, _output, _legacy_size), do: :erlang.nif_error(:nif_not_loaded)
  def bounds(_svg, _id, _fonts, _opts), do: :erlang.nif_error(:nif_not_loaded)
  def nodes(_svg, _fonts, _opts, _recursive), do: :erlang.nif_error(:nif_not_loaded)
  def font_database(_data, _opts), do: :erlang.nif_error(:nif_not_loaded)
  def list_fonts(_fonts), do: :erlang.nif_error(:nif_not_loaded)
end
