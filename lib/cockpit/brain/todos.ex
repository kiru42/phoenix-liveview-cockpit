defmodule Cockpit.Brain.Todos do
  @moduledoc "Todo lines and due dates: parsing, French labels, and the day's agenda."

  alias Cockpit.Brain.Todo

  @months ~w(janv. févr. mars avr. mai juin juil. août sept. oct. nov. déc.)
  @field ~r/\[([a-z]+)::\s*([^\]]*)\]/
  @due ~r/^(\d{4})(?:-(\d{2})(?:-(\d{2}))?|-Q([1-4]))?$/
  @estimate ~r/^(?:(\d+)h)?(?:(\d+)m?)?$/

  @doc "Reads one Roadmap line as an open todo. Ticked lines, routines (`every::`) and indented subtasks are not todos."
  def parse(line) do
    with "- [ ] " <> rest <- String.trim_trailing(line, " ") |> String.trim_trailing("\r"),
         fields = fields(rest),
         false <- Map.has_key?(fields, "every") do
      %Todo{
        text: @field |> Regex.replace(rest, "") |> String.split() |> Enum.join(" "),
        due: Map.get(fields, "due", ""),
        est: Map.get(fields, "est", ""),
        goal: Map.get(fields, "goal", "")
      }
    else
      _ -> nil
    end
  end

  defp fields(rest) do
    for [_, key, value] <- Regex.scan(@field, rest), into: %{}, do: {key, String.trim(value)}
  end

  @doc """
  Puts dated todos in three groups, each sorted by the start of its due period then text: overdue once the period
  has ended, today when due that very day, upcoming otherwise (a month still running is upcoming).
  """
  def plan(todos, %Date{} = today) do
    {dated, undated} =
      Enum.reduce(todos, {[], 0}, fn todo, {dated, undated} ->
        case period(todo.due) do
          nil ->
            {dated, undated + 1}

          {first, last} ->
            {[{first, last, %{todo | due_label: due_label(todo.due, today)}} | dated], undated}
        end
      end)

    sorted =
      Enum.sort_by(dated, fn {first, _, todo} -> {Date.to_gregorian_days(first), todo.text} end)

    today_text = Date.to_iso8601(today)

    groups =
      Enum.group_by(
        sorted,
        fn {_, last, todo} ->
          cond do
            Date.before?(last, today) -> :overdue
            todo.due == today_text -> :today
            true -> :upcoming
          end
        end,
        fn {_, _, todo} -> todo end
      )

    %{
      overdue: Map.get(groups, :overdue, []),
      today: Map.get(groups, :today, []),
      upcoming: Map.get(groups, :upcoming, []),
      undated: undated
    }
  end

  @doc "The first and last day of a due: a day, a month (2026-12), a quarter (2027-Q1) or a year."
  def period(due) do
    case Regex.run(@due, due) do
      [_, year] ->
        year = String.to_integer(year)
        {Date.new!(year, 1, 1), Date.new!(year, 12, 31)}

      [_, year, month] ->
        with {:ok, first} <- Date.new(String.to_integer(year), String.to_integer(month), 1) do
          {first, Date.end_of_month(first)}
        else
          _ -> nil
        end

      [_, _year, _month, _day] ->
        case Date.from_iso8601(due) do
          {:ok, day} -> {day, day}
          _ -> nil
        end

      [_, year, "", "", quarter] ->
        first = Date.new!(String.to_integer(year), (String.to_integer(quarter) - 1) * 3 + 1, 1)
        {first, first |> Date.shift(month: 2) |> Date.end_of_month()}

      nil ->
        nil
    end
  end

  @doc "A due in plain French: « 7 déc. », « 15 janv. 2027 », « nov. 2026 », « T1 2027 »."
  def due_label(due, %Date{} = today) do
    case {Regex.run(@due, due), period(due)} do
      {_, nil} ->
        due

      {[_, year], _} ->
        year

      {[_, _, _], {first, _}} ->
        "#{month(first)} #{first.year}"

      {[_, _, _, _], {first, _}} ->
        if first.year == today.year,
          do: "#{first.day} #{month(first)}",
          else: "#{first.day} #{month(first)} #{first.year}"

      {[_, year, "", "", quarter], _} ->
        "T#{quarter} #{year}"
    end
  end

  defp month(date), do: Enum.at(@months, date.month - 1)

  @doc "An estimate for people: 30m → « 30 min », 2h → « 2 h », 1h30m → « 1 h 30 »."
  def estimate_label(""), do: ""

  def estimate_label(est) do
    case Regex.run(@estimate, String.trim(est)) do
      [_, hours, minutes] when hours != "" -> "#{hours} h #{minutes}"
      [_, hours] when hours != "" -> "#{hours} h"
      [_, "", minutes] -> "#{minutes} min"
      _ -> est
    end
  end
end
