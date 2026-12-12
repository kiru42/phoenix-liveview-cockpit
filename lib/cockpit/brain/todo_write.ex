defmodule Cockpit.Brain.TodoWrite do
  @moduledoc """
  Todo writes: tick, postpone, edit, add. Each names the line it saw (`%{id: "<file>#<index>", hash: hash}`) and goes
  through `Cockpit.Brain.Write.apply/2` (one commit, « Annuler »).
  """

  alias Cockpit.Brain
  alias Cockpit.Brain.{Change, Line, Todos, Tx, Write}

  @time_log ~r/^(\s+)- (\d{4}-\d{2}-\d{2}) · (\d+) min · (.+)$/

  @doc "The folder's last path segment, the commit's project name."
  def base(folder), do: folder |> String.split("/") |> List.last()

  @doc "The index after a line's indented block (its description, checklist, time logs)."
  def block_end(lines, index) do
    lines
    |> Enum.drop(index + 1)
    |> Enum.take_while(&(String.starts_with?(&1, [" ", "\t"]) and String.trim(&1) != ""))
    |> length()
    |> Kernel.+(index + 1)
  end

  @doc "A visible area or project of the brain (an About.md under projects/ or areas/, not private)."
  def writable_folder?(brain, folder), do: folder in Brain.folder_paths(brain)

  @doc """
  Finds the line a ref names; when lines moved it falls back to the only line with that hash. Refuses with `:stale`
  when the line changed since the page read it, `:invalid` for a file that is not a visible Roadmap.
  """
  def locate(brain, tx, %{id: id, hash: hash}) do
    with [file, index] <- String.split(to_string(id), "#", parts: 2),
         {index, ""} <- Integer.parse(index),
         "Roadmap.md" <- Path.basename(file),
         folder = Path.dirname(file),
         true <- writable_folder?(brain, folder) do
      lines = String.split(Tx.read(tx, file), "\n")

      found =
        if Enum.at(lines, index) |> then(&(&1 && Line.hash(&1) == hash)) do
          index
        else
          case for {line, i} <- Enum.with_index(lines), Line.hash(line) == hash, do: i do
            [i] -> i
            _ -> nil
          end
        end

      line = found && Line.parse(Enum.at(lines, found))

      if line,
        do: %{file: file, lines: lines, index: found, line: line, folder: folder},
        else: Tx.refuse!(:stale)
    else
      _ -> Tx.refuse!(:invalid)
    end
  end

  defp save(tx, at, line_or_lines) do
    lines =
      case line_or_lines do
        %Line{} = line -> List.replace_at(at.lines, at.index, Line.format(line))
        lines when is_list(lines) -> lines
      end

    Tx.write(tx, at.file, Enum.join(lines, "\n"))
  end

  defp change(at, action, summary), do: Change.new(at.file, base(at.folder), action, summary)

  @doc """
  Marks a todo done today (`- [x] … [done:: today]`). A repeating todo leaves its next occurrence right after it, with
  its description and its checklist unticked.
  """
  def tick(brain, ref, %Date{} = today) do
    Write.apply(brain, fn tx ->
      at = locate(brain, tx, ref)
      current = at.line
      if current.every != "" or current.done, do: Tx.refuse!(:bad_input)

      done = %{current | done: true, doing: false, done_on: Date.to_iso8601(today), kept: ""}
      lines = List.replace_at(at.lines, at.index, Line.format(done))

      {lines, summary} =
        if current.repeat != "" do
          spawned = Line.next_occurrence(current, today)
          stop = block_end(lines, at.index)

          block =
            [Line.format(spawned)] ++
              for line <- Enum.slice(lines, (at.index + 1)..(stop - 1)//1),
                  not Regex.match?(@time_log, line) do
                if Line.parse(line),
                  do: line |> String.replace("[x]", "[ ]") |> String.replace("[X]", "[ ]"),
                  else: line
              end

          {List.insert_at(lines, stop, block) |> List.flatten(),
           "#{current.text} (next: #{spawned.text})"}
        else
          {lines, current.text}
        end

      save(tx, at, lines)
      {:ok, change(at, "done", summary)}
    end)
  end

  @doc """
  Moves a todo to `day` (the owner's rule): a planned todo moves its do-date, else its due moves; a todo
  with neither gets a do-date, never an invented deadline; a repeating todo always moves its do-date. A todo in
  progress moved past today goes back to the backlog.
  """
  def postpone(brain, ref, day, %Date{} = today) do
    case Line.valid_day(day) do
      %Date{} = moved ->
        if Date.before?(moved, today) do
          {:error, :bad_input}
        else
          Write.apply(brain, fn tx ->
            at = locate(brain, tx, ref)
            line = at.line
            if line.every != "" or line.done, do: Tx.refuse!(:bad_input)

            line =
              if line.plan != "" or line.due == "" or line.repeat != "",
                do: %{line | plan: day},
                else: %{line | due: day}

            line =
              if line.doing and Date.after?(moved, today), do: %{line | doing: false}, else: line

            save(tx, at, line)
            {:ok, change(at, "edit", "#{line.text} → #{day}")}
          end)
        end

      nil ->
        {:error, :bad_input}
    end
  end

  @doc "Rewrites a todo's text, due and estimate (« Modifier »); the other fields of the line stay as written."
  def edit(brain, ref, %{text: text, due: due, est: est}) do
    text = clean(text)

    with {:ok, due} <- Line.normalize_due(due),
         {:ok, est} <- Line.normalize_est(est),
         true <- text != "" || {:error, :bad_input} do
      Write.apply(brain, fn tx ->
        at = locate(brain, tx, ref)
        if at.line.every != "", do: Tx.refuse!(:bad_input)
        line = %{at.line | text: text, due: due, est: est}
        save(tx, at, line)
        {:ok, change(at, "edit", line.text)}
      end)
    end
  end

  @doc "Writes a new todo after the last top-level todo of the folder's Roadmap.md (created when missing)."
  def add(brain, %{folder: folder, text: text, due: due, est: est}) do
    text = text |> to_string() |> String.replace("[", "(") |> String.replace("]", ")") |> clean()

    with {:ok, due} <- Line.normalize_due(due),
         {:ok, est} <- Line.normalize_est(est),
         true <- (text != "" and writable_folder?(brain, folder)) || {:error, :bad_input} do
      line = Line.format(%Line{text: text, due: due, est: est})
      file = folder <> "/Roadmap.md"

      Write.apply(brain, fn tx ->
        if Tx.exists?(tx, file) do
          lines = String.split(Tx.read(tx, file), "\n")

          last =
            lines
            |> Enum.with_index()
            |> Enum.filter(fn {raw, _} -> match?(%Line{indent: ""}, Line.parse(raw)) end)
            |> List.last()

          lines =
            case last do
              {_, i} ->
                List.insert_at(lines, block_end(lines, i), line)

              nil ->
                trimmed =
                  lines |> Enum.reverse() |> Enum.drop_while(&(&1 == "")) |> Enum.reverse()

                trimmed ++ ["", line, ""]
            end

          Tx.write(tx, file, Enum.join(lines, "\n"))
        else
          Tx.write(tx, file, "# Roadmap\n\n#{line}\n")
        end

        {:ok, Change.new(file, base(folder), "add", text)}
      end)
    end
  end

  defp clean(text), do: text |> to_string() |> String.split() |> Enum.join(" ")

  @doc """
  The quick days « Reporter à… » offers: tomorrow, next Monday, the end of the week (the coming Sunday;
  on a Sunday the next one), a day already offered left out.
  """
  def moves(%Date{} = today) do
    to_sunday = rem(7 - rem(Date.day_of_week(today), 7), 7)
    week_end = if to_sunday == 0, do: 7, else: to_sunday
    day = &(today |> Date.add(&1) |> Date.to_iso8601())

    [
      {"Demain", day.(1)},
      {"Lundi prochain", day.(to_sunday + 1)},
      {"Fin de semaine", day.(week_end)}
    ]
    |> Enum.uniq_by(&elem(&1, 1))
    |> Enum.map(fn {label, day} ->
      %{label: label, day: day, short: Todos.due_label(day, today)}
    end)
  end
end
