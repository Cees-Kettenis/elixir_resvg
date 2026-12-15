# Run via mix run --no-start after CI has tested the native library.
version = Mix.Project.config()[:version]
targets = ~w(x86_64-unknown-linux-gnu x86_64-pc-windows-msvc x86_64-apple-darwin)
{rust, 0} = System.cmd("rustc", ["-vV"])
[_, host] = Regex.run(~r/^host: (\S+)/m, rust)
unless host in targets, do: raise("Unsupported target #{host}")

{prefix, ext} = if String.contains?(host, "windows"), do: {"", "dll"}, else: {"lib", "so"}
file = "#{prefix}elixir_resvg-v#{version}-nif-2.15-#{host}.#{ext}"
data = File.read!("priv/native/elixir_resvg.#{ext}")
File.mkdir_p!("tmp/artifacts")
tar = Path.join("tmp/artifacts", file <> ".tar.gz")
:ok = :erl_tar.create(String.to_charlist(tar), [{String.to_charlist(file), data}], [:compressed])
IO.puts(tar)
