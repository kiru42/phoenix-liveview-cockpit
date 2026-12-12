defmodule Cockpit.Brain.Rewards do
  @moduledoc """
  Never-ending lists (`resources/lists`), points and rewards, goals
  (`areas/life-goals/Annual Goals.md`).
  """

  alias Cockpit.Brain
  alias Cockpit.Brain.{Change, Line, Load, Routines, TodoWrite, Tx, Write}

  @lists_dir "resources/lists"
  @points_log "resources/lists/Points Log.md"
  @points_per_euro 4.0
  @daily_cap 150
  @goals_file "areas/life-goals/Annual Goals.md"

  @list_item ~r/^[-*] \[( |x|X)\] (.*?)(?:\s*\[done:: (\d{4}-\d{2}-\d{2})\])?$/
  @list_box ~r/^[-*] \[( |x|X)\] /
  @list_done ~r/^[-*] \[(x|X)\]/
  @done_field ~r/\s*\[done:: [^\]]*\]$/
  @reward_field ~r/\s*\[(cost|karma|horizon):: *([\d-]+) *\]/
  @horizon ~r/^\d{4}-(0[1-9]|1[0-2])$/
  @euro ~r/(\d[\d\s\x{00a0}\x{202f}.,]*?)\s*(?:€|\bEUR\b)|€\s*(\d[\d\s\x{00a0}\x{202f}.,]*\d|\d)/iu
  @thousands ~r/^\d{1,3}([.,]\d{3})+$/
  @list_text ~r/\[[\w-]+:: [^\]]*\]/u
  @points_line ~r/^- (\d{4}-\d{2}-\d{2}) · ([+-]?\d+) · (.+?) · (.+)$/u
  @focus_row ~r/^\|\s*(\d{4}-\d{2}-\d{2})\s*\|[^|]*\|[^|]*\|([^|]*)\|/
  @points_header "# Points Log\n\nPoints spent on the items of reward lists (`rewards: true`) from the cockpit's « Récompenses » view, one line per redemption, newest last: `- YYYY-MM-DD · -N · <list> · <item>`. Points are earned from the brain itself (done todos, routine check-ins, focus blocks) and never written here; a hand-written `+N` line is a bonus.\n\n"

  def points_log, do: @points_log

  @doc "The item text without its reward fields, and the fields: `{text, cost, karma, horizon}`."
  def reward_fields(raw) do
    {text, acc} =
      Regex.scan(@reward_field, raw, return: :index)
      |> Enum.reduce({raw, %{cost: nil, karma: nil, horizon: ""}}, fn [{s, l}, {ks, kl}, {vs, vl}],
                                                                      {_text, acc} = state ->
        kind = binary_part(raw, ks, kl)
        value = binary_part(raw, vs, vl)
        whole = binary_part(raw, s, l)

        accepted =
          case kind do
            "horizon" ->
              if Regex.match?(@horizon, value), do: %{acc | horizon: value}

            "cost" ->
              with {n, ""} <- Integer.parse(value), do: %{acc | cost: n}, else: (_ -> nil)

            "karma" ->
              with {n, ""} <- Integer.parse(value), do: %{acc | karma: n}, else: (_ -> nil)
          end

        if accepted,
          do: {String.replace(elem(state, 0), whole, "", global: false), accepted},
          else: state
      end)

    {String.trim(text), acc.cost, acc.karma, acc.horizon}
  end

  @doc "The first amount in euros of a text (« (492€) » → 492.0)."
  def euros(text) do
    case Regex.run(@euro, text) do
      nil ->
        nil

      caps ->
        raw = caps |> Enum.drop(1) |> Enum.find(&(&1 != ""))
        amount = String.replace(raw, [" ", "\u00a0", "\u202f"], "")

        amount =
          if Regex.match?(@thousands, amount),
            do: String.replace(amount, [".", ","], ""),
            else: String.replace(amount, ",", ".", global: false)

        case Float.parse(amount) do
          {n, ""} -> n
          {n, "."} -> n
          _ -> nil
        end
    end
  end

  defp price(%{karma: karma}) when karma != nil, do: 0

  defp price(item) do
    item.cost || (euros(item.text) && round(euros(item.text) * @points_per_euro))
  end

  @doc false
  def parse_list(file, source) do
    {meta, body} = Brain.frontmatter(source)
    base = file |> Path.basename() |> String.replace_suffix(".md", "")

    items =
      for line <- String.split(source, "\n"),
          [_, mark, raw | _] <- [Regex.run(@list_item, line)] do
        {text, cost, karma, horizon} = reward_fields(raw)
        %{text: text, done: mark != " ", cost: cost, karma: karma, horizon: horizon}
      end
      |> Enum.with_index()
      |> Enum.map(fn {item, n} ->
        item |> Map.put(:n, n) |> then(&Map.put(&1, :price, price(&1)))
      end)

    %{
      name: Brain.first_of([Brain.heading(body), base]),
      file: file,
      rewards: Regex.match?(~r/^(true|yes)$/i, String.trim(Map.get(meta, "rewards", ""))),
      items: items
    }
  end

  defp check_list_file(file) do
    if Path.dirname(file) == @lists_dir and String.ends_with?(file, ".md") and file != @points_log and
         not String.contains?(file, ".."),
       do: :ok,
       else: Tx.refuse!(:invalid)
  end

  @doc "Every list (the Points Log aside), sorted by name."
  def lists(%Brain{} = brain) do
    dir = Path.join(brain.root, @lists_dir)

    case File.ls(dir) do
      {:ok, names} ->
        for name <- names,
            String.ends_with?(name, ".md"),
            file = @lists_dir <> "/" <> name,
            file != @points_log,
            File.regular?(Path.join(dir, name)),
            {:ok, source} <- [File.read(Path.join(dir, name))] do
          parse_list(file, source)
        end
        |> Enum.sort_by(& &1.name)

      _ ->
        []
    end
  end

  @doc """
  Applies one list operation (`modules/lists` listOp: `%{action: "add" | "toggle" | "move", text:, n:, to:, item:}`,
  `item` = the item's text as the page saw it) and commits it: `done: lists: cockpit list "…"`.
  """
  def change_list(%Brain{} = brain, file, op, %Date{} = today) do
    Write.apply(brain, fn tx -> {:ok, change_list_in(tx, file, op, today)} end)
  end

  @doc "One list operation inside a write (also used by « Échanger »)."
  def change_list_in(tx, file, op, today) do
    check_list_file(file)
    unless Tx.exists?(tx, file), do: Tx.refuse!(:not_found)
    lines = String.split(Tx.read(tx, file), "\n")

    boxes = fn lines ->
      for {line, i} <- Enum.with_index(lines), Regex.match?(@list_box, line), do: i
    end

    index = boxes.(lines)

    at = fn n ->
      line = Enum.at(index, n) || Tx.refuse!(:stale)
      [_, _, raw | _] = Regex.run(@list_item, Enum.at(lines, line)) || Tx.refuse!(:bad_input)
      if elem(reward_fields(raw), 0) != op.item, do: Tx.refuse!(:stale)
      line
    end

    {lines, label} =
      case op.action do
        "add" ->
          text =
            @list_text
            |> Regex.replace(op.text, " ")
            |> String.replace(["[", "]"], "")
            |> String.split()
            |> Enum.join(" ")

          if text == "" or String.length(text) > 200, do: Tx.refuse!(:bad_input)

          position =
            case List.last(index) do
              nil -> if List.last(lines) == "", do: length(lines) - 1, else: length(lines)
              last -> TodoWrite.block_end(lines, last)
            end

          {List.insert_at(lines, position, "- [ ] " <> text), "add " <> text}

        "toggle" ->
          j = at.(op.n)
          line = Enum.at(lines, j)
          done = not Regex.match?(@list_done, line)
          bullet = String.first(line)

          text =
            @done_field
            |> Regex.replace(Regex.replace(@list_box, line, "", global: false), "")
            |> String.trim_trailing(" ")

          if done,
            do:
              {List.replace_at(
                 lines,
                 j,
                 "#{bullet} [x] #{text} [done:: #{Date.to_iso8601(today)}]"
               ), "tick " <> op.item},
            else: {List.replace_at(lines, j, "#{bullet} [ ] #{text}"), "untick " <> op.item}

        "move" ->
          at.(op.n)
          if op.to >= length(index) or op.to == op.n, do: Tx.refuse!(:bad_input)
          start = Enum.at(index, op.n)
          stop = TodoWrite.block_end(lines, start)

          {block, rest_lines} =
            {Enum.slice(lines, start..(stop - 1)),
             Enum.take(lines, start) ++ Enum.drop(lines, stop)}

          rest = boxes.(rest_lines)

          position =
            if op.n < op.to,
              do: TodoWrite.block_end(rest_lines, Enum.at(rest, op.to - 1)),
              else: Enum.at(rest, op.to)

          {Enum.take(rest_lines, position) ++ block ++ Enum.drop(rest_lines, position),
           "move #{op.item} to #{op.to + 1}"}

        _ ->
          Tx.refuse!(:bad_input)
      end

    Tx.write(tx, file, Enum.join(lines, "\n"))
    Change.new(file, "lists", "list", label)
  end

  @doc """
  Buys item `n` of a reward list with points: the item ticked and a `-N` Points Log line, one commit (one
  « Annuler » gives both back). Refused when the balance is lower than its price, for a Karma tier, an item already
  ticked or without a price. `{:ok, %{commit, text, price}}`.
  """
  def redeem(%Brain{} = brain, file, n, item, %Date{} = today) do
    me = self()

    result =
      Write.apply(brain, fn tx ->
        check_list_file(file)
        list = parse_list(file, Tx.read(tx, file))
        unless list.rewards, do: Tx.refuse!(:bad_input)

        reward = Enum.at(list.items, n)
        if reward == nil or reward.text != item, do: Tx.refuse!(:stale)

        price =
          case reward do
            %{karma: nil, done: false, price: price} when is_integer(price) and price > 0 -> price
            _ -> Tx.refuse!(:bad_input)
          end

        if wallet(brain, today).balance < price, do: Tx.refuse!(:not_enough_points)

        change =
          change_list_in(tx, file, %{action: "toggle", n: n, to: 0, text: "", item: item}, today)

        log = if Tx.exists?(tx, @points_log), do: Tx.read(tx, @points_log), else: @points_header
        log = if log != "" and not String.ends_with?(log, "\n"), do: log <> "\n", else: log

        Tx.write(
          tx,
          @points_log,
          log <> "- #{Date.to_iso8601(today)} · -#{price} · #{list.name} · #{reward.text}\n"
        )

        send(me, {:redeemed, reward.text, price})

        {:ok,
         %{
           change
           | files: change.files ++ [@points_log],
             action: "redeem",
             summary: "#{reward.text} (-#{price} pts)"
         }}
      end)

    with {:ok, commit} <- result do
      receive do
        {:redeemed, text, price} -> {:ok, %{commit: commit, text: text, price: price}}
      after
        0 -> {:ok, %{commit: commit, text: item, price: 0}}
      end
    end
  end

  # ---------- points ----------

  @doc "10, +5 per full 30 min of estimate (max +20), +5 with a goal and not meta."
  def todo_points(est, goals, meta) do
    10 + min(20, div(Load.est_min(est), 30) * 5) + if(goals != [] and not meta, do: 5, else: 0)
  end

  @doc """
  Every point the brain earned: done todos (Roadmaps, Done.md, archives), routine check-ins (skips earn nothing),
  focus sessions. Read over the whole brain, private parts included (points are a total; the private texts never leave
  unless shown). `{earnings, points_log_entries}`.
  """
  def earnings(%Brain{root: root}) do
    folders = Enum.flat_map(~w(projects areas), &collect_folders(root, Path.join(root, &1)))

    todos = fn file ->
      case File.read(Path.join(root, file)) do
        {:ok, source} ->
          for raw <- String.split(source, "\n"),
              line = Line.parse(raw),
              line != nil and line.indent == "" and line.every == "" and line.done and
                line.done_on != "" do
            %{
              date: line.done_on,
              kind: "todo",
              text: line.text,
              pts: todo_points(line.est, line.goals, line.meta),
              private: Brain.private?(file)
            }
          end

        _ ->
          []
      end
    end

    {checkins, _} =
      Enum.flat_map_reduce(folders, MapSet.new(), fn rel, seen ->
        case File.read(Path.join([root, rel, "Routine Log.md"])) do
          {:ok, log} ->
            Enum.flat_map_reduce(Routines.parse_log(log), seen, fn entry, seen ->
              key = {entry.date, entry.key}

              if entry.skip or MapSet.member?(seen, key),
                do: {[], seen},
                else:
                  {[
                     %{
                       date: entry.date,
                       kind: "checkin",
                       text: entry.key,
                       pts: 5,
                       private: Brain.private?(rel)
                     }
                   ], MapSet.put(seen, key)}
            end)

          _ ->
            {[], seen}
        end
      end)

    focus =
      case File.read(Path.join(root, "areas/work-life-balance/Focus Log.md")) do
        {:ok, text} ->
          for line <- String.split(text, "\n"),
              [_, date, what] <- [Regex.run(@focus_row, line)],
              do: %{date: date, kind: "focus", text: String.trim(what), pts: 2, private: false}

        _ ->
          []
      end

    earned =
      (Enum.flat_map(folders, &(todos.(&1 <> "/Roadmap.md") ++ todos.(&1 <> "/Done.md"))) ++
         checkins ++
         Enum.flat_map(collect_archived(root, Path.join(root, "archives")), todos) ++ focus)
      |> Enum.sort_by(& &1.date, :desc)

    log =
      case File.read(Path.join(root, @points_log)) do
        {:ok, source} ->
          for line <- String.split(source, "\n"),
              [_, date, pts, list, item] <- [Regex.run(@points_line, String.trim(line))],
              do: %{
                date: date,
                pts: String.to_integer(String.replace_prefix(pts, "+", "")),
                list: String.trim(list),
                item: String.trim(item)
              }

        _ ->
          []
      end

    {earned, log}
  end

  @doc "The balance (earned minus spent), Karma (never decreases), today's and the last 30 days' pace, the week's earnings."
  def wallet(%Brain{} = brain, %Date{} = today) do
    {list, log} = earnings(brain)
    day = &Date.add(today, -&1)
    karma = earned(list, today)
    {from, t} = {Date.to_iso8601(day.(6)), Date.to_iso8601(today)}

    %{
      balance: karma + Enum.sum_by(log, & &1.pts),
      karma: karma,
      today: karma - earned(list, day.(1)),
      last30: earned(list, day.(1)) - earned(list, day.(31)),
      recent:
        Enum.filter(
          list,
          &(&1.date >= from and &1.date <= t and (brain.show_private or not &1.private))
        )
    }
  end

  @doc "Everything earned up to the end of `day` (each day capped at 150)."
  def earned(list, %Date{} = day) do
    d = Date.to_iso8601(day)

    list
    |> Enum.filter(&(&1.date <= d))
    |> Enum.group_by(& &1.date, & &1.pts)
    |> Enum.sum_by(fn {_, pts} -> min(@daily_cap, Enum.sum(pts)) end)
  end

  defp collect_folders(root, dir) do
    subdirs =
      case File.ls(dir) do
        {:ok, names} ->
          names |> Enum.sort() |> Enum.map(&Path.join(dir, &1)) |> Enum.filter(&File.dir?/1)

        _ ->
          []
      end

    here =
      if File.regular?(Path.join(dir, "About.md")), do: [Path.relative_to(dir, root)], else: []

    here ++
      Enum.flat_map(subdirs, fn sub ->
        name = Path.basename(sub)

        if String.starts_with?(name, ".") or name == "files",
          do: [],
          else: collect_folders(root, sub)
      end)
  end

  defp collect_archived(root, dir) do
    case File.ls(dir) do
      {:ok, names} ->
        names
        |> Enum.sort()
        |> Enum.flat_map(fn name ->
          path = Path.join(dir, name)

          cond do
            File.dir?(path) -> collect_archived(root, path)
            name in ~w(Roadmap.md Done.md Backlog.md) -> [Path.relative_to(path, root)]
            true -> []
          end
        end)

      _ ->
        []
    end
  end

  # ---------- goals ----------

  @doc "The goals by pillar, with their tagged todos and, for a count measure, their pace (`goalDrift`)."
  def goals(%Brain{} = brain, %Date{} = today) do
    case File.read(Path.join(brain.root, @goals_file)) do
      {:ok, source} ->
        tags =
          for rel <- Brain.folder_paths(brain),
              {:ok, text} <- [File.read(Path.join([brain.root, rel, "Roadmap.md"]))],
              line <- Enum.map(String.split(text, "\n"), &Line.parse/1),
              line != nil and line.indent == "" and line.every == "",
              goal <- line.goals,
              do: {goal, line.done}

        done = tags |> Enum.filter(&elem(&1, 1)) |> Enum.frequencies_by(&elem(&1, 0))
        open = tags |> Enum.reject(&elem(&1, 1)) |> Enum.frequencies_by(&elem(&1, 0))
        clean = &(&1 |> String.replace("**", "") |> String.replace("`", "") |> String.trim())

        source
        |> String.split("\n")
        |> Enum.reduce({[], "", false}, fn raw, {out, pillar, proposed} ->
          cond do
            match = Regex.run(~r/^## (.+)$/u, raw) ->
              head = Enum.at(match, 1)
              without = Regex.replace(~r/\s*\(proposed.*?\)\s*/iu, head, "")
              pillar = without |> String.split([" — ", " - "]) |> hd() |> String.trim()
              {out, pillar, String.contains?(String.downcase(head), "proposed")}

            match = Regex.run(~r/^\|\s*([A-Z]{1,4}-\d+)\s*\|([^|]*)\|([^|]*)\|([^|]*)\|/u, raw) ->
              [_, id, title, measure, deadline] = match

              goal = %{
                id: id,
                pillar: pillar,
                title: clean.(title),
                measure: clean.(measure),
                deadline: clean.(deadline),
                proposed: proposed,
                paused: false,
                done: Map.get(done, id, 0),
                open: Map.get(open, id, 0),
                current: 0,
                target: 0,
                pct: 0,
                state: "",
                label: ""
              }

              goal = %{
                goal
                | paused: Regex.match?(~r/paused|⏸/iu, goal.title <> " " <> goal.deadline)
              }

              {[count_drift(goal, today) | out], pillar, proposed}

            true ->
              {out, pillar, proposed}
          end
        end)
        |> elem(0)
        |> Enum.reverse()

      _ ->
        []
    end
  end

  # Where a count goal stands against a straight line from the window start (2026-11-08) to its deadline (±10 %).
  defp count_drift(goal, today) do
    case Regex.run(~r/(\d+)\s*\/\s*(\d+)\s*→/u, goal.measure) do
      [_, current, target] ->
        {current, target} = {String.to_integer(current), String.to_integer(target)}

        goal = %{
          goal
          | current: current,
            target: target,
            pct: if(target > 0, do: min(100, div(current * 100, target)), else: 0)
        }

        drift(goal, today)

      nil ->
        goal
    end
  end

  defp drift(%{paused: true} = goal, _today), do: goal
  defp drift(%{target: 0} = goal, _today), do: goal

  defp drift(goal, today) do
    start = ~D[2026-11-08]

    with [_, deadline] <- Regex.run(~r/(\d{4}-\d{2}(?:-\d{2})?)/, goal.deadline),
         deadline = if(byte_size(deadline) == 7, do: deadline <> "-28", else: deadline),
         {:ok, stop} <- Date.from_iso8601(deadline),
         true <- Date.after?(stop, start) do
      span = Date.diff(stop, start)
      share = (Date.diff(today, start) / span) |> max(0.0) |> min(1.0)
      actual = goal.current / goal.target
      expected = round(share * goal.target)

      cond do
        actual < share - 0.1 ->
          %{goal | state: "behind", label: "En retard sur le plan (#{expected} attendus)"}

        actual > share + 0.1 ->
          %{goal | state: "ahead", label: "En avance sur le plan"}

        true ->
          %{goal | state: "ok", label: "Dans le plan"}
      end
    else
      _ -> goal
    end
  end
end
