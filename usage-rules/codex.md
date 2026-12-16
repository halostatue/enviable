# Enviable.Codex

`Enviable.Codex` separates value _retrieval_ from _conversion_. Retrieval
returns an `Enviable.Value`; conversion is a separate pipe-first step.

```elixir
import Enviable.Codex

fetch_env!("PORT") |> as_integer()
```

This is the recommended interface for new projects. See `enviable:conversions`
for the full conversion catalog (every type and its options); this file covers
retrieval, the `Value` struct, and secure values.

## Enviable.Value

Codex readers return `t:Enviable.Value.t/0`, not `nil` or `t:String.t/0`. The
struct carries the variable's name and provenance and implements
`String.Chars`.

```elixir
port = fetch_env!("PORT")
inspect(port)     # => #Enviable.Value<name: "PORT", source: :env, ...>
to_string(port)   # => "5432"
as_integer(port)  # => 5432
```

- **`String.Chars`** — usable in interpolation; `to_string/1` on an unset
  value returns `""`. For conversion to a string outside interpolation, prefer
  `as_string/1`.
- **`Inspect`** — hides the value, so a `Value` can be logged without leaking
  a secret.
- **`set?/1` / `unset?/1`** — test whether the inner value is present.
- **`empty?/1`** — true for a set value that is `""`; an unset value is not
  empty.
- **`env_set?/1` / `env_unset?/1`** — test whether a variable is set in the
  environment by name (or a `Value`'s name), read non-destructively with no
  default applied: `env_set?("PHX_SERVER")`. Unlike `set?/1` on a `Value`,
  these query the live environment, so
  `env_set?(%Value{name: "X", value: nil})` reads `X` from the table rather
  than reporting on the struct.

A `Value` may be passed anywhere Codex takes a variable name or value,
including `get_env/1,2`, `put_env/1,2`, and `put_env_new/1,2`.

## Reader families

### System environment

```elixir
fetch_env!("PORT")      # Value, raises System.EnvError if unset
fetch_env("PORT")       # {:ok, Value} | :error
get_env("PORT")         # Value (unset unless defaulted)
get_env("PORT", "4000") # Value wrapping the default when unset

# Replace the default System.EnvError message when unset:
fetch_env!("SECRET_KEY", or_raise: "SECRET_KEY must be set")
```

### Defaults and empty values

An unset variable (`nil`) and an empty one (`PORT=`, value `""`) are
different. Defaults apply only to unset variables unless asked otherwise. Use
`default/3` in the pipeline to supply a default and to decide how empty values
are handled:

```elixir
get_env("PORT") |> default("4000") |> as_integer()
get_env("PORT") |> default("4000", if_empty: :default) |> as_integer()

# Treat empty as unset so a non-string conversion default applies:
get_env("PORT") |> default(nil, if_empty: :default) |> as_integer(default: 4000)

# Required, but an empty value falls back:
fetch_env!("PORT") |> default("4000", if_empty: :default) |> as_integer()

# Optional, but rejected if set to "":
get_env("PORT") |> default("4000", if_empty: :raise) |> as_integer()
get_env("PORT") |> default("4000", if_empty: {:raise, "PORT must not be empty"})
```

`default/3` accepts a string, an `Enviable.Value`, or `nil` as the default; an
unset Value or `nil` leaves the result unset. `if_empty:` accepts `:default`,
`:raise` (raises `System.EnvError`, or `Enviable.EnvMapError` for map values),
or `{:raise, message}`. Without `if_empty:`, `""` passes through to
conversion.

The `get_env/2`, `get_env_once/2`, and `get_env_map/3` readers accept the same
options directly, but prefer `default/3`: it reads in pipeline order and keeps
retrieval separate from defaulting.

```elixir
get_env("PORT", default: "4000", if_empty: :default)  # same as the default/3 form
```

`fetch_env!/2`, `fetch_env_once!/2`, and `fetch_env_map!/3` also accept
`if_empty:`, as a replacement string (or `Enviable.Value`), `:error`, or
`{:error, message}`. `:error` (and an unset replacement Value) raises what an
unset variable would raise, including the `or_raise:` message;
`{:error, message}` raises `message`. Get functions and `default/3` take
`:raise`; fetch functions take `:error`. Use the fetch form only when the
replacement needs `fetch_env!`'s unset handling; otherwise use `default/3`:

```elixir
fetch_env!("PORT", if_empty: :error, or_raise: "PORT is required")
```

The fetch functions accept only `or_raise:` and `if_empty:`, and `get_env/2`
and its variants accept only `default:` and `if_empty:`. Other keys, and
invalid `if_empty:` values, raise `Enviable.OptionError`. The non-bang
`fetch_env/1`, `fetch_env_once/1`, and `fetch_env_map/2` do not accept
options.

### Environment maps

Reads from an `t:Enviable.Value.env_map/0` (e.g. the result of
`Dotenvy.source/1,2` or `System.get_env/0`) without touching the system
environment table. The map is the first argument.

```elixir
{:ok, values} = Dotenvy.source([".env", get_env()])

fetch_env_map!(values, "PORT") |> as_integer()
fetch_env_map(values, "PORT")              # {:ok, Value} | :error
get_env_map(values, "PORT", "4000")        # Value, with default
```

`fetch_env_map!/2` raises `Enviable.EnvMapError` when the key is absent, or
raises a custom message with `or_raise:`:

```elixir
fetch_env_map!(values, "SECRET_KEY", or_raise: "SECRET_KEY must be set")
```

### Once-only (read-and-erase)

Reads from the system environment and then erases the variable, so a secret is
not carried to child processes or re-read elsewhere. Erasure happens during
the read, before any conversion runs.

```elixir
fetch_env_once!("SECRET_KEY") |> as_string()
fetch_env_once!("SECRET_KEY", or_raise: "SECRET_KEY must be set")
fetch_env_once("SECRET_KEY")   # {:ok, Value} | :error
get_env_once("SECRET_KEY")     # Value
```

With `if_empty: :error` or `{:error, message}` on `fetch_env_once!/2`, or
`if_empty: :raise` or `{:raise, message}` on `get_env_once/2`, the variable is
erased before raising, so a rejected empty value does not stay in the
environment.

A conversion step (`as_*`) also accepts `or_raise:` to raise on an unset value
instead of returning `nil` or a default (see `enviable:conversions`).

There is no map variant — a map is not the system environment table, so there
is nothing to erase.

### Taking several variables (`take_env`)

`take_env/1` reads several variables from the system environment and
returns an environment map, like `Map.take/2`. Unset variables are omitted.
Read the result with the map family.

```elixir
env = take_env(["DATABASE_HOSTNAME", "DATABASE_USERNAME", once: "DATABASE_PASSWORD"])

config :my_app, MyApp.Repo,
  hostname: fetch_env_map!(env, "DATABASE_HOSTNAME") |> as_string(),
  username: fetch_env_map!(env, "DATABASE_USERNAME") |> as_string(),
  password: fetch_env_map!(env, "DATABASE_PASSWORD") |> as_string()
```

- A bare name is a plain string in the map (a closure under `:paranoid`).
- `secure: name_or_names` wraps the value in a closure and leaves the variable
  in the environment.
- `once: name_or_names` wraps the value in a closure and erases the variable,
  after every requested variable has been read.
- `secure:` and `once:` may be repeated and must follow bare names (Elixir
  keyword syntax). A name requested more than once uses the strongest mode:
  `once`, then `secure`, then plain.

`take_env!/1` raises `Enviable.EnvTakeError` listing every unset variable.
It checks before reading, so nothing is erased when it raises.

```elixir
env = take_env!(["DATABASE_HOSTNAME", once: ["DATABASE_USERNAME", "DATABASE_PASSWORD"]])
```

There is no classic equivalent.

## Secure values

A **secure** `Value` wraps its inner value in a closure, so the value does not
appear under `inspect(value, structs: false)`, Erlang's `~p` in crash dumps,
or other formatting that bypasses the `Inspect` protocol. (The default
`inspect/2` already hides it.)

- Values from the **once** family are **always** secure.
- `Enviable.Value.secure/1` secures a single value;
  `Enviable.Codex.secure_map/1` secures every value in a map.
- `secure?/1` reports whether a value is secure.

```elixir
fetch_env!("TOKEN") |> secure() |> as_string()

values |> secure_map() |> fetch_env_map!("TOKEN") |> as_string()
```

### Paranoid mode

`config :enviable, :paranoid, true` (compile-time) makes **all** Codex
retrieval functions return secure values, not only the once family.

```elixir
# config/config.exs
config :enviable, :paranoid, true
```

Secure values still reveal their contents through `to_string/1`, string
interpolation, and `as_string/1` — those are deliberate reads. Securing guards
against _accidental_ exposure (logging a struct, a crash dump), not against
code that explicitly asks for the value. The operating system may also still
expose the original environment variable (for example via
`/proc/<pid>/environ`), and any code that read it before the once-erase keeps
its own copy.

## Setting and deleting

```elixir
put_env("PORT", "4000")
put_env("PORT", nil)                 # deletes (System.put_env/2 would raise)
put_env(%Enviable.Value{name: "PORT", value: nil})  # deletes by name
put_env_new("PORT", "4000")          # set only if unset
delete_env("PORT")
```

An unset `Value` (or `nil`) passed as the value deletes the variable.
