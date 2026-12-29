defmodule ElixirResvg.VersionTest do
  use ExUnit.Case, async: true

  test "the native crate follows the package version and the renderer follows its own pin" do
    package = to_string(Application.spec(:elixir_resvg, :vsn))
    renderer = Mix.Project.config()[:resvg_version]
    manifest = File.read!("native/elixir_resvg/Cargo.toml") |> String.replace("\r\n", "\n")
    lock = File.read!("native/elixir_resvg/Cargo.lock") |> String.replace("\r\n", "\n")

    assert manifest =~ ~s(name = "elixir_resvg"\nversion = "#{package}")
    assert manifest =~ ~s(resvg = { version = "=#{renderer}")

    for {crate, version} <- [{"elixir_resvg", package}, {"resvg", renderer}, {"usvg", renderer}] do
      assert lock =~ ~s(name = "#{crate}"\nversion = "#{version}")
    end
  end
end
