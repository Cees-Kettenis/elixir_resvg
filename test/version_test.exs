defmodule ElixirResvg.VersionTest do
  use ExUnit.Case, async: true

  test "the package, native crate and pinned renderer stay on the same release" do
    version = to_string(Application.spec(:elixir_resvg, :vsn))
    manifest = File.read!("native/elixir_resvg/Cargo.toml")
    assert manifest =~ ~s(resvg = { version = "=#{version}")
    lock = File.read!("native/elixir_resvg/Cargo.lock") |> String.replace("\r\n", "\n")

    for crate <- ["elixir_resvg", "resvg", "usvg"] do
      assert lock =~ ~s(name = "#{crate}"\nversion = "#{version}")
    end
  end
end
