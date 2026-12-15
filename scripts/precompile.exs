# Run via mix run --no-start after CI has tested the native library.
version = Mix.Project.config()[:version]
targets = ~w(x86_64-unknown-linux-gnu x86_64-pc-windows-msvc x86_64-apple-darwin)

name = fn target ->
  {prefix, ext} = if String.contains?(target, "windows"), do: {"", "dll"}, else: {"lib", "so"}
  "#{prefix}elixir_resvg-v#{version}-nif-2.15-#{target}.#{ext}"
end

case System.argv() do
  ["archive"] ->
    {rust, 0} = System.cmd("rustc", ["-vV"])
    [_, host] = Regex.run(~r/^host: (\S+)/m, rust)
    unless host in targets, do: raise("Unsupported target #{host}")
    file = name.(host)
    data = File.read!("priv/native/elixir_resvg" <> Path.extname(file))
    File.mkdir_p!("tmp/artifacts")
    tar = Path.join("tmp/artifacts", file <> ".tar.gz")

    :ok =
      :erl_tar.create(String.to_charlist(tar), [{String.to_charlist(file), data}], [:compressed])

    IO.puts(tar)

  ["prepare", repository] ->
    unless Regex.match?(~r{\A[\w.-]+/[\w.-]+\z}, repository),
      do: raise("Expected GitHub owner/repository")

    checksums =
      Map.new(targets, fn target ->
        file = name.(target) <> ".tar.gz"
        data = File.read!(Path.join("tmp/artifacts", file))
        hash = :crypto.hash(:sha256, data) |> Base.encode16(case: :lower)
        {file, "sha256:" <> hash}
      end)

    File.write!(
      "checksum-Elixir.ElixirResvg.Native.exs",
      inspect(checksums, pretty: true) <> "\n"
    )

    File.write!(
      "precompiled_url.txt",
      "https://github.com/#{repository}/releases/download/v#{version}\n"
    )
end
