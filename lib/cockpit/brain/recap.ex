defmodule Cockpit.Brain.Recap do
  @moduledoc "« Récap du soir »: what a push says at 21:00 in Paris."

  alias Cockpit.Brain
  alias Cockpit.Brain.{Line, Routines}

  @doc "A todo or routine as a push names it: its `short`, else its text up to a colon, 30 characters at most."
  def short_name(short, _text) when short != "", do: short

  def short_name(_short, text) do
    name =
      text
      |> String.replace("`", "")
      |> String.split(~r/[:(]| — /u, parts: 2)
      |> hd()
      |> String.trim()

    if String.length(name) > 30,
      do: Regex.replace(~r/\s+\S*$/u, String.slice(name, 0, 30), "") <> "…",
      else: name
  end

  @doc "What was done today, the routines still due, « Humeur ? »; nil when there is nothing to say."
  def evening(done, routines_left, mood_logged) do
    lines =
      [
        done != [] &&
          "✅ #{length(done)} #{if length(done) == 1, do: "faite", else: "faites"} : " <>
            Enum.join(Enum.take(done, 3), ", ") <>
            if(length(done) > 3, do: " +#{length(done) - 3}", else: ""),
        routines_left != [] && "🔁 Encore : " <> Enum.join(routines_left, ", "),
        not mood_logged && "🙂 Humeur ?"
      ]
      |> Enum.filter(& &1)

    if lines != [],
      do: %{title: "🌙 Récap du soir", body: Enum.join(lines, "\n"), url: "/today", tag: "recap"}
  end

  @doc "Today's evening recap from the brain (visible parts only)."
  def recap(%Brain{} = brain, %Date{} = today) do
    day = Date.to_iso8601(today)

    done =
      for rel <- Brain.folder_paths(brain),
          {:ok, text} <- [File.read(Path.join([brain.root, rel, "Roadmap.md"]))],
          line <- Enum.map(String.split(text, "\n"), &Line.parse/1),
          line != nil and line.indent == "" and line.every == "" and line.done and
            line.done_on == day,
          do: short_name(line.short, line.text)

    left =
      for r <- Routines.list(brain, today), r.due_today and not r.done_today do
        short_name(if(r.name != r.text, do: r.name, else: ""), r.text)
      end

    mood =
      case File.read(Path.join(brain.root, "areas/health/Mood Log.md")) do
        {:ok, text} -> Regex.match?(~r/^\|\s*#{day}\s*\|/m, text)
        _ -> false
      end

    evening(done, left, mood)
  end
end
