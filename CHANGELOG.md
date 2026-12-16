# Enviable Changelog

## 3.3.1 / 2026-12-16

- Fixed cases where Decimal was not properly checked against when not loaded.

## 3.3.0 / 2026-12-16

> Implemented with [Kiro][kiro], with auto routing.

- Added `Enviable.Codex.take_env/1` and `take_env!/1`, returning an
  environment map of selected variables. `take_env/1` omits unset variables
  and `take_env!/1` raises on any unset variable.

  ```elixir
  take_env(["DATABASE_HOSTNAME", "DATABASE_USERNAME", once: "DATABASE_PASSWORD"])
  ```

- Integer conversions can be constrained. A parsed value outside the
  constraint is a conversion error, and a `:default` outside it is an option
  error. Conversion groups are mutually exclusive.

  - `min:` and `max:` (inclusive integers, alone or together; `min` must be
    less than `max`)
  - `values:` (a non-empty list of integers)
  - `range:` (a `Range`, which may have a positive step, or a fixed-width
    name: `:int8`, `:uint8`, `:int16`, `:uint16`, `:int32`, `:uint32`,
    `:int64`, `:uint64`, `:int128`, `:uint128`)

  ```elixir
  get_env_as_integer("PORT", range: :uint16, default: 4000)
  get_env("WORKERS") |> as_integer(min: 1)
  fetch_env!("EVEN") |> as_integer(range: 2..20//2)
  fetch_env!("PORT") |> as_integer(range: :uint16)
  fetch_env!("PRIME") |> as_integer(values: [1, 2, 3, 5, 7, 11, 13])
  ```

- Float, decimal, timeout, and duration conversions accept inclusive `min:`
  and `max:` constraints, written in the same forms as `:default` and
  converted the same way.

  An unset timeout without a `:default` uses `:max` (if provided).

  ```elixir
  get_env("RATIO") |> as_float(min: 0, max: 1)
  fetch_env!("PRICE") |> as_decimal(min: "0.01")
  get_env("TIMEOUT") |> as_timeout(default: "30s", max: "5m")
  fetch_env!("TTL") |> as_duration(min: "PT1S", max: "P1D")
  ```

## 3.2.0 / 2026-12-10

> Implemented with [Kiro][kiro], with auto routing.

- Empty variables (`FOO=`, which is returned as `""`) can be treated as unset
  or rejected with a new `if_empty:` option. Without it, `""` is returned and
  converted as before.

  `get` functions accept `if_empty: :default`, `if_empty: :raise`, or
  `if_empty: {:raise, message}`. `:default` uses the function's default value.

  `fetch!` functions accept `if_empty: value`, `if_empty: :error`, or
  `if_empty: {:error, message}`. A string or set Value replaces the empty
  value. `:error` and `{:error, message}` treat the empty value as unset,
  raising an exception from `fetch!` functions.

  `fetch_env_as*` functions accept `if_empty: value` or `if_empty: :error`. A
  string or set Value replaces the empty value. `:error` treats the empty
  value as unset and returns `:error`.

  Bare `:raise` and `:error` use the `or_raise` message where it is supported.

  ```elixir
  get_env_as_integer("PORT", default: 4000, if_empty: :default)
  fetch_env!("PORT", if_empty: :error, or_raise: ~S("PORT" is required))
  ```

  The `once` family of functions in `Enviable.Codex` _erase the variable_
  before raising on an empty value.

- `Enviable.OptionError` now covers value retrieval options as well as
  conversion options.

- `Enviable.Codex.default/3` is an alternative way of specifying a default in
  a conversion pipeline with empty value (`""`) consideration. All three of
  these are the same:

  ```elixir
  get_env("PORT") |> default("4000", if_empty: :default) |> as_integer()
  get_env("PORT") |> default(nil, if_empty: :default) |> as_integer(default: 4000)
  get_env("PORT", default: "4000", if_empty: :default) |> as_integer()
  ```

- `Enviable.Value.empty?/1` (delegated as `Enviable.Codex.empty?/1`) returns
  `true` for a set Value whose inner value is `""`, including secure Values.
  An unset Value is not empty.

## 3.1.0 / 2026-11-08

> Implemented with [Kiro][kiro], with auto routing.

- `fetch!` functions in both Enviable and Enviable.Codex accept an
  `or_raise: String.t()` option. If the variable is unset, an exception will
  be raised with the provided message instead of default `fetch!` errors.

  ```elixir
  # Instead of:
  get_env("PORT") || raise ~S("PORT" is a required variable)

  # Use this:
  fetch_env!("PORT", or_raise: ~S("PORT" is a required variable))
  fetch_env_as_integer!("PORT", or_raise: ~S("PORT" is a required variable))
  ```

- Conversion functions accept an `or_raise: String.t()` option. If the
  provided value is unset, an exception will be raised with the provided
  message. `Enviable.OptionError` will be raised if both `default:` _and_
  `or_raise:` are provided.

  ```elixir
  # Instead of:
  get_env("PORT") || raise ~S("PORT" is a required variable)

  # Use this:
  get_env("PORT") |> as_integer(or_raise: ~S("PORT" is a required variable))
  get_env_as_integer("PORT", or_raise: ~S("PORT" is a required variable))
  ```

- Boolean conversion has two new options that map the computed boolean value
  to terms. `as_boolean(value, then: [:inet6], else: [])` would no longer
  return a strict `boolean()` value, but would return a `term`. Both `then`
  and `else` are required if one is used; `Enviable.OptionError` will be
  raised if one is missing.

  ```elixir
  # Without then/else
  ipv6_if_enabled = if get_env("ECTO_IPV6") |> as_boolean(), do: [:inet6], else: []

  # With then/else using Enviable.Codex
  ipv6_if_enabled = get_env("ECTO_IPV6") |> as_boolean(then: [:inet6], else: [])

  # With then/else using Enviable
  ipv6_if_enabled = get_env_as_boolean("ECTO_IPV6", then: [:inet6], else: [])
  ```

- `Enviable.Codex` has two new presence functions, `env_set?/1` and
  `env_unset?/1`. They accept `String.t() | Enviable.Value.t()` and are sugar
  for a `nil` check of the return value of `get_env/1` in `Enviable` or
  `System`.

  ```elixir
  # With Enviable
  if get_env("PHX_SERVER") do
    config :my_app, MyApp.Endpoint, server: true
  end

  # With Enviable.Codex
  if env_set?("PHX_SERVER") do
    config :my_app, MyApp.Endpoint, server: true
  end

  # More verbose Enviable.Codex
  if get_env("PHX_SERVER") |> set?() do
    config :my_app, MyApp.Endpoint, server: true
  end
  ```

- Fixed a value leak in `safe_atom` and `safe_module` conversions when the
  value is not an already existing atom or module.

- Clarified documentation around bare default values. As a side effect of
  this, `charlist` conversion functions accept a list as a bare default value.

## 3.0.0 / 2026-11-06

> Implemented with [Kiro][kiro], mostly using Claude Opus 5.5. Most of the
> Codex implementations were hand-written and verified, but various bugs were
> found and fixed with agent assistance.

This release contains a major new feature and breaking changes.

### Enviable.Codex

The new `Enviable.Codex` interface separates value retrieval from conversion.
At first glance, this seems strictly worse than the unified functions in
Enviable, but Codex adds two families of value retrieval functions that
justify the split.

```elixir
import Enviable
fetch_env_as_integer!("PORT")

import Enviable.Codex
fetch_env!("PORT") |> as_integer()
```

The first family reads from an environment map (`t:Enviable.Value.env_map/0`),
like the results of `Dotenvy.source/1,2` or `System.get_env()`. These
functions are `fetch_env_map/2`, `fetch_env_map!/2`, and `get_env_map/2,3`.

```elixir
import Enviable.Codex
{:ok, values} = Dotenvy.source([".env", get_env()])
fetch_env_map(values, "PORT") |> as_integer()
```

The second family reads from the environment, and then erases the value after
reading it, preventing secrets from being carried to child processes or
accessed from code that should instead be reading from application config.
These functions are `fetch_env_once/1`, `fetch_env_once!/1`, and
`get_env_once/1,2`.

```elixir
import Enviable.Codex
fetch_env_once!("PORT") |> as_integer()
fetch_env_once!("PORT") # raises System.EnvError
```

Codex values are retrieved as `t:Enviable.Value.t/0`, not `nil` or
`t:String.t/0`. This struct implements the `String.Chars` protocol and
suppresses the value on inspect (protecting secrets from accidental exposure).
Values can be paranoid: the inner value retrieved can be wrapped in a closure
closing all accidental leak paths (`Enviable.Value.secure?/1`). Values
retrieved with the `once` family of Codex functions are _always_ secure, but
paranoia can be enabled for all Enviable.Codex values
(`config :enviable, :paranoid, true`).

```elixir
import Enviable.Codex
port = fetch_env!("PORT")
inspect(port)     # => #Enviable.Value<name: "PORT", source: :env, ...>
to_string(port)   # => "5432"
as_integer(port)  # => 5432
```

Use `Enviable.Value.set?/1` and `Enviable.Value.unset?/1` to determine whether
the value is set or unset. Within the Codex interface, `Value` can be passed
to all environment functions (such as `get_env/1,2` and `put_env_new/1,2`).

### Breaking Changes

- Conversion options validation has been moved from a hand-written mess to
  [NimbleOptions][nimble_options] schemas. This changes where and how some
  errors are generated and makes options validation and parsing much stricter.
  These will be raised as `Enviable.OptionError`.

- Nested encodings (`{:base64, :base16}`, `{:base32, :list}`, etc.) are no
  longer permitted. Similarly, `{:list, :json}`, `{:list, :elixir}`,
  `{:list, :erlang}`, and `{:list, :pem}` are disallowed with
  `Enviable.UnsupportedConversionError`.

- `default:` value semantics for lists and encoded conversions have been
  refined; this likely changes from what was previously permitted.

  Encoded conversion defaults must match the target type. The default value
  for `{:base64, :timeout}` must match what a `:timeout` permits. If the
  target type doesn't permit defaults (like `:elixir`, `:erlang`, and `:pem`),
  the default will be rejected.

  List conversion defaults handle plain strings (just like a normal value),
  lists of strings (each element converted like a normal value), and lists of
  the target type. Mixed lists aren't permitted. A `{:list, :integer}` could
  correctly use default values of `"1,2"`, `["1", "2"]`, and `[1, 2]`. It
  would reject `["1", 2]`.

  List defaults are _checked_ when options are parsed, but _converted_ only if
  the value is unset.

- The `fetch_env_as/3`, `fetch_env_as!/3`, and the `fetch_env_as_*` functions
  drop `:default` before conversion.

- `Enviable.put_env/2` no longer raises an error if provided `nil` as the
  value, but instead deletes the environment variable.

- The `@spec` and `@type` definitions have changed, especially for conversion
  options and functions; they're now derived from the NimbleOptions schema.

### Changes

- `:string` is a conversion primitive; it's just a pass-through. Lists
  (`{:list, :string}`) returns `list(String.t())` and encoded types
  (`{:base64, :string}`, etc.) `binary()`.

- `Enviable` has been reimplemented over `Enviable.Codex`. The environment
  functions no longer delegate to `System`. `fetch_env/1`, `fetch_env!/1`,
  `get_env/2`, and `delete_env/1` accept `t:Enviable.Value.t/0` as the
  variable.

  `put_env/1,2` and `put_env_new/1,2` accept `t:Enviable.Value.t/0` as
  variable or value. If the value side is `nil` or `unset?/1`, the variable
  will be deleted. `put_env/1,2` has been modified to delete the environment
  variable when provided `nil` or an unset Value.

- The Credo checks have been extended to cover Enviable.Codex conversions.
  `Enviable.Credo.UnsafeAtom` suggestions name the matching safe function
  (`fetch_env_as_safe_module!` instead of always `get_env_as_safe_module`).

## 2.3.0 / 2026-05-12

- Extended support for Decimal 3.
- Updated dependencies.

## 2.2.1 / 2026-04-11

- Fixed an issue where the Enviable [Credo][credo] checks only work if you
  have Credo 1.7.14 or higher, but the requirement says any Credo version 1.0
  or higher. This has been resolved by restricting the minimum version of
  Credo required. For most users, this should be sufficient. Please file an
  [issue][issues] if you cannot upgrade to this version of Credo.

## 2.2.0 / 2026-01-25

- Added support for [`Duration`][duration] values. This includes updating the
  support for `timeout` conversions to parse ISO 8601 duration
  representations.

- Added [usage rules](usage-rules.md) for use with [`usage_rules`][urules].

  The usage rules were built with the assistance of [Kiro][kiro].

## 2.1.0 / 2026-01-13

- Added `Enviable.Credo.UnsafeAtom` as an optional [Credo][credo] check. When
  enabled in `.credo.exs`, it will report on the use of Enviable functions and
  conversion options that may result in atom exhaustion. This includes the
  `*_as_atom*` and `*_as_module*` functions, the `:atom` or `:module`
  conversion type, or an encoded conversion which uses `:atom` or `:module`.
  Warnings will not be shown when the `:allow` option is provided.

- Added `Enviable.Credo.UnsafeEval` as an optional [Credo][credo] check. When
  enabled in `.credo.exs`, it will report on the use of unsafe code evaluation
  checks (the `*_as_elixir*` and `*_as_erlang*` functions).

> These checks and their tests were developed with the assistance of
> [Kiro][kiro].

## 2.0.0 / 2025-12-26

- Breaking changes:

  - Enviable 2.0 supports Elixir 1.17+ only.

  - Deprecated functions have been removed: `get_env_boolean/2`,
    `get_env_integer/2`, `fetch_env_boolean/2`, `fetch_env_integer/2`,
    `fetch_env_boolean!/2`, and `fetch_env_integer!/2`.

  - The default value for `boolean_downcase` and `downcase` for boolean
    conversion is `:default`. This also required changing some conversion
    types to distinguish between boolean case conversion and atom case
    conversion.

  - The default value for `case` on `base16`, `base32`, and `hex32` conversion
    has changed from `:upper` to `:mixed`.

## 1.7.0 / 2025-10-15

> The next major version of Enviable will support Elixir 1.17+ only.

- Added support for timeout values processed through
  [`to_timeout`][to_timeout].

  - Added a parser built with [`nimble_parsec`][nimble_parsec] to parse
    timeout strings. This parser (Enviable.Conversion.TimeoutParser) and unit
    tests were developed with the assistance of [Kiro][kiro] with
    [Timeout Values][timeout] as the initial prompt with human review and
    revision.

## 1.6.0 / 2025-08-12

- Improved examples for using [`Dotenvy`][dotenvy] and added references to
  [`Nvir`][nvir] as a compatible library.

- Added support for the new JSON module in Elixir 1.18.

- Added support for [Decimal][decimal].

## 1.5.0 / 2025-03-04

- Fixed a bug with `list` conversion for `get_env_as_list` and `get_env_as`
  where support for a `:default` value was not included.

- Fixed a bug with `:downcase` conversions and nil values.

- Added a compile-time configuration option to change the default boolean
  `:downcase` option. The default value is currently `false` (do not apply
  `downcase`).

  The next major version of Enviable will change this to `:default`, as it
  should not matter whether the matched value is `true`, `TRUE`, or `True` for
  boolean tests.

- Added `:upcase` option to `atom` and `safe_atom` conversions.

- Fixed `:json_engine` configuration so that it is properly compile-time and
  referenced. The JSON parsing code was looking this up at runtime under the
  wrong key.

- Added support for `{m, f, a}` specification for `:json_engine` configuration
  or the `:engine` parameter for JSON conversion.

## 1.4.0 / 2025-02-11

- Added `list` conversion for delimiter-separated lists. This supports all
  options of `String.split/3`.

- Added `*_env_as_TYPE/2` functions for all encoded conversions (`base16`,
  `base32`, `hex32`, `base64`, `url_base64`, and `list`).

- Internal:

  - Added an internal config module to split the configuration from the
    conversion code for improved readability.

  - Updated doc names to how I now structure my projects.

  - Add [`excoveralls`][excoveralls] for coverage.

## 1.3.0 / 2025-01-16

- Added explicit functions for retrieval and conversion of primitives to
  assist with language servers and IDEs as an alternative to `*_env_as/3`
  functions. Most of these new functions are `*_env_as_TYPE/2`, but several
  are `*_env_as_TYPE/1` as there are no applicable options.

  Encoded conversions (`:base*`) do not have named functions and must be
  accessed through `*_env_as/3`.

- Soft-deprecated `*_env_integer` and `*_env_boolean` functions in favour of
  `*_env_as_integer` and `*_env_as_boolean`. There will be at least one
  release of Enviable 1.x which marks these functions as deprecated so that
  compiler warnings are generated.

## 1.2.1 / 2025-01-02

- Fixed a function definition bug with `fetch_env_as/3` and `fetch_env_as!/3`
  preventing them from being `fetch_env_as/2` and `fetch_env_as!/2`.

## 1.2.0 / 2024-12-29

- Added conversions for `log_level`.
- Add Elixir 1.18 / OTP 27 to the test matrix.
- Update dependencies.
- Add [`mise`][mise] configuration.
- Fix dialyzer configuration.

## 1.1.0 / 2024-12-22

- Extended conversions through `get_env_as/3`, `fetch_env_as/3`, and
  `fetch_env_as!/3`.

- Fixed more documentation issues.

## 1.0.1 / 2024-12-11

- Fixed documentation issues.

## 1.0.0 / 2024-12-10

- Initial release.

<!-- rumdl-disable MD057 -->

[credo]: https://github.com/rrrene/credo
[decimal]: https://decimal.hexdocs.pm/readme.html
[dotenvy]: https://dotenvy.hexdocs.pm/readme.html
[duration]: https://elixir.hexdocs.pm/Duration.html
[excoveralls]: https://excoveralls.hexdocs.pm/readme.html
[kiro]: https://kiro.dev
[nimble_options]: https://nimble-options.hexdocs.pm
[mise]: https://mise.jdx.dev
[nimble_parsec]: https://nimble-parsec.hexdocs.pm/NimbleParsec.html
[nvir]: https://nvir.hexdocs.pm/readme.html
[issues]: https://github.com/halostatue/enviable/issues
[timeout]: `m:Enviable#fetch_env_as_timeout/1-timeout-values`
[to_timeout]: https://elixir.hexdocs.pm/Kernel.html#to_timeout/1
[urules]: https://github.com/ash-project/usage_rules
