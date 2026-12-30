# Archive the library loaded by the source-build tests, using RustlerPrecompiled's filename.
{rust, 0} = System.cmd("rustc", ["-vV"])
[_, host] = Regex.run(~r/^host: (\S+)/m, rust)
[target] = System.argv()
unless host == target, do: raise("Expected #{target}, got Rust host #{host}")

ext = if String.contains?(host, "windows"), do: "dll", else: "so"

[{archive, _}] =
  RustlerPrecompiled.available_nifs(ElixirResvg.Native)
  |> Enum.filter(fn {name, _} -> String.ends_with?(name, "-#{host}.#{ext}.tar.gz") end)

file = String.replace_suffix(archive, ".tar.gz", "")
data = File.read!("priv/native/elixir_resvg.#{ext}")
File.mkdir_p!("tmp/artifacts")
tar = Path.join("tmp/artifacts", archive)
:ok = :erl_tar.create(String.to_charlist(tar), [{String.to_charlist(file), data}], [:compressed])
IO.puts(tar)
