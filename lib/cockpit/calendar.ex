defmodule Cockpit.Calendar do
  @moduledoc """
  The agenda the planner counts as busy time (read only: nothing here ever writes a calendar). The source is a
  behaviour; Google Calendar needs credentials this service does not have, so production runs with no agenda
  (`:cockpit, :calendar` unset) until the owner gives cockpit-phoenix its own read access. Tests use `Fixed`.
  """

  @callback name() :: String.t()
  @callback events(Date.t()) :: [map()]

  def source, do: Application.get_env(:cockpit, :calendar)

  @doc "A function day -> busy minutes, or nil without an agenda."
  def busy do
    case source() do
      nil -> nil
      module -> &busy_minutes(module.events(&1))
    end
  end

  @doc "The time the events take, overlaps merged (a nested session counts once)."
  def busy_minutes(events) do
    events
    |> Enum.flat_map(fn event ->
      case {minutes(event.start), minutes(event.end)} do
        {{:ok, start}, {:ok, stop}} when stop > start -> [{start, stop}]
        _ -> []
      end
    end)
    |> Enum.sort()
    |> Enum.reduce({0, -1}, fn {start, stop}, {total, until} ->
      cond do
        start > until -> {total + stop - start, stop}
        stop > until -> {total + stop - until, stop}
        true -> {total, until}
      end
    end)
    |> elem(0)
  end

  defp minutes(hm) do
    with [h, m] <- String.split(hm, ":", parts: 2),
         {h, ""} <- Integer.parse(String.trim(h)),
         {m, ""} <- Integer.parse(String.trim(m)) do
      {:ok, h * 60 + m}
    else
      _ -> :error
    end
  end

  defmodule Fixed do
    @moduledoc "The same events every day: tests and demos (1 h busy, overlaps merged)."
    @behaviour Cockpit.Calendar

    @impl true
    def name, do: "fixed"

    @impl true
    def events(_day) do
      [
        %{title: "Réunion", start: "10:00", end: "10:45", calendar: "Travail"},
        %{title: "Point", start: "10:30", end: "11:00", calendar: "Travail"}
      ]
    end
  end
end
