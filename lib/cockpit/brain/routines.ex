defmodule Cockpit.Brain.Routines do
  @moduledoc """
  Routines: recurring habits (`- [ ] Text [every:: …]`) with how they stand today (`@cockpit/core/routines`), and
  their check-ins in each folder's `Routine Log.md`.
  """

  import Bitwise, only: [<<<: 2]

  alias Cockpit.Brain
  alias Cockpit.Brain.{Change, Line, TodoWrite, Todos, Tx, Write}

  @parts ~w(morning afternoon evening anytime)
  @dows ~w(sun mon tue wed thu fri sat)
  @dow_fr %{
    "mon" => {"lun", "lundi"},
    "tue" => {"mar", "mardi"},
    "wed" => {"mer", "mercredi"},
    "thu" => {"jeu", "jeudi"},
    "fri" => {"ven", "vendredi"},
    "sat" => {"sam", "samedi"},
    "sun" => {"dim", "dimanche"}
  }
  @log ~r/^- (\d{4}-\d{2}-\d{2}) · (.+)$/
  @header "# Routine Log\n\nOne line per check-in of a recurring routine (`[every:: …]` in `Roadmap.md`), newest first. Written by the cockpit and by agents: `- YYYY-MM-DD · <routine text>`; a day excused without breaking the streak ends with ` · skip`.\n\n"

  defmodule Routine do
    @moduledoc "A routine and how it stands today."
    defstruct id: "",
              hash: "",
              text: "",
              name: "",
              every: "",
              cadence: "",
              part: "anytime",
              est: "",
              est_label: "",
              folder: "",
              folder_title: "",
              due_today: false,
              done_today: false,
              skipped: false,
              streak: 0,
              unit: "",
              grace: false,
              progress: nil,
              dates: [],
              skips: []
  end

  def parts, do: @parts

  def part_label("morning"), do: "Matin"
  def part_label("afternoon"), do: "Après-midi"
  def part_label("evening"), do: "Soir"
  def part_label(_), do: "N'importe quand"

  @doc """
  Reads `[when::]` as the cockpit does: English or French names, or a time (20:00 = evening); nothing or unreadable =
  anytime.
  """
  def part_of(when_) do
    value = when_ |> to_string() |> String.trim() |> String.downcase()

    cond do
      value in ["morning", "matin"] -> "morning"
      value in ["afternoon", "après-midi", "apres-midi", "midi"] -> "afternoon"
      value in ["evening", "soir"] -> "evening"
      value in ["anytime", "n'importe quand"] -> "anytime"
      true -> time_part(Regex.run(~r/^(\d{1,2})(?:[:h](\d{2})?)?$/, value))
    end
  end

  defp time_part([_, hour | minute]) do
    hour = String.to_integer(hour)

    minute =
      case minute do
        [m] when m != "" -> String.to_integer(m)
        _ -> 0
      end

    cond do
      hour >= 24 or minute >= 60 -> "anytime"
      hour < 12 -> "morning"
      hour < 18 -> "afternoon"
      true -> "evening"
    end
  end

  defp time_part(_), do: "anytime"

  @doc false
  def parse_every(every) do
    every = every |> String.trim() |> String.downcase()
    all = MapSet.new(@dows)

    cond do
      every == "day" ->
        {:sched, all, "tous les jours"}

      every == "weekdays" ->
        {:sched, MapSet.new(~w(mon tue wed thu fri)), "en semaine"}

      match = Regex.run(~r/^(\d)\/week$/, every) ->
        [_, n] = match
        {:per_week, String.to_integer(n), "#{n}×/semaine"}

      match = Regex.run(~r/^(\d{1,2})d$/, every) ->
        n = match |> List.last() |> String.to_integer()
        {:interval, n, if(n == 2, do: "un jour sur deux", else: "tous les #{n} jours")}

      true ->
        days = every |> String.split(",") |> Enum.filter(&Map.has_key?(@dow_fr, &1))

        case Enum.uniq(days) do
          [] -> {:sched, all, every}
          [day] -> {:sched, MapSet.new([day]), "le " <> elem(@dow_fr[day], 1)}
          days -> {:sched, MapSet.new(days), Enum.map_join(days, ", ", &elem(@dow_fr[&1], 0))}
        end
    end
  end

  @doc false
  def dow(%Date{} = day), do: Enum.at(@dows, rem(Date.day_of_week(day), 7))

  @doc """
  How a routine stands on `today` from its check-in days and excused days (both sorted, YYYY-MM-DD): due, done,
  streak (« never miss twice »), progress of a « N per week » since Monday.
  """
  def status(every, dates, skips, %Date{} = today) do
    done = MapSet.new(dates)
    skip = MapSet.new(skips)
    t = Date.to_iso8601(today)
    done_today = t in done
    last = dates |> Enum.filter(&(&1 <= t)) |> List.last() || ""

    base = %Routine{done_today: done_today, skipped: t in skip and not done_today}

    case parse_every(every) do
      {:sched, days, label} ->
        sched(%{base | cadence: label}, days, dates, done, skip, today, t)

      {:per_week, n, label} ->
        per_week(%{base | cadence: label}, n, dates, skips, today, t)

      {:interval, n, label} ->
        interval(%{base | cadence: label}, n, dates, skips, done, today, t, last)
    end
  end

  defp sched(r, days, dates, done, skip, today, t) do
    first = List.first(dates) || t

    {streak, latest} =
      Enum.reduce_while(0..799, {0, 0, 0, today}, fn _, {streak, misses, latest, day} ->
        key = Date.to_iso8601(day)
        next = Date.add(day, -1)

        cond do
          not MapSet.member?(days, dow(day)) ->
            {:cont, {streak, misses, latest, next}}

          key in done ->
            latest = if key != t and latest == 0, do: 2, else: latest
            {:cont, {streak + 1, 0, latest, next}}

          key == t or key in skip ->
            {:cont, {streak, misses, latest, next}}

          key < first ->
            {:halt, {streak, misses, latest, next}}

          misses + 1 > 1 ->
            {:halt, {streak, misses + 1, latest, next}}

          true ->
            {:cont, {streak, misses + 1, if(latest == 0, do: 1, else: latest), next}}
        end
      end)
      |> then(fn {streak, _, latest, _} -> {streak, latest} end)

    %{
      r
      | due_today: MapSet.member?(days, dow(today)) and not r.skipped,
        streak: streak,
        grace: latest == 1 and streak > 0 and not r.done_today and not r.skipped,
        unit: if(MapSet.size(days) == 7, do: "j", else: "fois")
    }
  end

  defp per_week(r, n, dates, skips, today, t) do
    week_start = Date.add(today, -(Date.day_of_week(today) - 1))

    in_week = fn days, start ->
      {from, to} = {Date.to_iso8601(start), start |> Date.add(7) |> Date.to_iso8601()}
      Enum.count(days, &(&1 >= from and &1 < to))
    end

    ws = Date.to_iso8601(week_start)
    count = Enum.count(dates, &(&1 >= ws and &1 <= t))
    target = max(n - in_week.(skips, week_start), 0)
    streak = if count >= target, do: 1, else: 0

    {streak, last_week_missed} =
      Enum.reduce_while(0..119, {streak, 0, false, Date.add(week_start, -7)}, fn i,
                                                                                 {streak, misses,
                                                                                  missed, week} ->
        {kept, excused} = {in_week.(dates, week), in_week.(skips, week)}

        cond do
          kept >= max(n - excused, 0) and (kept > 0 or excused > 0) ->
            {:cont, {streak + 1, 0, missed, Date.add(week, -7)}}

          misses + 1 > 1 ->
            {:halt, {streak, misses + 1, missed, week}}

          true ->
            {:cont, {streak, misses + 1, missed or i == 0, Date.add(week, -7)}}
        end
      end)
      |> then(fn {streak, _, missed, _} -> {streak, missed} end)

    %{
      r
      | progress: %{count: count, target: target},
        due_today: count < target and not r.skipped,
        unit: "sem",
        streak: streak,
        grace: last_week_missed and streak > 0 and count < target
    }
  end

  defp interval(r, n, dates, skips, done, today, t, last) do
    both = (dates ++ skips) |> Enum.filter(&(&1 <= t)) |> Enum.uniq() |> Enum.sort()
    parse = fn day -> Date.from_iso8601!(day) end
    since = if both == [], do: 1 <<< 30, else: Date.diff(today, parse.(List.last(both)))
    r = %{r | due_today: since >= n, unit: "fois"}

    if since <= 2 * n and last != "" do
      indexed = both |> Enum.with_index() |> Enum.reverse()

      streak =
        Enum.reduce_while(indexed, 1, fn {day, i}, streak ->
          cond do
            i == 0 ->
              {:halt, streak}

            day > last ->
              {:cont, streak}

            Date.diff(parse.(day), parse.(Enum.at(both, i - 1))) <= 2 * n ->
              {:cont, if(Enum.at(both, i - 1) in done, do: streak + 1, else: streak)}

            true ->
              {:halt, streak}
          end
        end)

      %{r | streak: streak, grace: since > n}
    else
      r
    end
  end

  @doc false
  def parse_log(text) do
    for line <- String.split(text, "\n"),
        [_, date, raw] <- [Regex.run(@log, String.trim_trailing(line, "\r"))] do
      raw = String.trim(raw)

      case String.split(raw, " · skip") do
        [key, ""] -> %{date: date, key: key, skip: true}
        _ -> %{date: date, key: raw, skip: false}
      end
    end
  end

  defp format_log(entries) do
    entries
    |> Enum.sort(fn a, b -> a.date > b.date or (a.date == b.date and a.key <= b.key) end)
    |> Enum.map_join(fn e -> "- #{e.date} · #{e.key}#{if e.skip, do: " · skip", else: ""}\n" end)
    |> then(&(@header <> &1))
  end

  @doc "The routines of every visible area and project, with their status on `today`."
  def list(%Brain{} = brain, %Date{} = today) do
    titles = brain |> Brain.folders() |> Map.new(&{&1.path, &1.title})

    for rel <- Brain.folder_paths(brain),
        {:ok, text} <- [File.read(Path.join([brain.root, rel, "Roadmap.md"]))],
        entries = log_entries(brain, rel),
        {raw, index} <- Enum.with_index(String.split(text, "\n")),
        line = Line.parse(raw),
        line != nil and line.every != "" and line.indent == "" do
      mine = Enum.filter(entries, &(&1.key == line.text))
      dates = for(e <- mine, not e.skip, do: e.date) |> Enum.sort()
      skips = for(e <- mine, e.skip, do: e.date) |> Enum.sort()

      %{
        status(line.every, dates, skips, today)
        | id: "#{rel}/Roadmap.md##{index}",
          hash: Line.hash(raw),
          name: Brain.first_of([line.short, line.text]),
          text: line.text,
          every: line.every,
          part: part_of(line.when),
          est: line.est,
          est_label: Todos.estimate_label(line.est),
          folder: rel,
          folder_title: Map.get(titles, rel, rel),
          dates: dates,
          skips: skips
      }
    end
  end

  defp log_entries(brain, rel) do
    case File.read(Path.join([brain.root, rel, "Routine Log.md"])) do
      {:ok, text} -> parse_log(text)
      _ -> []
    end
  end

  @doc """
  Writes (done) or removes (not done) `day`'s line of a routine in its folder's `Routine Log.md`
  (`- YYYY-MM-DD · <routine text>`, newest first; created with the cockpit's header when missing).
  """
  def check_in(%Brain{} = brain, ref, %Date{} = day, done) do
    Write.apply(brain, fn tx ->
      at = TodoWrite.locate(brain, tx, ref)
      if at.line.every == "" or at.line.indent != "", do: Tx.refuse!(:bad_input)

      file = at.folder <> "/Routine Log.md"
      day = Date.to_iso8601(day)

      kept =
        tx
        |> Tx.read(file)
        |> parse_log()
        |> Enum.reject(&(&1.key == at.line.text and &1.date == day))

      kept = if done, do: kept ++ [%{date: day, key: at.line.text, skip: false}], else: kept
      Tx.write(tx, file, format_log(kept))
      mark = if done, do: "✓", else: "✗"

      {:ok,
       Change.new(file, TodoWrite.base(at.folder), "check-in", "#{at.line.text} #{mark} #{day}")}
    end)
  end
end
