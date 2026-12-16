defmodule Enviable.Conversion.Config do
  @moduledoc false

  # Conversion option validation and preparation.
  #
  # parse/2 validates the options for a single conversion layer against its schema, then
  # applies the checks and preparation that a schema cannot express:
  #
  # - cross-key constraints (`downcase` vs `upcase`, `truthy` vs `falsy`, non-empty
  #   `allowed`, `default` in `allowed`)
  # - default coercion (`"3.5"` to `3.5` for `:float`, `[hour: 1]` to `3_600_000` for
  #   `:timeout`)
  # - lookup tables (`allowed`)
  # - compile-time configuration defaults (`:boolean_downcase`, `:json_engine`)
  #
  # Error reasons never include `:default` values, which may be secrets.
  #
  # List defaults are not prepared here. A list default is converted (or checked) by
  # Enviable.Conversion only when the value is unset, using the element type's config.

  alias Enviable.Conversion.Schema
  alias Enviable.Conversion.TimeoutParser

  @boolean_downcase Application.compile_env(:enviable, :boolean_downcase, :default)

  default_engine =
    cond do
      Code.ensure_loaded?(JSON) -> JSON
      Code.ensure_loaded?(:json) -> :json
      true -> Jason
    end

  has_decimal? = Code.ensure_loaded?(Decimal)

  @default_engine Application.compile_env(:enviable, :json_engine, default_engine)

  @log_levels [
    :emergency,
    :alert,
    :critical,
    :error,
    :warning,
    :warn,
    :notice,
    :info,
    :debug,
    :all,
    :none
  ]
  @log_levels_map Map.new(@log_levels, &{Atom.to_string(&1), &1})

  @integer_ranges %{
    int8: -0x80..0x7F,
    uint8: 0..0xFF,
    int16: -0x8000..0x7FFF,
    uint16: 0..0xFFFF,
    int32: -0x8000_0000..0x7FFF_FFFF,
    uint32: 0..0xFFFF_FFFF,
    int64: -0x8000_0000_0000_0000..0x7FFF_FFFF_FFFF_FFFF,
    uint64: 0..0xFFFF_FFFF_FFFF_FFFF,
    int128: -0x8000_0000_0000_0000_0000_0000_0000_0000..0x7FFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF,
    uint128: 0..0xFFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF
  }

  @integer_constraint_keys [:min, :max, :values, :range]

  @typedoc "An error: the failing option key (or keys), and a reason without option values."
  @type error :: {:error, nil | atom() | [atom()], String.t()}

  @typedoc """
  A prepared value constraint: `nil` (none), `{:bounds, min, max}` (either may be `nil`;
  integer, float, decimal, timeout, and duration), or `{:values, MapSet.t()}` and
  `{:range, Range.t()}` (integer only).
  """
  @type constraint ::
          nil
          | {:bounds, term(), term()}
          | {:values, MapSet.t(integer())}
          | {:range, Range.t()}

  @doc """
  Validates and prepares the options for a single conversion layer.
  """
  @spec parse(atom(), keyword()) :: {:ok, map()} | error()
  def parse(type, opts) do
    with :ok <- check_or_raise(opts),
         :ok <- check_then_else(type, opts),
         {:ok, opts} <- Schema.validate(type, opts),
         {:ok, config} <- prepare(type, Map.new(opts)) do
      {:ok, apply_or_raise(config, opts)}
    end
  end

  @doc """
  Prepares `value` as a `:default` for `type` using a config returned by parse/2. Used for
  the elements of non-string list defaults.
  """
  @spec prepare_default(atom(), term(), map()) :: {:ok, term()} | error()
  def prepare_default(type, value, config) do
    with {:ok, validated} <- Schema.validate(type, default: value),
         {:ok, default} <- default(type, Keyword.fetch!(validated, :default), config),
         :ok <- default_permitted(type, default, config) do
      {:ok, default}
    end
  end

  @doc """
  Returns `true` if `value`, a converted value of `type`, satisfies the prepared
  `constraint`.
  """
  @spec permitted?(atom(), term(), constraint()) :: boolean()
  def permitted?(_type, _value, nil), do: true
  def permitted?(_type, value, {:range, range}), do: value in range
  def permitted?(_type, value, {:values, values}), do: MapSet.member?(values, value)

  def permitted?(type, value, {:bounds, min, max}) do
    (is_nil(min) or compare(type, value, min) in [:gt, :eq]) and
      (is_nil(max) or compare(type, value, max) in [:lt, :eq])
  end

  # `:or_raise` is mutually exclusive with `:default`.
  defp check_or_raise(opts) do
    if Keyword.has_key?(opts, :or_raise) and Keyword.has_key?(opts, :default) do
      {:error, [:default, :or_raise], "`:default` and `:or_raise` cannot both be provided"}
    else
      :ok
    end
  end

  # `:then` and `:else` (boolean only) must be provided together.
  defp check_then_else(:boolean, opts) do
    case {Keyword.has_key?(opts, :then), Keyword.has_key?(opts, :else)} do
      {true, false} -> {:error, :else, "`:then` and `:else` must be provided together"}
      {false, true} -> {:error, :then, "`:then` and `:else` must be provided together"}
      _ -> :ok
    end
  end

  defp check_then_else(_type, _opts), do: :ok

  defp apply_or_raise(config, opts) do
    case Keyword.fetch(opts, :or_raise) do
      {:ok, message} -> Map.put(config, :or_raise, message)
      :error -> config
    end
  end

  defp prepare(type, opts) when type in [:atom, :safe_atom, :module, :safe_module] do
    with {:ok, casefold} <- casefold(opts),
         {:ok, allowed} <- allowed(type, opts) do
      config = %{casefold: casefold, allowed: allowed}
      with_default(type, opts, config, nil)
    end
  end

  defp prepare(:boolean, opts) do
    with {:ok, {truthy, falsy}} <- boolean_matchers(opts) do
      config = %{
        casefold: {:downcase, boolean_casefold(Map.get(opts, :downcase, @boolean_downcase))},
        truthy: truthy,
        falsy: falsy
      }

      config =
        case Map.fetch(opts, :then) do
          {:ok, then_value} -> Map.put(config, :map, {then_value, Map.fetch!(opts, :else)})
          :error -> config
        end

      with_default(:boolean, opts, config, false)
    end
  end

  defp prepare(:integer, opts) do
    with {:ok, constraint} <- integer_constraint(opts) do
      with_default(:integer, opts, %{base: opts.base, constraint: constraint}, nil)
    end
  end

  defp prepare(type, opts) when type in [:decimal, :duration, :float] do
    with {:ok, constraint} <- bounds(type, opts) do
      with_default(type, opts, %{constraint: constraint}, nil)
    end
  end

  defp prepare(:json, opts),
    do: with_default(:json, opts, %{engine: Map.get(opts, :engine, @default_engine)}, nil)

  defp prepare(:pem, opts), do: {:ok, %{filter: opts.filter}}

  defp prepare(:timeout, opts) do
    with {:ok, constraint} <- bounds(:timeout, opts) do
      # The implicit `:infinity` default would violate `:max`, so `:max` is used instead.
      unset =
        case constraint do
          {:bounds, _min, max} when max != nil -> max
          _ -> :infinity
        end

      with_default(:timeout, opts, %{constraint: constraint}, unset)
    end
  end

  defp prepare(type, _opts) when type in [:erlang, :elixir], do: {:ok, %{}}

  defp prepare(:base16, opts), do: {:ok, %{decode_opts: [case: opts.case]}}

  defp prepare(type, opts) when type in [:base32, :hex32],
    do: {:ok, %{decode_opts: [case: opts.case, padding: opts.padding]}}

  defp prepare(type, opts) when type in [:base64, :url_base64] do
    decode_opts = if opts.ignore_whitespace, do: [ignore: :whitespace], else: []
    {:ok, %{decode_opts: [{:padding, opts.padding} | decode_opts]}}
  end

  defp prepare(:list, opts) do
    split_opts =
      opts
      |> Map.take([:parts, :trim, :on, :include_captures])
      |> Enum.sort()

    {:ok, %{delimiter: opts.delimiter, split_opts: split_opts}}
  end

  defp prepare(type, opts), do: with_default(type, opts, %{}, nil)

  defp with_default(type, opts, config, unset) do
    case Map.fetch(opts, :default) do
      :error ->
        {:ok, Map.put(config, :default, unset)}

      {:ok, value} ->
        with {:ok, default} <- default(type, value, config),
             :ok <- default_permitted(type, default, config) do
          {:ok, Map.put(config, :default, default)}
        end
    end
  end

  defp default_permitted(type, value, config) do
    constraint = Map.get(config, :constraint)

    if permitted?(type, value, constraint) do
      :ok
    else
      {:error, :default, "`:default` is not permitted by #{constraint_name(constraint)}"}
    end
  end

  defp default(type, value, %{allowed: allowed})
       when is_map(allowed) and type in [:atom, :safe_atom] do
    lookup = if is_atom(value), do: Atom.to_string(value), else: value
    allowed_default(allowed, lookup)
  end

  defp default(type, value, %{allowed: allowed})
       when is_map(allowed) and type in [:module, :safe_module] do
    lookup = if is_atom(value), do: inspect(value), else: value
    allowed_default(allowed, lookup)
  end

  defp default(type, value, _config)
       when type in [:atom, :safe_atom, :module, :safe_module] and is_atom(value),
       do: {:ok, value}

  # sobelow_skip ["DOS.StringToAtom"]
  defp default(:atom, value, _config) do
    # credo:disable-for-next-line Credo.Check.Warning.UnsafeToAtom
    {:ok, String.to_atom(value)}
  end

  defp default(:safe_atom, value, _config) do
    {:ok, String.to_existing_atom(value)}
  rescue
    ArgumentError -> {:error, :default, "`:default` is not an existing atom"}
  end

  # sobelow_skip ["DOS.ModuleConcat"]
  defp default(:module, value, _config) do
    # credo:disable-for-next-line Credo.Check.Warning.UnsafeToAtom
    {:ok, Module.concat([value])}
  end

  defp default(:safe_module, value, _config) do
    {:ok, Module.safe_concat([value])}
  rescue
    ArgumentError -> {:error, :default, "`:default` is not an existing module"}
  end

  defp default(:charlist, value, _config) when is_binary(value),
    do: {:ok, String.to_charlist(value)}

  if has_decimal? do
    defp default(:decimal, value, _config) when is_struct(value), do: {:ok, value}
    defp default(:decimal, value, _config) when is_integer(value), do: {:ok, Decimal.new(value)}

    defp default(:decimal, value, _config) when is_float(value),
      do: {:ok, Decimal.from_float(value)}

    defp default(:decimal, value, _config) do
      case Decimal.parse(value) do
        {decimal, ""} -> {:ok, decimal}
        _ -> {:error, :default, "`:default` is not a valid decimal"}
      end
    end
  else
    defp default(:decimal, _value, _config) do
      {:error, "the optional `:decimal` dependency is required"}
    end
  end

  defp default(:duration, value, _config) when is_binary(value) do
    case Duration.from_iso8601(value) do
      {:ok, duration} -> {:ok, duration}
      _ -> {:error, :default, "`:default` is not a valid ISO 8601 duration"}
    end
  end

  defp default(:float, value, _config) when is_integer(value), do: {:ok, value + 0.0}

  defp default(:float, value, _config) when is_binary(value) do
    case Float.parse(value) do
      {float, ""} -> {:ok, float}
      _ -> {:error, :default, "`:default` is not a valid float"}
    end
  end

  defp default(:integer, value, %{base: base}) when is_binary(value) do
    case Integer.parse(value, base) do
      {integer, ""} -> {:ok, integer}
      _ -> {:error, :default, "`:default` is not a valid base #{base} integer"}
    end
  end

  defp default(:log_level, value, _config) when is_binary(value) do
    case Map.fetch(@log_levels_map, String.downcase(value)) do
      {:ok, level} -> {:ok, level}
      :error -> {:error, :default, "`:default` is not a valid log level"}
    end
  end

  defp default(:timeout, :infinity, _config), do: {:ok, :infinity}
  defp default(:timeout, value, _config) when is_binary(value), do: timeout_default(value)

  defp default(:timeout, value, _config) do
    {:ok, to_timeout(value)}
  rescue
    ArgumentError -> {:error, :default, "`:default` is not a valid timeout"}
  end

  defp default(_type, value, _config), do: {:ok, value}

  defp allowed_default(allowed, lookup) do
    case Map.fetch(allowed, lookup) do
      {:ok, value} -> {:ok, value}
      :error -> {:error, :default, "`:default` is not present in `:allowed`"}
    end
  end

  defp timeout_default(value) do
    case Duration.from_iso8601(value) do
      {:ok, duration} ->
        {:ok, to_timeout(duration)}

      _ ->
        case TimeoutParser.parse(value) do
          {:ok, parsed} -> {:ok, to_timeout(parsed)}
          _ -> {:error, :default, "`:default` is not a valid timeout"}
        end
    end
  end

  defp casefold(%{downcase: _, upcase: _}),
    do: {:error, [:downcase, :upcase], "`:downcase` and `:upcase` cannot both be provided"}

  defp casefold(%{downcase: mode}), do: {:ok, {:downcase, casefold_mode(mode)}}
  defp casefold(%{upcase: mode}), do: {:ok, {:upcase, casefold_mode(mode)}}
  defp casefold(_opts), do: {:ok, {:downcase, false}}

  defp casefold_mode(true), do: :default
  defp casefold_mode(mode), do: mode

  defp boolean_casefold(true), do: :default
  defp boolean_casefold(mode), do: mode

  defp allowed(_type, %{allowed: []}), do: {:error, :allowed, "`:allowed` cannot be empty"}

  defp allowed(type, %{allowed: allowed}) when type in [:atom, :safe_atom],
    do: {:ok, Map.new(allowed, &{Atom.to_string(&1), &1})}

  defp allowed(type, %{allowed: allowed}) when type in [:module, :safe_module] do
    lookup =
      Enum.flat_map(allowed, fn module ->
        key = Atom.to_string(module)
        [{key, module}, {String.replace_prefix(key, "Elixir.", ""), module}]
      end)

    {:ok, Map.new(lookup)}
  end

  defp allowed(_type, _opts), do: {:ok, nil}

  defp boolean_matchers(%{truthy: _, falsy: _}),
    do: {:error, [:truthy, :falsy], "`:truthy` and `:falsy` cannot both be provided"}

  defp boolean_matchers(%{truthy: []}), do: {:error, :truthy, "`:truthy` cannot be empty"}
  defp boolean_matchers(%{falsy: []}), do: {:error, :falsy, "`:falsy` cannot be empty"}
  defp boolean_matchers(%{truthy: truthy}), do: {:ok, {truthy, nil}}
  defp boolean_matchers(%{falsy: falsy}), do: {:ok, {nil, falsy}}
  defp boolean_matchers(_opts), do: {:ok, {~w[1 true], nil}}

  # `:min`/`:max`, `:values`, and `:range` are mutually exclusive groups.
  defp integer_constraint(opts) do
    present = Enum.filter(@integer_constraint_keys, &Map.has_key?(opts, &1))
    groups = present |> Enum.map(&integer_constraint_group/1) |> Enum.uniq()

    case groups do
      [] ->
        {:ok, nil}

      [:bounds] ->
        bounds(:integer, opts)

      [:values] ->
        integer_values(opts.values)

      [:range] ->
        integer_range(opts.range)

      _ ->
        {:error, present,
         "#{Enum.map_join(present, ", ", &"`#{inspect(&1)}`")} cannot be combined " <>
           "(`:min` and `:max`, `:values`, and `:range` are mutually exclusive)"}
    end
  end

  defp integer_constraint_group(key) when key in [:min, :max], do: :bounds
  defp integer_constraint_group(key), do: key

  # Prepares `:min` and `:max` as values of `type`. Bounds are converted as `:default` is
  # and must be finite, comparable, and ordered (`min < max`).
  defp bounds(type, opts) do
    with {:ok, min} <- bound(type, :min, opts),
         {:ok, max} <- bound(type, :max, opts) do
      cond do
        is_nil(min) and is_nil(max) ->
          {:ok, nil}

        not is_nil(min) and not is_nil(max) and compare(type, min, max) in [:gt, :eq] ->
          {:error, [:min, :max], "`:min` must be less than `:max`#{bounds_hint(type)}"}

        true ->
          {:ok, {:bounds, min, max}}
      end
    end
  end

  defp bounds_hint(:integer), do: " (use `values: [value]` for a single value)"
  defp bounds_hint(_type), do: ""

  defp bound(type, key, opts) do
    case Map.fetch(opts, key) do
      :error ->
        {:ok, nil}

      {:ok, value} ->
        case default(type, value, %{}) do
          {:ok, bound} ->
            finite_bound(type, key, bound)

          {:error, :default, reason} ->
            {:error, key, String.replace(reason, "`:default`", "`#{inspect(key)}`")}
        end
    end
  end

  defp finite_bound(:timeout, key, :infinity),
    do: {:error, key, "`#{inspect(key)}` must be a finite timeout"}

  defp finite_bound(:duration, key, %Duration{year: year, month: month})
       when year != 0 or month != 0,
       do: {:error, key, "`#{inspect(key)}` must not have years or months"}

  if has_decimal? do
    defp finite_bound(:decimal, key, bound) do
      if Decimal.inf?(bound) or Decimal.nan?(bound) do
        {:error, key, "`#{inspect(key)}` must be a finite decimal"}
      else
        {:ok, bound}
      end
    end
  end

  defp finite_bound(_type, _key, bound), do: {:ok, bound}

  # Compares a value to a bound (or two bounds). Returns `:error` when the value cannot be
  # compared: a NaN decimal, or a duration with years or months.
  if has_decimal? do
    defp compare(:decimal, a, b) do
      if Decimal.nan?(a) do
        :error
      else
        Decimal.compare(a, b)
      end
    end
  else
    defp compare(:decimal, _a, _b), do: :error
  end

  defp compare(:duration, a, b) do
    case {duration_microseconds(a), duration_microseconds(b)} do
      {a, b} when is_integer(a) and is_integer(b) -> compare_terms(a, b)
      _ -> :error
    end
  end

  # Timeout bounds are finite, so `:infinity` is greater than any bound.
  defp compare(:timeout, :infinity, _bound), do: :gt
  defp compare(_type, a, b), do: compare_terms(a, b)

  defp compare_terms(a, b) when a < b, do: :lt
  defp compare_terms(a, b) when a > b, do: :gt
  defp compare_terms(_a, _b), do: :eq

  defp duration_microseconds(%Duration{year: 0, month: 0} = duration) do
    {microsecond, _precision} = duration.microsecond

    ((((duration.week * 7 + duration.day) * 24 + duration.hour) * 60 + duration.minute) * 60 +
       duration.second) * 1_000_000 + microsecond
  end

  defp duration_microseconds(_duration), do: :error

  defp integer_values([]), do: {:error, :values, "`:values` cannot be empty"}
  defp integer_values(values), do: {:ok, {:values, MapSet.new(values)}}

  defp integer_range(name) when is_atom(name),
    do: {:ok, {:range, Map.fetch!(@integer_ranges, name)}}

  defp integer_range(%Range{step: step}) when step < 0,
    do: {:error, :range, "`:range` must not have a negative step"}

  defp integer_range(%Range{} = range) do
    if Range.size(range) == 0 do
      {:error, :range, "`:range` cannot be empty"}
    else
      {:ok, {:range, range}}
    end
  end

  defp constraint_name({:bounds, _min, nil}), do: "`:min`"
  defp constraint_name({:bounds, nil, _max}), do: "`:max`"
  defp constraint_name({:bounds, _min, _max}), do: "`:min` and `:max`"
  defp constraint_name({:values, _values}), do: "`:values`"
  defp constraint_name({:range, _range}), do: "`:range`"
end
