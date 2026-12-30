defmodule HamsterTravel.MixProject do
  use Mix.Project

  def project do
    [
      app: :hamster_travel,
      version: "0.1.0",
      elixir: "~> 1.19",
      elixirc_options: [warnings_as_errors: true],
      elixirc_paths: elixirc_paths(Mix.env()),
      compilers: [:boundary] ++ Mix.compilers(),
      boundary: [default: [check: [aliases: true]]],
      listeners: [Phoenix.CodeReloader],
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps()
    ]
  end

  def cli do
    [preferred_envs: ["test.e2e": :test]]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [
      mod: {HamsterTravel.Application, []},
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      # phoenix framework
      {:phoenix, "~> 1.8.0"},
      {:bandit, "~> 1.12"},

      # database
      {:phoenix_ecto, "~> 4.4"},
      {:ecto_sql, "~> 3.6"},
      {:postgrex, ">= 0.0.0"},
      {:ecto_autoslug_field, "~> 3.0"},

      # UI
      {:phoenix_live_view, "~> 1.0"},
      {:phoenix_html, "~> 4.0"},
      {:html_sanitize_ex, "~> 1.4"},
      {:mdex, "~> 0.16.0"},
      {:mdex_native, "~> 0.5.0"},
      {:floki, "~> 0.38"},
      {:petal_components, "~> 4.18"},
      {:live_select, "~> 1.0"},
      {:live_stash, "~> 1.0"},

      # assets
      {:esbuild, "~> 0.2", runtime: Mix.env() == :dev},
      {:tailwind, "~> 0.5", runtime: Mix.env() == :dev},
      {
        :heroicons,
        github: "tailwindlabs/heroicons",
        tag: "v2.2.0",
        app: false,
        compile: false,
        sparse: "optimized"
      },

      # hashing, random
      {:bcrypt_elixir, "~> 4.0"},
      {:secure_random, "~> 0.5"},

      # http client
      {:req, "~> 0.5"},

      # i18n, l10n
      {:gettext, "~> 1.1"},
      {:ex_cldr, "~> 2.23"},
      {:ex_cldr_dates_times, "~> 2.0"},
      {:ex_cldr_numbers, "~> 2.0"},
      {:tz, "~> 0.28.4"},

      # (de)serialization
      {:jason, "~> 1.2"},
      {:yaml_elixir, "~> 2.13"},

      # file uploads
      {:waffle, "~> 2.0"},
      {:waffle_ecto, "~> 0.1"},
      {:ex_aws, "~> 2.6"},
      {:ex_aws_s3, "~> 2.5"},
      {:sweet_xml, "~> 0.7"},

      # math formulas - used for backpack packing templates
      {:abacus, "~> 2.0"},

      # money
      {:ex_money, "~> 6.2"},
      {:ex_money_sql, "~> 2.3"},

      # PDF generation
      {:chromic_pdf, "~> 1.16"},

      # observability
      {:phoenix_live_dashboard, "~> 0.8"},
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      {:telemetry_metrics_statsd, "~> 0.7"},

      # test/lint/dev tools
      {:boundary, "~> 0.12", runtime: false},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:lazy_html, ">= 0.1.0", only: :test},
      {:credo, "~> 1.6", only: [:dev, :test], runtime: false},
      {:live_debugger, "~> 1.0", only: :dev},
      {:tidewave, "~> 0.2", only: :dev}
    ]
  end

  # Aliases are shortcuts or tasks specific to the current project.
  # For example, to install project dependencies and perform other setup tasks, run:
  #
  #     $ mix setup
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      dev: "cmd bash scripts/dev",
      setup: [
        "deps.get",
        "localize.download_locales",
        "ecto.setup",
        "assets.setup",
        "assets.build"
      ],
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: [
        "localize.download_locales",
        "ecto.create --quiet",
        "ecto.migrate --quiet",
        "test"
      ],
      "assets.setup": ["assets.npm.install", "esbuild.install --if-missing"],
      "assets.npm.install": ["cmd --cd assets npm install"],
      "assets.npm.update": ["cmd --cd assets npm update"],
      "assets.build": ["assets.npm.install", "tailwind default", "esbuild default"],
      "assets.deploy": [
        "assets.npm.install",
        "tailwind default --minify",
        "esbuild default --minify",
        "phx.digest"
      ],
      "deploy.build": [
        "cmd --cd deployment go test ./...",
        "cmd --cd deployment go vet ./...",
        "cmd --cd deployment go build -trimpath -o /tmp/hamster-deploy ./cmd/hamster-deploy",
        "deploy.install"
      ],
      "deploy.help": ["cmd /usr/local/sbin/hamster-deploy help"],
      "deploy.service.install": [
        "cmd --cd deployment go test ./...",
        "cmd --cd deployment go vet ./...",
        "cmd --cd deployment go build -trimpath -o /tmp/hamster-deploy ./cmd/hamster-deploy",
        "deploy.install_service"
      ],
      "deploy.status": ["deploy.privileged status"],
      "deploy.releases": ["deploy.privileged releases"],
      "deploy.run": ["cmd systemctl --no-ask-password start hamster-travel-deploy.service"],
      "deploy.rollback": ["deploy.privileged rollback"],
      "db.prod.backup": ["cmd scripts/backup-production"],
      "db.prod.upload": ["cmd scripts/upload-production-backup-s3"],
      "db.prod.restore.test": ["cmd scripts/restore-test-production-backup"],
      "infra.prod.backup": ["cmd scripts/backup-production-infra"],
      "backup.prod.check": ["cmd scripts/check-production-backup-freshness"],
      gettext: [
        "gettext.extract",
        "gettext.merge priv/gettext/en/LC_MESSAGES/default.po priv/gettext/default.pot",
        "gettext.merge priv/gettext/ru/LC_MESSAGES/default.po priv/gettext/default.pot"
      ]
    ]
  end
end
