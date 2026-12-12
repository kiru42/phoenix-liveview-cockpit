defmodule Cockpit.Brain.Load do
  @moduledoc "The load of a day against its free time and « Prochaine tâche »."

  alias Cockpit.Brain
  alias Cockpit.Brain.{Line, Routines, Todos}

  @capacity_file "areas/work-life-balance/Capacity.md"
  @cap_day ~r/^- (mon|tue|wed|thu|fri|sat|sun):\s*([\dhm]+)/i
  @cap_date ~r/^- (\d{4}-\d{2}-\d{2}):\s*([\dhm]+)/
  @booked ~r/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/

  def capacity_file, do: @capacity_file

  @doc """
  Reads Capacity.md as the cockpit does (its defaults when the file or a line is missing): `%{days: %{"mon" =>
  minutes}, dates: %{"YYYY-MM-DD" => minutes}}`. Read even when private parts are hidden: it holds hours only.
  """
  def capacity(%Brain{} = brain) do
    base = %{
      days: %{
        "mon" => 120,
        "tue" => 120,
        "wed" => 120,
        "thu" => 120,
        "fri" => 120,
        "sat" => 90,
        "sun" => 180
      },
      dates: %{}
    }

    case File.read(Path.join(brain.root, @capacity_file)) do
      {:ok, text} ->
        Enum.reduce(String.split(text, "\n"), base, fn line, cap ->
          cond do
            match = Regex.run(@cap_day, line) ->
              [_, day, est] = match
              put_in(cap, [:days, String.downcase(day)], est_min(est))

            match = Regex.run(@cap_date, line) ->
              [_, date, est] = match
              put_in(cap, [:dates, date], est_min(est))

            true ->
              cap
          end
        end)

      _ ->
        base
    end
  end

  @doc "The free time of a day."
  def capacity_on(cap, %Date{} = day) do
    Map.get(cap.dates, Date.to_iso8601(day)) || Map.get(cap.days, Routines.dow(day), 0)
  end

  @doc """
  Everything a day's load needs, private parts hidden as everywhere; paused projects stay out. `busy` is the agenda's
  busy minutes per day (a function, nil without an agenda).
  """
  def planner(%Brain{} = brain, %Date{} = today, busy \\ nil) do
    paused = for f <- Brain.folders(brain), f.status == "paused", into: MapSet.new(), do: f.path

    %{
      today: today,
      todos: brain |> Brain.todos() |> Enum.reject(&(&1.folder in paused)),
      routines: brain |> Routines.list(today) |> Enum.reject(&(&1.folder in paused)),
      capacity: capacity(brain),
      busy: busy
    }
  end

  @doc "An estimate in minutes (« 1h30 » → 90); 0 when unreadable."
  def est_min(est) do
    est = est |> to_string() |> String.trim() |> String.downcase()

    case est != "" && Regex.run(~r/^(?:(\d+)h)?(?:(\d+)m?)?$/, est) do
      [_ | groups] ->
        [h, m] = Enum.map(groups ++ List.duplicate("", 2 - length(groups)), &int/1)
        h * 60 + m

      _ ->
        0
    end
  end

  defp int(""), do: 0
  defp int(n), do: String.to_integer(n)

  @doc "Minutes for people: « 45 min », « 1h », « 1h05 »."
  def fmt_min(n) when n < 60, do: "#{n} min"
  def fmt_min(n) when rem(n, 60) == 0, do: "#{div(n, 60)}h"

  def fmt_min(n),
    do: "#{div(n, 60)}h#{n |> rem(60) |> Integer.to_string() |> String.pad_leading(2, "0")}"

  defp monday(day), do: Date.add(day, -(Date.day_of_week(day) - 1))

  @doc """
  Where an open todo's estimate counts: its calendar booking, else its do-date, else its day due; an
  undated todo in progress counts today. A past one counts once, on today, as late. `{day, late, counted}`.
  """
  def load_day(todo, %Date{} = today) do
    at =
      cond do
        Regex.match?(@booked, todo.planned) -> binary_part(todo.planned, 0, 10)
        todo.plan != "" -> todo.plan
        Line.valid_day(todo.due) -> todo.due
        true -> ""
      end

    case Line.valid_day(at) do
      nil -> {today, false, todo.doing}
      day -> if Date.before?(day, today), do: {today, true, true}, else: {day, false, true}
    end
  end

  # The minutes a routine weighs on `day`: fixed days exactly, `N/week` spread over the days left this week (a later
  # week: N/7 a day), `Nd` projected from the last check-in.
  defp routine_load(_routine, 0, _today, _day), do: 0.0

  defp routine_load(routine, est, today, day) do
    case Routines.parse_every(routine.every) do
      {:sched, days, _} ->
        if MapSet.member?(days, Routines.dow(day)), do: est * 1.0, else: 0.0

      {:interval, n, _} ->
        if day == today do
          if routine.due_today or routine.done_today, do: est * 1.0, else: 0.0
        else
          next =
            case List.last(routine.dates) do
              nil -> today
              last -> last |> Date.from_iso8601!() |> Date.add(n)
            end

          next = if Date.compare(next, today) != :gt, do: Date.add(today, n), else: next
          if hits?(next, day, n), do: est * 1.0, else: 0.0
        end

      {:per_week, n, _} ->
        cond do
          monday(day) != monday(today) ->
            est * n / 7.0

          Date.before?(day, today) ->
            0.0

          true ->
            {from, to} = {Date.to_iso8601(monday(day)), Date.to_iso8601(today)}
            done = Enum.count(routine.dates, &(&1 >= from and &1 < to))
            left = max(n - done, 0)
            days_left = 7 - (Date.day_of_week(today) - 1)
            est * left / days_left
        end
    end
  end

  defp hits?(next, day, n) do
    cond do
      next == day -> true
      Date.after?(next, day) -> false
      true -> hits?(Date.add(next, n), day, n)
    end
  end

  @doc "Level of a load: red past the free time, amber past 90 %."
  def level(total, cap) do
    cond do
      cap >= 0 and total > cap -> "over"
      cap > 0 and total > cap * 0.9 -> "high"
      true -> "ok"
    end
  end

  @doc "The load of one day: todos counted there, routines, late todos (today only), the agenda."
  def day(planner, %Date{} = day) do
    {items, late_count, no_est, todos, late_min} =
      Enum.reduce(planner.todos, {[], 0, 0, 0, 0}, fn todo, {items, lc, ne, tm, lm} = acc ->
        {at, late, counted} = load_day(todo, planner.today)

        if counted and at == day do
          lc = if late, do: lc + 1, else: lc

          case est_min(todo.est) do
            0 -> {[todo | items], lc, ne + 1, tm, lm}
            m -> {[todo | items], lc, ne, tm + m, if(late, do: lm + m, else: lm)}
          end
        else
          acc
        end
      end)

    {routine_min, routine_items} =
      Enum.reduce(planner.routines, {0.0, []}, fn r, {total, shown} ->
        minutes = routine_load(r, est_min(r.est), planner.today, day)

        show =
          case Routines.parse_every(r.every) do
            {:sched, days, _} -> MapSet.member?(days, Routines.dow(day))
            {:interval, _, _} -> minutes > 0
            {:per_week, _, _} -> false
          end

        {total + minutes, if(show, do: [r | shown], else: shown)}
      end)

    routines = trunc(routine_min + 0.5)
    busy = if planner.busy, do: planner.busy.(day), else: 0
    own = todos - late_min + routines
    total = own + late_min + busy
    cap = capacity_on(planner.capacity, day)

    load = %{
      day: Date.to_iso8601(day),
      date: day,
      own: own,
      todos: todos,
      routines: routines,
      late: late_min,
      late_count: late_count,
      busy: busy,
      total: total,
      cap: cap,
      left: cap - total,
      level: level(todos + routines + busy, cap),
      no_est: no_est,
      items: Enum.reverse(items),
      routine_items: Enum.reverse(routine_items)
    }

    Map.merge(load, %{phrase: phrase(load), figure: "#{fig(own + late_min)} / #{fig(cap)}"})
  end

  defp fig(0), do: "0"
  defp fig(m) when m < 60, do: "#{m}m"
  defp fig(m), do: fmt_min(m)

  # A load as the Jour header says it: « 1h55 prévues · 1h en retard · 1h27 d'agenda · 8h libres · reste 3h38 ».
  defp phrase(load) do
    parts =
      [
        cond do
          load.own > 0 -> "#{fmt_min(load.own)} prévues"
          load.late == 0 and load.late_count == 0 and load.busy == 0 -> "rien de prévu"
          true -> nil
        end,
        cond do
          load.late > 0 -> "#{fmt_min(load.late)} en retard"
          load.late_count > 0 -> "#{load.late_count} en retard"
          true -> nil
        end,
        if(load.busy > 0, do: "#{fmt_min(load.busy)} d'agenda"),
        "#{fmt_min(load.cap)} libres",
        if(load.left >= 0,
          do: "reste #{fmt_min(load.left)}",
          else: "dépasse de #{fmt_min(-load.left)}"
        )
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.join(" · ")

    case load.level do
      "over" -> parts <> " — au-delà du temps libre"
      "high" -> parts <> " — presque plein"
      _ -> parts
    end
  end

  @doc "The best-scored open todo (« Prochaine tâche »), with why: `{todo, why}` or nil."
  def next(planner) do
    planner.todos
    |> Enum.reduce(nil, fn todo, best ->
      {points, why} = score(todo, planner.today)

      case best do
        {top, _, _} when points <= top -> best
        _ -> {points, todo, why}
      end
    end)
    |> case do
      nil -> nil
      {_, todo, why} -> {todo, why}
    end
  end

  @doc """
  Ranks an open todo for « Prochaine tâche » (`@cockpit/core/tasks` score): focus, do-date, booking, due, priority,
  goal.
  """
  def score(todo, %Date{} = today) do
    t = Date.to_iso8601(today)

    steps = [
      todo.doing && {30, "en focus"},
      cond do
        todo.plan == t -> {35, "prévue aujourd'hui"}
        todo.plan != "" and todo.plan < t -> {25, "prévue et pas faite"}
        true -> nil
      end,
      (String.length(todo.planned) >= 10 and binary_part(todo.planned, 0, 10) == t) &&
        {35, "bloquée à l'agenda"},
      case Todos.period(todo.due) do
        {_, last} ->
          days = Date.diff(last, today)

          cond do
            days < 0 -> {50 + min(20, -days * 2), "en retard"}
            days == 0 -> {40, "échéance aujourd'hui"}
            days <= 7 -> {22 - 2 * days, "échéance dans #{days} j"}
            days <= 31 -> {5, nil}
            true -> nil
          end

        nil ->
          nil
      end,
      case todo.prio do
        "high" -> {25, "priorité haute"}
        "low" -> {-15, nil}
        _ -> nil
      end,
      cond do
        todo.goals != [] -> {10, nil}
        todo.meta -> {5, nil}
        true -> nil
      end
    ]

    Enum.reduce(steps, {0, []}, fn
      {points, why}, {total, whys} -> {total + points, if(why, do: whys ++ [why], else: whys)}
      _, acc -> acc
    end)
  end
end
