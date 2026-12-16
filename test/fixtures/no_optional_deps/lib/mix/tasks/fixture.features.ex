defmodule Mix.Tasks.Fixture.Features do
  @shortdoc "Checks behaviour without optional dependencies"

  @moduledoc """
  Checks that Enviable turns off the features that need optional dependencies and
  keeps everything else working, when none of those dependencies are present.

  Any mismatch fails the task with `Mix.raise/1`.
  """

  use Mix.Task

  alias Enviable.Codex
  alias Enviable.Value

  @optional [CAStore, Credo, Decimal, Jason]

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("app.start")

    failures =
      Enum.flat_map(
        [
          &optional_deps_absent/0,
          &decimal_disabled/0,
          &credo_disabled/0,
          &constraints_work/0,
          &json_works/0
        ],
        & &1.()
      )

    case failures do
      [] ->
        Mix.shell().info("enviable without optional dependencies: ok")

      failures ->
        Mix.raise(
          "enviable without optional dependencies:\n" <>
            Enum.map_join(failures, "\n", &"  - #{&1}")
        )
    end
  end

  # The fixture is only meaningful if the optional dependencies really are missing.
  defp optional_deps_absent do
    for module <- @optional, Code.ensure_loaded?(module) do
      "#{inspect(module)} is loaded; the fixture must not depend on it"
    end
  end

  defp decimal_disabled do
    exported =
      for {module, fun, arity} <- [
            {Enviable, :get_env_as_decimal, 2},
            {Enviable, :fetch_env_as_decimal, 1},
            {Enviable, :fetch_env_as_decimal!, 1},
            {Codex, :as_decimal, 2}
          ],
          function_exported?(module, fun, arity) do
        "#{inspect(module)}.#{fun}/#{arity} is defined without Decimal"
      end

    conversion =
      try do
        Codex.as(value("1.5"), :decimal)
        ["converting to :decimal succeeded without Decimal"]
      rescue
        Enviable.UnsupportedConversionError -> []
        error -> ["converting to :decimal raised #{inspect(error.__struct__)}"]
      end

    exported ++ conversion
  end

  defp credo_disabled do
    for module <- [Enviable.Credo, Enviable.Credo.UnsafeAtom, Enviable.Credo.UnsafeEval],
        Code.ensure_loaded?(module) do
      "#{inspect(module)} is defined without Credo"
    end
  end

  defp constraints_work do
    expected = [port: 4000, ratio: 0.5, timeout: 60_000, workers: 2]

    config =
      if NoOptionalDeps.config() == expected,
        do: [],
        else: ["NoOptionalDeps.config/0 returned #{inspect(NoOptionalDeps.config())}"]

    checks = [
      {"integer range", fn -> Codex.as_integer(value("65536"), range: :uint16) end},
      {"float max", fn -> Codex.as_float(value("1.5"), max: 1) end},
      {"timeout max", fn -> Codex.as_timeout(value("2m"), max: "1m") end},
      {"duration max", fn -> Codex.as_duration(value("PT2M"), max: "PT1M") end}
    ]

    rejected =
      Enum.flat_map(checks, fn {name, check} ->
        try do
          check.()
          ["#{name} constraint accepted an out-of-range value"]
        rescue
          Enviable.ConversionError -> []
          error -> ["#{name} constraint raised #{inspect(error.__struct__)}"]
        end
      end)

    config ++ rejected
  end

  # Without Jason, the default JSON engine must be `JSON` (Elixir 1.18+) or `:json`
  # (OTP 27+).
  defp json_works do
    case Codex.as_json(value(~S({"a": 1}))) do
      %{"a" => 1} -> []
      other -> ["JSON conversion returned #{inspect(other)}"]
    end
  rescue
    error -> ["JSON conversion raised #{inspect(error.__struct__)}"]
  end

  defp value(inner), do: %Value{name: "NO_OPTIONAL_DEPS", value: inner}
end
