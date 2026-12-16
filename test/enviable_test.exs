defmodule EnviableTest do
  use ExUnit.Case, async: false

  doctest Enviable, import: true

  @test_var "ENVIABLE_TEST_VAR"
  @test_var_atom :ENVIABLE_TEST_VAR

  @variables [
    @test_var,
    "DECIMAL",
    "DURATION",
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
    "UNSET"
  ]

  setup do
    clear(@variables)

    on_exit(fn -> clear(@variables) end)

    :ok
  end

  describe "Enviable wraps System env functions" do
    test "get_env/put_env/delete_env" do
      assert Enviable.get_env(@test_var) == nil
      assert Enviable.get_env(@test_var, "SAMPLE") == "SAMPLE"

      assert Enviable.fetch_env(@test_var) == :error

      message = "could not fetch environment variable #{inspect(@test_var)} because it is not set"
      assert_raise System.EnvError, message, fn -> Enviable.fetch_env!(@test_var) end

      Enviable.put_env(@test_var, "SAMPLE")

      assert Enviable.get_env(@test_var) == "SAMPLE"
      assert Enviable.get_env()[@test_var] == "SAMPLE"
      assert Enviable.fetch_env(@test_var) == {:ok, "SAMPLE"}
      assert Enviable.fetch_env!(@test_var) == "SAMPLE"

      Enviable.delete_env(@test_var)
      assert Enviable.get_env(@test_var) == nil

      assert_raise ArgumentError, ~r[cannot execute System.put_env/2 for key with \"=\"], fn ->
        Enviable.put_env("FOO=BAR", "BAZ")
      end
    end

    test "put_env/2" do
      Enviable.put_env(%{@test_var => "MAP_STRING"})
      assert Enviable.get_env(@test_var) == "MAP_STRING"

      Enviable.put_env([{@test_var_atom, "KW_ATOM"}])
      assert Enviable.get_env(@test_var) == "KW_ATOM"

      Enviable.put_env([{@test_var_atom, nil}])
      assert Enviable.get_env(@test_var) == nil
    end
  end

  describe "test cases from discovered bugs" do
    test "get_env_as_boolean works with UNSET and downcase" do
      assert false == Enviable.get_env_as_boolean("UNSET", downcase: true)
    end

    test "get_env_as_list works with UNSET and default" do
      assert [] == Enviable.get_env_as_list("UNSET", default: [])
    end
  end

  describe "get_env_as_timeout/2" do
    test "accepts the keyword argument form of `to_timeout/1` as default" do
      assert 30_000 = Enviable.get_env_as_timeout("UNSET", second: 30)
    end

    test "accepts explicit defaults" do
      assert 30_000 = Enviable.get_env_as_timeout("UNSET", default: "30s")
    end

    test "rejects unknown options alongside explicit defaults" do
      assert_raise Enviable.OptionError, ~r/unknown option `:second`/, fn ->
        Enviable.get_env_as_timeout("UNSET", default: "30s", second: 30)
      end
    end
  end

  describe "fetch_env_as drops :default" do
    test "invalid defaults are not validated" do
      System.put_env(@test_var, "7")

      assert {:ok, 7} == Enviable.fetch_env_as(@test_var, :integer, default: 3.5)
      assert 7 == Enviable.fetch_env_as!(@test_var, :integer, default: 3.5)
      assert {:ok, 7} == Enviable.fetch_env_as_integer(@test_var, default: 3.5)
      assert 7 == Enviable.fetch_env_as_integer!(@test_var, default: 3.5)
    end

    test "defaults for encoded and list conversions are dropped" do
      System.put_env(@test_var, Base.encode16("7"))
      assert {:ok, 7} == Enviable.fetch_env_as_base16(@test_var, as: :integer, default: :bad)

      System.put_env(@test_var, "1,2")
      assert [1, 2] == Enviable.fetch_env_as_list!(@test_var, as: :integer, default: [1, "mixed"])
    end

    test "unset variables are still errors" do
      assert :error == Enviable.fetch_env_as(@test_var, :integer, default: 5)

      assert_raise System.EnvError, fn ->
        Enviable.fetch_env_as!(@test_var, :integer, default: 5)
      end
    end

    test "other options are still validated" do
      System.put_env(@test_var, "7")

      assert_raise Enviable.OptionError, ~r/unknown option `:bsae`/, fn ->
        Enviable.fetch_env_as(@test_var, :integer, default: 5, bsae: 16)
      end
    end
  end

  describe ":if_empty" do
    test "get_env/2 keyword form" do
      System.put_env(@test_var, "")

      assert Enviable.get_env(@test_var, default: "d") == ""
      assert Enviable.get_env(@test_var, default: "d", if_empty: :default) == "d"
      assert Enviable.get_env(@test_var, if_empty: :default) == nil
    end

    test "get_env_as/3 with if_empty: :default applies the conversion default" do
      System.put_env(@test_var, "")

      assert Enviable.get_env_as(@test_var, :integer, default: 4000, if_empty: :default) == 4000
      assert Enviable.get_env_as_integer(@test_var, default: 4000, if_empty: :default) == 4000
      assert Enviable.get_env_as_boolean(@test_var, if_empty: :default) == false
      assert Enviable.get_env_as(@test_var, {:list, :integer}, if_empty: :default) == nil

      assert_raise RuntimeError, "required", fn ->
        Enviable.get_env_as(@test_var, :integer, if_empty: :default, or_raise: "required")
      end
    end

    test "get_env_as/3 with if_empty: :raise uses :or_raise" do
      System.put_env(@test_var, "")

      assert_raise System.EnvError, fn ->
        Enviable.get_env_as(@test_var, :integer, default: 4000, if_empty: :raise)
      end

      assert_raise RuntimeError, "required", fn ->
        Enviable.get_env_as(@test_var, :integer, if_empty: :raise, or_raise: "required")
      end

      assert_raise RuntimeError, "empty", fn ->
        Enviable.get_env_as(@test_var, :integer,
          if_empty: {:raise, "empty"},
          or_raise: "required"
        )
      end
    end

    test "get_env_as/3 leaves unset and set values alone" do
      assert Enviable.get_env_as(@test_var, :integer, default: 4000, if_empty: :raise) == 4000

      System.put_env(@test_var, "5")
      assert Enviable.get_env_as(@test_var, :integer, if_empty: :raise) == 5
    end

    test "get_env_as/3 rejects fetch-family values" do
      assert_raise Enviable.OptionError, ~r/invalid `:if_empty` value/, fn ->
        Enviable.get_env_as(@test_var, :integer, if_empty: "4000")
      end
    end

    test "fetch_env_as/3 returns :error for :error forms" do
      System.put_env(@test_var, "")

      assert Enviable.fetch_env_as(@test_var, :integer, if_empty: "4000") == {:ok, 4000}
      assert Enviable.fetch_env_as(@test_var, :integer, if_empty: :error) == :error

      assert Enviable.fetch_env_as(@test_var, :integer,
               if_empty: %Enviable.Value{name: "X", value: nil}
             ) ==
               :error

      assert Enviable.fetch_env_as_integer(@test_var, if_empty: "4000") == {:ok, 4000}
    end

    test "fetch_env_as/3 rejects {:error, message}" do
      for value <- ["", "4000"] do
        System.put_env(@test_var, value)

        assert_raise Enviable.OptionError,
                     ~r/invalid `:if_empty` value \(expected a string, Value, or :error\)/,
                     fn ->
                       Enviable.fetch_env_as(@test_var, :integer, if_empty: {:error, "empty"})
                     end
      end
    end

    test "fetch_env_as/3 validates :if_empty even when unset" do
      for invalid <- [:default, :raise] do
        assert_raise Enviable.OptionError, ~r/invalid `:if_empty` value/, fn ->
          Enviable.fetch_env_as(@test_var, :integer, if_empty: invalid)
        end
      end
    end

    test "fetch_env_as/3 accepts an unset Value as the variable" do
      unset = %Enviable.Value{name: @test_var, value: nil}
      assert Enviable.fetch_env_as(unset, :integer, if_empty: "4000") == :error
    end

    test "fetch_env_as!/3 and fetch_env!/2" do
      System.put_env(@test_var, "")

      assert Enviable.fetch_env_as!(@test_var, :integer, if_empty: "4000") == 4000
      assert Enviable.fetch_env_as_integer!(@test_var, if_empty: "4000") == 4000
      assert Enviable.fetch_env!(@test_var, if_empty: "d") == "d"

      assert_raise RuntimeError, "required", fn ->
        Enviable.fetch_env_as!(@test_var, :integer, if_empty: :error, or_raise: "required")
      end

      assert_raise System.EnvError, fn -> Enviable.fetch_env!(@test_var, if_empty: :error) end

      assert_raise Enviable.OptionError, fn ->
        Enviable.fetch_env_as!(@test_var, :integer, if_empty: :raise)
      end
    end
  end

  defp clear(variables) do
    variables
    |> List.wrap()
    |> Enum.each(&System.delete_env/1)
  end
end
