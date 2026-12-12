defmodule Cockpit.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    # fails closed: no Access settings (or a bypass outside dev on 127.0.0.1) and the app does not start
    Cockpit.Access.Config.load!()
    Cockpit.Brain.Library.ensure_table()

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Cockpit.Supervisor]
    Supervisor.start_link(children(), opts)
  end

  @doc "What the application runs; the scheduler and the WhatsApp inbox only where they are on."
  def children do
    [
      CockpitWeb.Telemetry,
      Cockpit.Repo,
      {Ecto.Migrator,
       repos: Application.fetch_env!(:cockpit, :ecto_repos), skip: skip_migrations?()},
      {Phoenix.PubSub, name: Cockpit.PubSub},
      Cockpit.Access.Jwks,
      {Task.Supervisor, name: Cockpit.TaskSupervisor}
    ] ++
      jobs() ++
      Cockpit.WhatsApp.children() ++
      [
        # Start to serve requests, typically the last entry
        CockpitWeb.Endpoint
      ]
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    CockpitWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  # the scheduler (evening recap) only where `:cockpit, :jobs, enabled: true` (prod)
  defp jobs do
    if Keyword.get(Application.get_env(:cockpit, :jobs, []), :enabled, false),
      do: [Cockpit.Jobs],
      else: []
  end

  defp skip_migrations?() do
    # By default, sqlite migrations are run when using a release
    System.get_env("RELEASE_NAME") == nil
  end
end
