# Compare the wrapper with a separate build of the matching resvg CLI.
[executable, suite] = System.argv()
cli = Path.expand(executable)
version = Mix.Project.config()[:resvg_version]
{reported, 0} = System.cmd(cli, ["--version"])
^version = String.trim(reported)

fonts = Path.join(suite, "fonts")

families = [
  font_family: "Noto Sans",
  serif_family: "Noto Serif",
  sans_serif_family: "Noto Sans",
  cursive_family: "Yellowtail",
  fantasy_family: "Sedgwick Ave Display",
  monospace_family: "Noto Mono"
]

{:ok, db} = ElixirResvg.init_fontdb([skip_system_fonts: true, font_dirs: [fonts]] ++ families)

args =
  ["--quiet", "--width", "300", "--skip-system-fonts", "--use-fonts-dir", fonts] ++
    Enum.flat_map(families, fn {key, family} ->
      ["--" <> String.replace(Atom.to_string(key), "_", "-"), family]
    end)

cases = Path.wildcard(Path.join(suite, "tests/**/*.svg"))
if cases == [], do: raise("No SVG fixtures found under #{suite}")

check = fn file ->
  actual =
    ElixirResvg.render_file(file,
      width: 300,
      fontdb: db,
      font_family: families[:font_family],
      resources_dir: Path.dirname(file),
      resources_root: suite,
      skip_missing_images: true,
      allow_dtd: true
    )

  case {System.cmd(cli, args ++ [file, "-c"], stderr_to_stdout: true), actual} do
    {{png, 0}, {:ok, png}} ->
      :png

    {{"Error: SVG has an invalid size." <> _, 1}, {:error, :invalid_svg}} ->
      :rejected

    {{"Error: provided data has not an UTF-8 encoding." <> _, 1}, {:error, :invalid_encoding}} ->
      :rejected

    _ ->
      raise("Renderer mismatch for #{file}")
  end
end

results =
  cases
  |> Task.async_stream(check, max_concurrency: 3, timeout: 30_000)
  |> Enum.frequencies_by(fn {:ok, status} -> status end)

IO.puts(
  "resvg #{version} matched #{results[:png]} PNGs and #{results[:rejected] || 0} rejected inputs"
)
