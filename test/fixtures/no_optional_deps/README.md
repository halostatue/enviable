# No optional dependencies fixture

`test/fixtures/no_optional_deps` is a minimal Mix project. It depends only on
Enviable (`{:enviable, path: "../../.."}`) and has none optional dependencies
(`castore`, `credo`, `decimal`, `jason`). It checks that Enviable compiles
cleanly and turns its optional features off correctly when a consumer leaves
those dependencies out.

## Why it exists

Inside Enviable, every optional dependency is present, so an unguarded
reference to one (such as calling `Decimal` outside a
`Code.ensure_loaded?(Decimal)` check) compiles and tests cleanly. Only a
consumer project that never fetches those dependencies shows the warning.
`mix compile --no-optional-deps` inside Enviable is not a substitute: a real
consumer is the accurate test.

## Layout

- `mix.exs`: `build_path` and `deps_path` point to `_build/no_optional_deps`
  under the project root, so the formatter and Credo (which glob `test/`)
  never see the fixture's dependencies. The paths are absolute because Mix
  resolves them from the current directory, which is the project root while it
  compiles Enviable. It also sets `warnings_as_errors: true`.

- `lib/no_optional_deps.ex`: calls Enviable and Enviable.Codex conversions
  with constraint options, so they compile on the consumer side.

- `lib/mix/tasks/fixture.features.ex`: `mix fixture.features` checks that:
  - the optional dependencies are absent;
  - the decimal functions are not defined and `:decimal` conversion raises
    `Enviable.UnsupportedConversionError`;
  - the `Enviable.Credo` modules are not defined;
  - integer, float, timeout, and duration constraints still work;
  - JSON conversion works with the built-in default engine.

  Any mismatch fails the task with `Mix.raise/1`.

- `mix.lock`: the fixture's own lockfile. Update it when required dependencies
  change.

## How it runs

`mise run test:no-optional-deps` (`.config/mise/tasks/test/no-optional-deps`,
with `MIX_ENV=prod`) works from the fixture directory:

1. `mix deps.get`
2. `mix deps.compile --skip-local-deps` compiles project dependencies
   (`nimble_options`, `nimble_parsec`) in a separate Mix run first. If they
   compile in the same run as Enviable, a clean build fails with "the
   dependency build is outdated".
3. `mix deps.compile enviable --force`, with output logged to
   `_build/no_optional_deps/enviable.log`. Mix ignores `warnings_as_errors`
   for dependencies, so the script greps the log for `warning:` and fails if
   it finds any. An unguarded reference to an optional dependency shows up
   here.
4. `mix compile --force` compiles the fixture itself, with warnings as errors.
5. `mix fixture.features`

The fixture needs Elixir 1.18+ or OTP 27+ so that JSON conversion has a
default engine without Jason.
