defmodule Enviable.CodexTest do
  use ExUnit.Case, async: false

  alias Enviable.Codex
  alias Enviable.Value

  doctest Enviable.Codex, import: true

  @test_var "ENVIABLE_TEST_VAR"

  @variables [
    "DECIMAL",
    "DURATION",
    "ENVIABLE_TAKE_A",
    "ENVIABLE_TAKE_B",
    "ENVIABLE_TAKE_C",
    "FLAG",
    "FLOAT",
    "JSON",
    "LIST",
    "LOG_LEVEL",
    "NAME",
    "PEM",
    "PORT",
    "TERM",
    "TIMEOUT",
    "UNSET",
    @test_var
  ]

  setup do
    clear(@variables)

    on_exit(fn -> clear(@variables) end)

    :ok
  end

  describe "env_set?/1 and env_unset?/1" do
    test "report the live environment for a name" do
      assert Codex.env_unset?(@test_var)
      refute Codex.env_set?(@test_var)

      System.put_env(@test_var, "x")
      assert Codex.env_set?(@test_var)
      refute Codex.env_unset?(@test_var)
    end

    test "read the live environment by a Value's name, ignoring its inner value" do
      System.put_env(@test_var, "live")

      unset_struct = %Value{name: @test_var, value: nil}
      assert Codex.env_set?(unset_struct)
      refute Codex.env_unset?(unset_struct)

      Codex.delete_env(@test_var)
      refute Codex.env_set?(unset_struct)
      assert Codex.env_unset?(unset_struct)
    end

    test "do not apply a default and do not erase the variable" do
      System.put_env(@test_var, "keep")
      assert Codex.env_set?(@test_var)
      assert Codex.env_set?(@test_var)
      assert System.get_env(@test_var) == "keep"
    end
  end

  describe "env maps holding a Value" do
    test "fetch_env_map/2 preserves a stored Value, keeping it secure" do
      secured = Value.secure(%Value{name: "ORIG", value: "s3cr3t", source: :map})

      {:ok, value} = Codex.fetch_env_map(%{"PORT" => secured}, "PORT")

      assert Value.secure?(value)
      assert value.name == "PORT"
      assert value.source == :map
      assert to_string(value) == "s3cr3t"
    end

    test "fetch_env_map!/2 preserves a stored Value" do
      stored = %Value{name: "ORIG", value: "4000", source: :map}

      value = Codex.fetch_env_map!(%{"PORT" => stored}, "PORT")

      assert value.name == "PORT"
      assert to_string(value) == "4000"
    end
  end

  describe "put_env/1 list variant" do
    test "sets each Value in the list" do
      :ok =
        Codex.put_env([
          %Value{name: "PORT", value: "4000"},
          %Value{name: "NAME", value: "app"}
        ])

      assert "PORT"
             |> Codex.get_env()
             |> to_string() == "4000"

      assert "NAME"
             |> Codex.get_env()
             |> to_string() == "app"
    end

    test "a nil-valued Value in the list erases its name" do
      System.put_env("PORT", "4000")

      :ok =
        Codex.put_env([
          %Value{name: "PORT", value: nil},
          %Value{name: "NAME", value: "app"}
        ])

      assert "PORT"
             |> Codex.get_env()
             |> Codex.unset?()

      assert "NAME"
             |> Codex.get_env()
             |> to_string() == "app"
    end

    test "an empty list is a no-op" do
      assert Codex.put_env([]) == :ok
    end

    test "accepts {key, value} pairs and mixes them with Values" do
      :ok =
        Codex.put_env([
          {"PORT", "4000"},
          %Value{name: "NAME", value: "app"}
        ])

      assert "PORT"
             |> Codex.get_env()
             |> to_string() == "4000"

      assert "NAME"
             |> Codex.get_env()
             |> to_string() == "app"
    end

    test "a {key, nil} pair erases the key" do
      System.put_env("PORT", "4000")

      :ok = Codex.put_env([{"PORT", nil}])

      assert "PORT"
             |> Codex.get_env()
             |> Codex.unset?()
    end

    test "a key containing \"=\" raises" do
      assert_raise ArgumentError, ~r/cannot execute put_env\/1 for key with/, fn ->
        Codex.put_env([{"FOO=BAR", "BAZ"}])
      end
    end
  end

  describe "put_env/1 map variant" do
    test "sets each name-value pair" do
      :ok = Codex.put_env(%{"PORT" => "4000", "NAME" => "app"})

      assert "PORT"
             |> Codex.get_env()
             |> to_string() == "4000"

      assert "NAME"
             |> Codex.get_env()
             |> to_string() == "app"
    end

    test "a nil map value erases the key (System.put_env/1 semantics)" do
      System.put_env("PORT", "4000")

      :ok = Codex.put_env(%{"PORT" => nil, "NAME" => "app"})

      assert "PORT"
             |> Codex.get_env()
             |> Codex.unset?()

      assert "NAME"
             |> Codex.get_env()
             |> to_string() == "app"
    end

    test "an empty map is a no-op" do
      assert Codex.put_env(%{}) == :ok
    end
  end

  describe "default/3" do
    test "applies a string, Value, or nil default to an unset value" do
      unset = Codex.get_env(@test_var)

      assert unset |> Codex.default("d") |> to_string() == "d"
      assert unset |> Codex.default(%Value{name: "OTHER", value: "v"}) |> to_string() == "v"
      assert unset |> Codex.default(nil) |> Codex.unset?()
      assert unset |> Codex.default(%Value{name: "OTHER", value: nil}) |> Codex.unset?()
    end

    test "keeps the name and source of the piped value" do
      value = Codex.default(%Value{name: @test_var, value: nil, source: :map}, "d")
      assert value.name == @test_var
      assert value.source == :map

      value =
        Codex.default(%Value{name: @test_var, value: nil}, %Value{name: "OTHER", value: "v"})

      assert value.name == @test_var
    end

    test "leaves set values unchanged" do
      System.put_env(@test_var, "set")

      assert @test_var |> Codex.get_env() |> Codex.default("d", if_empty: :default) |> to_string() ==
               "set"
    end

    test "passes an empty value through without :if_empty" do
      System.put_env(@test_var, "")
      assert @test_var |> Codex.get_env() |> Codex.default("d") |> to_string() == ""
    end

    test "if_empty: :default replaces an empty value" do
      System.put_env(@test_var, "")
      empty = Codex.get_env(@test_var)

      assert empty |> Codex.default("d", if_empty: :default) |> to_string() == "d"
      assert empty |> Codex.default(nil, if_empty: :default) |> Codex.unset?()

      assert empty
             |> Codex.default(%Value{name: "OTHER", value: nil}, if_empty: :default)
             |> Codex.unset?()
    end

    test "if_empty: :raise raises the unset error for the source" do
      System.put_env(@test_var, "")

      assert_raise System.EnvError, fn ->
        @test_var |> Codex.get_env() |> Codex.default("d", if_empty: :raise)
      end

      assert_raise Enviable.EnvMapError, fn ->
        %{@test_var => ""} |> Codex.get_env_map(@test_var) |> Codex.default("d", if_empty: :raise)
      end
    end

    test "if_empty: {:raise, message} raises the message" do
      System.put_env(@test_var, "")

      assert_raise RuntimeError, "empty", fn ->
        @test_var |> Codex.get_env() |> Codex.default("d", if_empty: {:raise, "empty"})
      end
    end

    test "if_empty modes do not affect unset values" do
      unset = Codex.get_env(@test_var)
      assert unset |> Codex.default("d", if_empty: :raise) |> to_string() == "d"
      assert unset |> Codex.default("d", if_empty: {:raise, "empty"}) |> to_string() == "d"
    end

    test "a secure input or default produces a secure result" do
      System.put_env(@test_var, "")
      secure_empty = @test_var |> Codex.get_env() |> Value.secure()

      result = Codex.default(secure_empty, "d", if_empty: :default)
      assert Value.secure?(result)
      assert to_string(result) == "d"

      secure_default = Value.secure(%Value{name: "OTHER", value: "s"})
      result = Codex.default(%Value{name: @test_var, value: nil}, secure_default)
      assert Value.secure?(result)
      assert to_string(result) == "s"
    end

    test "rejects invalid :if_empty values" do
      value = Codex.get_env(@test_var)

      for invalid <- [nil, false, true, "d", {:raise, :atom}, :other] do
        assert_raise Enviable.OptionError, ~r/invalid `:if_empty` value/, fn ->
          Codex.default(value, "d", if_empty: invalid)
        end
      end
    end

    test "rejects unknown options" do
      assert_raise Enviable.OptionError, ~r/unknown option `:default`/, fn ->
        @test_var |> Codex.get_env() |> Codex.default("d", default: "x")
      end
    end
  end

  describe "get_env/2 keyword form" do
    test "matches the positional form and default/3" do
      assert to_string(Codex.get_env(@test_var, default: "d")) == "d"
      assert to_string(Codex.get_env(@test_var, "d")) == "d"
      assert Codex.unset?(Codex.get_env(@test_var, []))

      System.put_env(@test_var, "")
      assert to_string(Codex.get_env(@test_var, default: "d")) == ""
      assert to_string(Codex.get_env(@test_var, default: "d", if_empty: :default)) == "d"

      assert Codex.get_env(@test_var, "d")
             |> Codex.default("d", if_empty: :default)
             |> to_string() ==
               "d"
    end

    test "uses a Value name's inner value as the default" do
      System.put_env(@test_var, "")
      name = %Value{name: @test_var, value: "fallback"}

      assert to_string(Codex.get_env(name, if_empty: :default)) == "fallback"
      assert to_string(Codex.get_env(name, default: "explicit", if_empty: :default)) == "explicit"
    end

    test "rejects invalid options" do
      assert_raise Enviable.OptionError, ~r/unknown option `:or_raise`/, fn ->
        Codex.get_env(@test_var, or_raise: "x")
      end

      assert_raise Enviable.OptionError, ~r/invalid `:default` value/, fn ->
        Codex.get_env(@test_var, default: 4000)
      end

      assert_raise Enviable.OptionError, ~r/invalid `:if_empty` value/, fn ->
        Codex.get_env(@test_var, if_empty: "4000")
      end

      assert_raise Enviable.OptionError, ~r/options must be a keyword list/, fn ->
        Codex.get_env(@test_var, ~c"abc")
      end
    end
  end

  describe "get_env_once/2 keyword form" do
    test "erases the variable and returns a secure value" do
      System.put_env(@test_var, "")
      value = Codex.get_env_once(@test_var, default: "d", if_empty: :default)

      assert Value.secure?(value)
      assert to_string(value) == "d"
      assert System.get_env(@test_var) == nil
    end

    test "erases the variable before raising" do
      System.put_env(@test_var, "")

      assert_raise System.EnvError, fn -> Codex.get_env_once(@test_var, if_empty: :raise) end
      assert System.get_env(@test_var) == nil
    end

    test "does not erase the variable on invalid options" do
      System.put_env(@test_var, "")

      assert_raise Enviable.OptionError, fn -> Codex.get_env_once(@test_var, if_empty: true) end
      assert System.get_env(@test_var) == ""
    end
  end

  describe "get_env_map/3 keyword form" do
    test "applies :default and :if_empty" do
      env = %{@test_var => ""}

      assert to_string(Codex.get_env_map(env, @test_var, default: "d")) == ""

      value = Codex.get_env_map(env, @test_var, default: "d", if_empty: :default)
      assert to_string(value) == "d"
      assert value.source == :map

      assert to_string(Codex.get_env_map(%{}, @test_var, default: "d")) == "d"
    end
  end

  describe "fetch_env!/2 with :if_empty" do
    test "replaces an empty value with a string or set Value" do
      System.put_env(@test_var, "")

      assert to_string(Codex.fetch_env!(@test_var, if_empty: "d")) == "d"

      fallback = %Value{name: "OTHER", value: "v"}
      value = Codex.fetch_env!(@test_var, if_empty: fallback)
      assert to_string(value) == "v"
      assert value.name == @test_var
    end

    test ":error and an unset fallback raise as unset" do
      System.put_env(@test_var, "")

      assert_raise System.EnvError, fn -> Codex.fetch_env!(@test_var, if_empty: :error) end

      assert_raise System.EnvError, fn ->
        Codex.fetch_env!(@test_var, if_empty: %Value{name: "OTHER", value: nil})
      end

      assert_raise RuntimeError, "required", fn ->
        Codex.fetch_env!(@test_var, if_empty: :error, or_raise: "required")
      end
    end

    test "{:error, message} overrides :or_raise" do
      System.put_env(@test_var, "")

      assert_raise RuntimeError, "empty", fn ->
        Codex.fetch_env!(@test_var, if_empty: {:error, "empty"}, or_raise: "required")
      end
    end

    test "unset variables still raise the usual error" do
      assert_raise System.EnvError, fn -> Codex.fetch_env!(@test_var, if_empty: "d") end
    end

    test "rejects non-keyword options" do
      assert_raise Enviable.OptionError, ~r/options must be a keyword list/, fn ->
        Codex.fetch_env!(@test_var, [:bad])
      end
    end

    test "non-empty values are unchanged" do
      System.put_env(@test_var, "set")
      assert to_string(Codex.fetch_env!(@test_var, if_empty: :error)) == "set"
    end

    test "rejects unknown options in every fetch function" do
      System.put_env(@test_var, "set")
      # spellchecker:ignore-next-line
      pattern = ~r/unknown options? `:if_emtpy`.*supported: `:or_raise`, `:if_empty`/

      assert_raise Enviable.OptionError, pattern, fn ->
        # spellchecker:ignore-next-line
        Codex.fetch_env!(@test_var, if_emtpy: :error)
      end

      assert_raise Enviable.OptionError, pattern, fn ->
        # spellchecker:ignore-next-line
        Codex.fetch_env_once!(@test_var, if_emtpy: :error)
      end

      assert_raise Enviable.OptionError, pattern, fn ->
        # spellchecker:ignore-next-line
        Codex.fetch_env_map!(%{@test_var => "set"}, @test_var, if_emtpy: :error)
      end

      assert_raise Enviable.OptionError, ~r/unknown option `:default`/, fn ->
        Codex.fetch_env!(@test_var, default: "x")
      end
    end

    test "rejects invalid :if_empty values even when the variable is set" do
      System.put_env(@test_var, "set")

      for invalid <- [nil, false, true, :default, :raise, {:raise, "x"}, {:error, 1}] do
        assert_raise Enviable.OptionError, ~r/invalid `:if_empty` value/, fn ->
          Codex.fetch_env!(@test_var, if_empty: invalid)
        end
      end
    end
  end

  describe "fetch_env_once!/2 with :if_empty" do
    test "replaces an empty value and erases the variable" do
      System.put_env(@test_var, "")
      value = Codex.fetch_env_once!(@test_var, if_empty: "d")

      assert Value.secure?(value)
      assert to_string(value) == "d"
      assert System.get_env(@test_var) == nil
    end

    test "erases the variable before raising" do
      System.put_env(@test_var, "")

      assert_raise RuntimeError, "empty", fn ->
        Codex.fetch_env_once!(@test_var, if_empty: {:error, "empty"})
      end

      assert System.get_env(@test_var) == nil
    end
  end

  describe "take_env/1 and take_env!/1" do
    test "omits unset variables and keeps plain values as strings" do
      System.put_env("ENVIABLE_TAKE_A", "a")

      assert Codex.take_env(["ENVIABLE_TAKE_A", "ENVIABLE_TAKE_B"]) == %{
               "ENVIABLE_TAKE_A" => "a"
             }

      assert Codex.take_env([]) == %{}
    end

    test "secure entries are closures and stay in the environment" do
      System.put_env("ENVIABLE_TAKE_A", "a")
      System.put_env("ENVIABLE_TAKE_B", "b")

      env = Codex.take_env(secure: "ENVIABLE_TAKE_A", secure: ["ENVIABLE_TAKE_B"])

      assert env["ENVIABLE_TAKE_A"].() == "a"
      assert env["ENVIABLE_TAKE_B"].() == "b"
      assert System.get_env("ENVIABLE_TAKE_A") == "a"
      assert System.get_env("ENVIABLE_TAKE_B") == "b"
    end

    test "once entries are closures and are erased" do
      System.put_env("ENVIABLE_TAKE_A", "a")
      System.put_env("ENVIABLE_TAKE_B", "b")
      System.put_env("ENVIABLE_TAKE_C", "c")

      env = Codex.take_env(["ENVIABLE_TAKE_A", once: ["ENVIABLE_TAKE_B", "ENVIABLE_TAKE_C"]])

      assert env["ENVIABLE_TAKE_A"] == "a"
      assert env["ENVIABLE_TAKE_B"].() == "b"
      assert env["ENVIABLE_TAKE_C"].() == "c"
      assert System.get_env("ENVIABLE_TAKE_A") == "a"
      assert System.get_env("ENVIABLE_TAKE_B") == nil
      assert System.get_env("ENVIABLE_TAKE_C") == nil
    end

    test "uses the strongest mode when a name is repeated" do
      System.put_env("ENVIABLE_TAKE_A", "a")
      System.put_env("ENVIABLE_TAKE_B", "b")

      env =
        Codex.take_env([
          "ENVIABLE_TAKE_A",
          {:secure, "ENVIABLE_TAKE_A"},
          {:once, "ENVIABLE_TAKE_A"},
          "ENVIABLE_TAKE_B",
          {:secure, "ENVIABLE_TAKE_B"}
        ])

      assert env["ENVIABLE_TAKE_A"].() == "a"
      assert System.get_env("ENVIABLE_TAKE_A") == nil
      assert env["ENVIABLE_TAKE_B"].() == "b"
      assert System.get_env("ENVIABLE_TAKE_B") == "b"
    end

    test "keeps the stronger mode when a weaker one is requested later" do
      System.put_env("ENVIABLE_TAKE_A", "a")
      System.put_env("ENVIABLE_TAKE_B", "b")

      env =
        Codex.take_env([
          {:once, "ENVIABLE_TAKE_A"},
          {:secure, "ENVIABLE_TAKE_A"},
          "ENVIABLE_TAKE_A",
          {:secure, "ENVIABLE_TAKE_B"},
          "ENVIABLE_TAKE_B"
        ])

      assert env["ENVIABLE_TAKE_A"].() == "a"
      assert System.get_env("ENVIABLE_TAKE_A") == nil
      assert env["ENVIABLE_TAKE_B"].() == "b"
      assert System.get_env("ENVIABLE_TAKE_B") == "b"
    end

    test "the result works with get_env_map/3 and as_*" do
      System.put_env("ENVIABLE_TAKE_A", "4000")
      env = Codex.take_env([{:once, "ENVIABLE_TAKE_A"}])

      assert env |> Codex.get_env_map("ENVIABLE_TAKE_A") |> Codex.as_integer() == 4000
      assert env |> Codex.get_env_map("ENVIABLE_TAKE_B") |> Value.unset?()
    end

    test "rejects invalid entries" do
      assert_raise ArgumentError, ~r/expects a list/, fn -> Codex.take_env("A") end
      assert_raise ArgumentError, ~r/expects a name/, fn -> Codex.take_env([:a]) end
      assert_raise ArgumentError, ~r/expects a name/, fn -> Codex.take_env(other: "A") end
      assert_raise ArgumentError, ~r/expects variable names/, fn -> Codex.take_env(once: [:a]) end
    end

    test "take_env! returns the same result when everything is set" do
      System.put_env("ENVIABLE_TAKE_A", "a")
      System.put_env("ENVIABLE_TAKE_B", "b")

      env = Codex.take_env!(["ENVIABLE_TAKE_A", once: "ENVIABLE_TAKE_B"])

      assert env["ENVIABLE_TAKE_A"] == "a"
      assert env["ENVIABLE_TAKE_B"].() == "b"
      assert System.get_env("ENVIABLE_TAKE_B") == nil
    end

    test "take_env! lists every unset variable and erases nothing" do
      System.put_env("ENVIABLE_TAKE_A", "a")

      error =
        assert_raise Enviable.EnvTakeError, fn ->
          Codex.take_env!([
            {:once, "ENVIABLE_TAKE_A"},
            "ENVIABLE_TAKE_B",
            {:secure, "ENVIABLE_TAKE_C"}
          ])
        end

      assert error.envs == ["ENVIABLE_TAKE_B", "ENVIABLE_TAKE_C"]
      assert System.get_env("ENVIABLE_TAKE_A") == "a"
    end
  end

  describe "fetch_env_map!/3 with :if_empty" do
    test "replaces or raises for empty map values" do
      env = %{@test_var => ""}

      assert to_string(Codex.fetch_env_map!(env, @test_var, if_empty: "d")) == "d"

      assert_raise Enviable.EnvMapError, fn ->
        Codex.fetch_env_map!(env, @test_var, if_empty: :error)
      end

      assert_raise RuntimeError, "required", fn ->
        Codex.fetch_env_map!(env, @test_var, if_empty: :error, or_raise: "required")
      end
    end

    test "unwraps secure map values to check for empty" do
      env = Codex.secure_map(%{@test_var => ""})
      value = Codex.fetch_env_map!(env, @test_var, if_empty: "d")

      assert Value.secure?(value)
      assert to_string(value) == "d"
    end
  end

  defp clear(variables) do
    variables
    |> List.wrap()
    |> Enum.each(&System.delete_env/1)
  end
end
