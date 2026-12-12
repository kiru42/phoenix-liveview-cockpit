defmodule Cockpit.Brain do
  @moduledoc """
  Reads the owner's second brain: areas and projects, their open todos, and notes. Pure: no Phoenix, no Ecto, never
  writes.
  """

  alias Cockpit.Brain.{Folder, Notes, Todos}

  # The private parts of the brain: family, kids, finances, legal matters, identity.
  @private_dirs ~w(areas/family areas/kids areas/finance projects/legal resources/identity)
  # The folders walked for areas and projects; archives stay out.
  @work_roots ~w(projects areas)

  @enforce_keys [:root]
  defstruct [:root, show_private: false]

  @type t :: %__MODULE__{root: String.t(), show_private: boolean()}

  def new(root, show_private \\ false), do: %__MODULE__{root: root, show_private: show_private}

  @doc "The brain configured for this run (`:cockpit, :brain` — BRAIN_PATH, BRAIN_SHOW_PRIVATE)."
  def configured do
    config = Application.fetch_env!(:cockpit, :brain)
    new(Keyword.fetch!(config, :path), Keyword.get(config, :show_private, false))
  end

  def private_dirs, do: @private_dirs

  def private?(rel) do
    Enum.any?(@private_dirs, fn dir -> rel == dir or String.starts_with?(rel, dir <> "/") end)
  end

  @doc "The brain's day: the calendar day in Paris at instant `now`."
  def today(%DateTime{} = now) do
    now |> DateTime.shift_zone!("Europe/Paris", Tz.TimeZoneDatabase) |> DateTime.to_date()
  end

  @doc "Every area and project (a folder with an About.md under a work root), sorted by title."
  def folders(%__MODULE__{} = brain) do
    open = brain |> todos() |> Enum.frequencies_by(& &1.folder)

    brain
    |> folder_paths()
    |> Enum.map(fn rel -> %{folder(brain, rel) | open: Map.get(open, rel, 0)} end)
    |> Enum.sort_by(&String.downcase(&1.title))
  end

  @doc "The open todos of every visible area and project's Roadmap.md."
  def todos(%__MODULE__{} = brain) do
    for rel <- folder_paths(brain),
        {:ok, text} <- [File.read(Path.join([brain.root, rel, "Roadmap.md"]))],
        folder = folder(brain, rel),
        {raw, index} <- Enum.with_index(String.split(text, "\n")),
        todo = Todos.parse(raw),
        todo != nil do
      line = Cockpit.Brain.Line.parse(raw)
      file = rel <> "/Roadmap.md"

      %{
        todo
        | folder: rel,
          folder_title: folder.title,
          file: file,
          est_label: Todos.estimate_label(todo.est),
          id: "#{file}##{index}",
          hash: Cockpit.Brain.Line.hash(raw),
          plan: line.plan,
          doing: line.doing,
          repeat: line.repeat,
          planned: line.planned,
          prio: line.prio,
          goals: line.goals,
          meta: line.meta
      }
    end
  end

  @doc "One Markdown note rendered for the viewer, or `{:error, :not_found | :invalid}`."
  defdelegate note(brain, rel), to: Notes

  @doc false
  def folder_paths(%__MODULE__{} = brain) do
    Enum.flat_map(@work_roots, &walk(brain, Path.join(brain.root, &1)))
  end

  defp walk(brain, dir) do
    rel = rel(brain, dir)

    case File.ls(dir) do
      {:ok, names} ->
        if hidden?(brain, rel) do
          []
        else
          here = if File.regular?(Path.join(dir, "About.md")), do: [rel], else: []

          subdirs =
            names
            |> Enum.sort()
            |> Enum.map(&Path.join(dir, &1))
            # symlinked folders are not followed, as in the cockpit
            |> Enum.filter(&match?({:ok, %File.Stat{type: :directory}}, File.lstat(&1)))

          here ++ Enum.flat_map(subdirs, &walk(brain, &1))
        end

      {:error, _} ->
        []
    end
  end

  defp folder(brain, rel) do
    {meta, body} =
      brain.root |> Path.join(rel) |> Path.join("About.md") |> File.read!() |> frontmatter()

    field = &Map.get(meta, &1, "")

    kind =
      case field.("type") do
        kind when kind in ["area", "project"] -> kind
        _ -> rel |> String.split("/") |> hd() |> String.trim_trailing("s")
      end

    %Folder{
      path: rel,
      kind: kind,
      title: first_of([field.("title_fr"), heading(body), Path.basename(rel)]),
      summary: first_of([field.("summary_fr"), field.("summary"), first_sentence(body)]),
      status: field.("status")
    }
  end

  defp rel(brain, abs), do: Path.relative_to(abs, brain.root)

  # Dot folders, private `files/`, and private parts unless shown, stay out of every list.
  defp hidden?(brain, rel) do
    base = Path.basename(rel)

    String.starts_with?(base, ".") or base == "files" or
      (not brain.show_private and private?(rel))
  end

  @doc false
  def frontmatter(text) do
    text = String.replace(text, "\r\n", "\n")

    with "---\n" <> after_open <- text,
         [block, rest] <- String.split(after_open, "\n---", parts: 2) do
      meta =
        for line <- String.split(block, "\n"),
            line != "" and not String.starts_with?(line, [" ", "\t", "-"]),
            [key, value] <- [String.split(line, ":", parts: 2)],
            into: %{} do
          {String.trim(key), value |> String.trim() |> String.trim("\"") |> String.trim("'")}
        end

      {meta, String.replace_prefix(rest, "\n", "")}
    else
      _ -> {%{}, text}
    end
  end

  @doc false
  def heading(body) do
    case Regex.run(~r/^#[ \t]+(.+?)[ \t]*$/m, body) do
      [_, title] -> title
      nil -> ""
    end
  end

  # The first sentence of the first paragraph under the title, the cockpit's fallback summary.
  defp first_sentence(body) do
    body
    |> String.split("\n\n")
    |> Enum.map(&String.trim/1)
    |> Enum.find(&(&1 != "" and not String.starts_with?(&1, ["#", "-", "|"])))
    |> case do
      nil ->
        ""

      para ->
        para = para |> String.split() |> Enum.join(" ")

        case Regex.run(~r/[.!?](\s|$)/, para, return: :index) do
          [{start, _} | _] -> binary_part(para, 0, start + 1)
          nil -> para
        end
    end
  end

  @doc false
  def first_of(values), do: Enum.find(values, "", &(&1 != ""))
end
