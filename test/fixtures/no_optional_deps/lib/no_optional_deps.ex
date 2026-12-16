defmodule NoOptionalDeps do
  @moduledoc """
  Calls Enviable from a consumer that has no optional dependencies, so that the public API
  compiles on the consumer side without warnings.
  """

  import Enviable.Codex, only: [get_env: 1, as_integer: 2, as_float: 2, as_timeout: 2]

  @doc "Reads a few constrained values from the environment."
  @spec config() :: keyword()
  def config do
    [
      port: "NO_OPTIONAL_DEPS_PORT" |> get_env() |> as_integer(range: :uint16, default: 4000),
      ratio: "NO_OPTIONAL_DEPS_RATIO" |> get_env() |> as_float(min: 0, max: 1, default: 0.5),
      timeout: "NO_OPTIONAL_DEPS_TIMEOUT" |> get_env() |> as_timeout(max: "1m"),
      workers: Enviable.get_env_as_integer("NO_OPTIONAL_DEPS_WORKERS", min: 1, default: 2)
    ]
  end
end
