defmodule Cockpit.Brain.Review do
  @moduledoc "« Revue »: the backlog to sort out (« À trier ») and the brain lines to fix."

  alias Cockpit.Brain
  alias Cockpit.Brain.{Line, Rewards, Todos, Write}

  @triage_days 30
  @triage_max 10

  defp readable_part?(value, anytime) do
    value = value |> String.trim() |> String.downcase()

    cond do
      value in [
        "morning",
        "matin",
        "afternoon",
        "après-midi",
        "apres-midi",
        "midi",
        "evening",
        "soir"
      ] ->
        true

      value in ["anytime", "n'importe quand"] ->
        anytime

      true ->
        Cockpit.Brain.Routines.part_of(value) != "anytime"
    end
  end

  # The commit day (Paris) of every line of a brain file (git blame).
  defp line_dates(brain, rel) do
    case Write.git(brain.root, ["blame", "--line-porcelain", "--", rel]) do
      {:ok, out} ->
        for "committer-time " <> seconds <- String.split(out, "\n") do
          seconds
          |> String.to_integer()
          |> DateTime.from_unix!()
          |> Brain.today()
          |> Date.to_iso8601()
        end

      _ ->
        []
    end
  end

  @doc """
  « À trier » (open todos whose line is 30+ days old, by its commit day or its `[kept::]` day; the 10 oldest) and the
  brain lines to fix (an unreadable `slot`/`when`, an unknown goal), private parts excluded unless shown.
  """
  def review(%Brain{} = brain, %Date{} = today) do
    known = brain |> Rewards.goals(today) |> MapSet.new(&String.upcase(&1.id))
    titles = brain |> Brain.folders() |> Map.new(&{&1.path, &1.title})

    {issues, stale} =
      Enum.reduce(Brain.folder_paths(brain), {[], []}, fn rel, {issues, stale} ->
        file = rel <> "/Roadmap.md"

        case File.read(Path.join(brain.root, file)) do
          {:ok, source} ->
            title = Map.get(titles, rel, rel)
            lines = source |> String.split("\n") |> Enum.with_index()

            dates =
              if Enum.any?(lines, fn {raw, _} -> Todos.parse(raw) end),
                do: line_dates(brain, file),
                else: []

            Enum.reduce(lines, {issues, stale}, fn {raw, i}, {issues, stale} ->
              line = Line.parse(raw)

              if line == nil or line.indent != "" or line.done do
                {issues, stale}
              else
                id = "#{file}##{i}"
                issue = &%{text: line.text, folder: title, id: id, problem: &1}
                unknown = Enum.reject(line.goals, &MapSet.member?(known, &1))

                found =
                  [
                    (line.every == "" and line.slot != "" and not readable_part?(line.slot, false)) &&
                      issue.("moment de la journée illisible : " <> line.slot),
                    (line.every != "" and line.when != "" and not readable_part?(line.when, true)) &&
                      issue.("moment de la journée illisible : " <> line.when),
                    (unknown != [] and MapSet.size(known) > 0) &&
                      issue.("objectif inconnu : " <> Enum.join(unknown, ", "))
                  ]
                  |> Enum.filter(& &1)

                stale =
                  case Todos.parse(raw) do
                    nil ->
                      stale

                    todo ->
                      committed = Enum.at(dates, i) || ""
                      last = if committed > line.kept, do: committed, else: line.kept

                      with %Date{} = day <- Line.valid_day(last),
                           days when days >= @triage_days <- Date.diff(today, day) do
                        todo = %{
                          todo
                          | folder: rel,
                            folder_title: title,
                            file: file,
                            id: id,
                            hash: Line.hash(raw)
                        }

                        [%{todo: todo, since: last, days: days} | stale]
                      else
                        _ -> stale
                      end
                  end

                {issues ++ found, stale}
              end
            end)

          _ ->
            {issues, stale}
        end
      end)

    stale = Enum.sort_by(stale, &{&1.since, &1.todo.text})
    %{triage: %{items: Enum.take(stale, @triage_max), total: length(stale)}, issues: issues}
  end
end
