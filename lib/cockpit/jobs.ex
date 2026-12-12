defmodule Cockpit.Jobs do
  @moduledoc """
  The scheduler: every minute it checks what is due. « Récap du soir » goes once a day at 21:00 in Paris (or later
  that evening after a restart) to every subscribed browser of this instance. Jobs never write anything but the port's
  own SQLite (`job_runs`). Started only with `:cockpit, :jobs, enabled: true` (prod).
  """
  use GenServer
  require Logger

  import Ecto.Query
  alias Cockpit.Repo

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(_opts) do
    schedule()
    {:ok, %{}}
  end

  @impl true
  def handle_info(:tick, state) do
    try do
      run_due(Cockpit.Clock.now())
    rescue
      error -> Logger.warning("jobs: " <> String.slice(Exception.message(error), 0, 200))
    end

    schedule()
    {:noreply, state}
  end

  defp schedule, do: Process.send_after(self(), :tick, :timer.seconds(60))

  @doc "Runs the jobs due at `now` (once per day each): `[{name, result}]`."
  def run_due(%DateTime{} = now) do
    paris = DateTime.shift_zone!(now, "Europe/Paris", Tz.TimeZoneDatabase)
    day = paris |> DateTime.to_date() |> Date.to_iso8601()

    for {name, hour, fun} <- [{"recap", 21, &recap/1}], paris.hour >= hour, not ran?(name, day) do
      result = fun.(DateTime.to_date(paris))

      Repo.insert_all("job_runs", [%{name: name, day: day, result: result}],
        on_conflict: :nothing
      )

      Logger.info("job #{name} #{day}: #{result}")
      {name, result}
    end
  end

  defp ran?(name, day),
    do: Repo.exists?(from r in "job_runs", where: r.name == ^name and r.day == ^day)

  @doc "Today's recap to every subscription; nothing to say, or nobody subscribed: nothing sent."
  def recap(%Date{} = today) do
    if Cockpit.Push.count() == 0 do
      "no subscription"
    else
      case Cockpit.Brain.Recap.recap(Cockpit.Brain.configured(), today) do
        nil ->
          "nothing to say"

        push ->
          {sent, error} = Cockpit.Push.send_all(push)
          "sent to #{sent}" <> if(error, do: " (#{error})", else: "")
      end
    end
  end
end
