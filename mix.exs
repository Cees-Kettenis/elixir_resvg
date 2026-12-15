defmodule ElixirResvg.MixProject do
  use Mix.Project

  @version "0.51.0"
  @source_url "https://github.com/Cees-Kettenis/elixir_resvg"

  def project do
    [
      app: :elixir_resvg,
      version: @version,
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
      description: "Render SVG to PNG and measure SVG elements in memory with Rust resvg.",
      deps: [
        {:ex_doc, "~> 0.38", only: :dev, runtime: false},
        {:rustler, "~> 0.38.0", runtime: false},
        {:rustler_precompiled, "~> 0.8.4", runtime: false}
      ],
      package: [
        licenses: ["MIT"],
        links: %{"GitHub" => @source_url, "resvg" => "https://github.com/linebender/resvg"},
        files:
          ~w(lib native/elixir_resvg/src native/elixir_resvg/Cargo.toml
                  native/elixir_resvg/Cargo.lock mix.exs README.md LICENSE CONTRIBUTING.md CHANGELOG.md docs assets) ++
            Path.wildcard("checksum-*.exs") ++ Path.wildcard("precompiled_url.txt")
      ]
    ]
  end
end
