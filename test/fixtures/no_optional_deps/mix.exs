defmodule NoOptionalDeps.MixProject do
  use Mix.Project

  # A consumer project that depends only on Enviable, without any of its optional
  # dependencies (castore, credo, decimal, jason). See README.md.
  #
  # `build_path` and `deps_path` live under `_build` so that the formatter and Credo,
  # which glob `test/`, never see this fixture's dependencies. They are absolute because
  # Mix resolves them from the current directory, which is the root while Enviable itself
  # is compiled.
  @root Path.expand("../../..", __DIR__)
  @build Path.join([@root, "_build", "no_optional_deps"])

  def project do
    [
      app: :no_optional_deps,
      version: "0.1.0",
      elixir: "~> 1.17",
      build_path: Path.join(@build, "build"),
      deps_path: Path.join(@build, "deps"),
      lockfile: Path.join(__DIR__, "mix.lock"),
      elixirc_options: [warnings_as_errors: true],
      deps: [{:enviable, path: @root}]
    ]
  end

  def application, do: [extra_applications: [:logger]]
end
