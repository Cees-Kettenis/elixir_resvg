defmodule ElixirResvg.Image do
  @moduledoc """
  Immutable native images for repeated placement and processing.

  Pass an image directly to an `:image` canvas command. Transformations return
  a new image, so the original can be shared across processes on this node.
  The native pixel buffer lives until the last reference is released.
  """

  alias ElixirResvg.{Native, Options}

  @enforce_keys [:width, :height, :resource]
  defstruct @enforce_keys

  @type t :: %__MODULE__{width: pos_integer(), height: pos_integer(), resource: reference()}
  @type sampling :: :nearest | :bilinear | :bicubic
  @type options :: [max_pixels: pos_integer()]
  @type error ::
          :invalid_image
          | :image_unavailable
          | :invalid_options
          | :image_too_large
          | :allocation_failed
          | :png_encoding_failed
  @typep result :: {:ok, t()} | {:error, error()}

  @doc "Decodes a PNG or JPEG binary to a reusable native image."
  @spec decode(binary(), options()) :: result()
  def decode(data, options \\ [])
  def decode(data, options) when is_binary(data), do: new(data, options)
  def decode(_, _), do: {:error, :invalid_image}

  @doc "Imports a straight RGBA map or an RGB map with a separate alpha plane."
  @spec from_pixels(ElixirResvg.rgba() | ElixirResvg.rgb(), options()) :: result()
  def from_pixels(pixels, options \\ [])
  def from_pixels(pixels, options) when is_map(pixels), do: new(pixels, options)
  def from_pixels(_, _), do: {:error, :invalid_image}

  defp new(data, options) do
    with {:ok, opts} <- Options.prepare(options, :image) do
      Native.image_new(data, opts.max_pixels)
    end
  catch
    :error, :nif_not_loaded -> {:error, :image_unavailable}
  end

  @doc "Resizes to exact pixel dimensions with bilinear sampling by default."
  @spec resize(t(), pos_integer(), pos_integer(), sampling: sampling(), max_pixels: pos_integer()) ::
          result()
  def resize(image, width, height, options \\ []) do
    with true <- Keyword.keyword?(options),
         {:ok, opts} <- Keyword.validate(options, [:max_pixels, sampling: :bilinear]),
         {sampling, limits} when sampling in [:nearest, :bilinear, :bicubic] <-
           Keyword.pop!(opts, :sampling),
         {:ok, settings} <- Options.prepare(limits, :image),
         true <- width in 1..4_294_967_295 and height in 1..4_294_967_295 do
      op(image, {:resize, width, height, sampling, settings.max_pixels})
    else
      _ -> {:error, :invalid_options}
    end
  end

  @doc "Crops an in-bounds rectangle given as {left, top, width, height} in pixels."
  @spec crop(t(), {non_neg_integer(), non_neg_integer(), pos_integer(), pos_integer()}) ::
          result()
  def crop(image, {x, y, w, h}), do: op(image, {:crop, x, y, w, h})
  def crop(_, _), do: {:error, :invalid_options}

  @doc "Multiplies opacity by a same-size image's alpha or one byte per pixel."
  @spec apply_mask(t(), t() | binary()) :: result()
  def apply_mask(image, mask), do: op(image, {:apply_mask, mask})

  @doc "Draws the foreground over the background at a pixel offset, clipping to the background."
  @spec composite(t(), t(), {integer(), integer()}) :: result()
  def composite(background, foreground, offset \\ {0, 0})

  def composite(background, foreground, {x, y}),
    do: op(background, {:composite, foreground, x, y})

  def composite(_, _, _), do: {:error, :invalid_options}

  @doc "Exports PNG bytes, straight RGBA or separate RGB and alpha planes."
  @spec convert(t(), :png | :rgba | :rgb) ::
          {:ok, binary() | ElixirResvg.rgba() | ElixirResvg.rgb()} | {:error, error()}
  def convert(image, format) when format in [:png, :rgba, :rgb], do: op(image, {:convert, format})
  def convert(_, _), do: {:error, :invalid_options}

  defp op(%__MODULE__{} = image, operation) do
    Native.image_op(image, operation)
  catch
    :error, :nif_not_loaded -> {:error, :image_unavailable}
  end

  defp op(_, _), do: {:error, :invalid_image}
end
