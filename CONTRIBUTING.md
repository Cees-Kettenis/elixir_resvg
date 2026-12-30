# Contributing to ElixirResvg

To use the package in an application, start with the [user guide](docs/README.md).

## Set up a checkout

Fork the repository and clone your fork. Install Elixir 1.17 or later,
a compatible Erlang/OTP, Rust with Cargo, rustfmt, Clippy and a linker.
The Rust toolchain version is in [the tool versions file](https://github.com/Cees-Kettenis/elixir_resvg/blob/main/.tool-versions).

```bash
git switch -c my-change
mix deps.get
export ELIXIR_RESVG_BUILD=true
mix test
```

Keep the environment variable set while editing Rust so tests build your
local changes. After switching modes, run `mix clean` before testing again.
For an interactive session, run `iex -S mix` and try `ElixirResvg.nodes(File.read!("assets/readme-banner.svg"))`.

## Where to make a change

| Area | Files |
| --- | --- |
| Public functions, return values and compatibility | `lib/elixir_resvg.ex` |
| Option validation and defaults | `lib/elixir_resvg/options.ex` |
| Native function signatures and loading | `lib/elixir_resvg/native.ex` |
| Parsing, SVGZ and image access | `native/elixir_resvg/src/input.rs` |
| Font loading and reuse | `native/elixir_resvg/src/fonts.rs` |
| Geometry, rendering and PNG encoding | `native/elixir_resvg/src/lib.rs` |

Keep public functions documented and typed. When adding an option, cover
validation, native decoding and observable output in the same change.
Use a small SVG that demonstrates the behavior. For a rendering fix, check
the pixels or bounds that would fail before the fix.

## Run checks

Start with a focused test such as `mix test test/parity_test.exs`. Before
opening a pull request, run the checks below from the repository root.

```bash
mix format --check-formatted
cargo fmt --manifest-path native/elixir_resvg/Cargo.toml --check
cargo clippy --manifest-path native/elixir_resvg/Cargo.toml --locked --all-targets -- -D warnings
mix test --warnings-as-errors
mix docs --warnings-as-errors
mix hex.build
```

Open `doc/index.html` to review the generated guides and API reference.
Update the relevant guide when public behavior changes.

## Compare against Rust resvg

Use the CLI and fixtures matching the pinned Rust `resvg` version. For
ElixirResvg 0.51.3, check out upstream tag `v0.51.0` and run the comparison
on Linux.

```bash
cargo install resvg --locked --version '=0.51.0' --root tmp/cli
MIX_ENV=test mix run scripts/parity.exs tmp/cli/bin/resvg /path/to/resvg/crates/resvg/tests
```

The script compares PNG bytes and checks rejection of invalid inputs.
For a mismatch, include the fixture path, options, expected output and
actual output in your pull request. Note which platforms you tested.

## Prepare a release

Keep the Mix package and the `elixir_resvg` native crate at the same version.
For a wrapper release, leave `@resvg_version` and the exact `resvg` dependency
in Cargo.toml unchanged. When upgrading the engine, update both pins together.
Refresh the Cargo lockfile and update the changelog.

Push a new `v<version>` tag using the package version. GitHub Actions tests
all six targets on native runners, including both Rust toolchains on Windows.
Each job packages the library it tested. The release job requires six archives
whose names match the tag.

After the release is available, generate the checksums in a source build.

```bash
ELIXIR_RESVG_BUILD=true mix compile --force
ELIXIR_RESVG_BUILD=true mix rustler_precompiled.download ElixirResvg.Native --all --print
unset ELIXIR_RESVG_BUILD
mix clean
mix test --warnings-as-errors
mix hex.build
```

Compare all six checksums with the GitHub release digests and commit
`checksum-Elixir.ElixirResvg.Native.exs`. Verify a clean install from the
package before publishing to Hex. Keep the published native archives unchanged.
