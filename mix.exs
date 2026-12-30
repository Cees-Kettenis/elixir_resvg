defmodule ElixirResvg.MixProject do
  use Mix.Project

  @version "0.51.3"
  @resvg_version "0.51.0"
  @source_url "https://github.com/Cees-Kettenis/elixir_resvg"

  def project do
    [
      app: :elixir_resvg,
      version: @version,
      resvg_version: @resvg_version,
      source_url: @source_url,
      elixir: "~> 1.17",
      name: "ElixirResvg",
      docs: [
        main: "readme",
        source_ref: "v#{@version}",
        assets: %{"assets" => "assets"},
        extras: [
          "README.md",
          {:"docs/README.md", [filename: "guides"]},
          "docs/rendering.md",
          "docs/graphics.md",
          "docs/measurement.md",
          "docs/fonts.md",
          "docs/resources.md",
          "docs/migration.md",
          "CONTRIBUTING.md",
          "CHANGELOG.md"
        ],
        groups_for_extras: [
          Guides: ~r{^docs/},
          Project: ["CONTRIBUTING.md", "CHANGELOG.md"]
        ]
      ],
      description:
        "Render SVG to PNG or raw pixels, measure elements and draw on a canvas with Rust resvg #{@resvg_version}.",
      deps: [
        {:ex_doc, "~> 0.38", only: :dev, runtime: false},
        {:rustler, "~> 0.38.0", optional: true, runtime: false},
        {:rustler_precompiled, "~> 0.10.1", runtime: false}
      ],
      package: [
        licenses: ["MIT"],
        links: %{"GitHub" => @source_url, "resvg" => "https://github.com/linebender/resvg"},
        files: ~w(lib native/elixir_resvg/src native/elixir_resvg/Cargo.toml
                  native/elixir_resvg/Cargo.lock mix.exs checksum-Elixir.ElixirResvg.Native.exs
                  README.md LICENSE CONTRIBUTING.md CHANGELOG.md docs assets)
      ]
    ]
  end
end
