defmodule Cockpit.Brain.Library do
  @moduledoc """
  The Brain view's library: every visible note, for the tree, the search, the home (« Par où commencer », health)
  and the map. Kept in ETS while the brain's history does not move, 2 minutes at most.
  """

  alias Cockpit.Brain
  alias Cockpit.Brain.Notes

  @reading_list "resources/reference/Reading List.md"
  @books_dir "resources/reference/Books"
  @sources_dir "resources/sources"
  @sources_index "resources/sources/INDEX.md"
  @scopes ~w(all books sources projects areas)
  @md_link ~r/\[[^\]]*\]\(([^)\s]+)\)/
  @wiki_link ~r/\[\[([^\]|#]+)(?:[#|][^\]]*)?\]\]/
  @table_link ~r/^\|\s*\[([^\]]+)\]\(([^)]+)\)/
  @table __MODULE__

  def scopes, do: @scopes

  defstruct notes: [], by_path: %{}

  @doc "Every visible note of `brain` (cached while its history does not move)."
  def get(%Brain{} = brain) do
    key = {brain.root, brain.show_private}
    stamp = stamp(brain)
    now = System.monotonic_time(:second)

    case :ets.lookup(@table, key) do
      [{^key, ^stamp, at, library}] when now - at < 120 ->
        library

      _ ->
        library = read(brain)
        :ets.insert(@table, {key, stamp, now, library})
        library
    end
  end

  @doc "Makes the cache table (called once from `Cockpit.Application.start/2`, which owns it)."
  def ensure_table do
    if :ets.whereis(@table) == :undefined do
      :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    end

    :ok
  end

  # Moves with every commit, pull or revert: the reflog of HEAD.
  defp stamp(brain) do
    case File.stat(Path.join(brain.root, ".git/logs/HEAD"), time: :posix) do
      {:ok, stat} -> {stat.mtime, stat.size}
      _ -> nil
    end
  end

  defp read(brain) do
    notes = walk(brain, brain.root, [])
    by_path = notes |> Enum.with_index() |> Map.new(fn {note, i} -> {note.path, i} end)
    library = %__MODULE__{notes: notes, by_path: by_path}
    books = books(library)
    by_name = Map.new(notes, &{String.downcase(stem(&1.path)), &1.path})

    notes =
      notes
      # folding 7 MB of Markdown is the slow part: spread it over the schedulers
      |> Task.async_stream(&fold_note/1, ordered: true, timeout: :infinity)
      |> Enum.map(fn {:ok, note} -> note end)
      |> Enum.map(fn note ->
        {links, broken} =
          Enum.reduce(note.links, {[], []}, fn link, {links, broken} ->
            case link do
              "wiki:" <> name ->
                case Map.get(by_name, String.downcase(name)) do
                  nil -> {links, broken}
                  to -> {[to | links], broken}
                end

              link ->
                cond do
                  Map.has_key?(by_path, link) ->
                    {[link | links], broken}

                  String.contains?("/" <> link, "/files/") or
                    (Brain.private?(link) and not brain.show_private) or
                      File.exists?(Path.join(brain.root, link)) ->
                    {links, broken}

                  true ->
                    {links, [link | broken]}
                end
            end
          end)

        %{
          note
          | scope: scope_of(note.path, books),
            links: Enum.reverse(links),
            broken: Enum.reverse(broken)
        }
      end)

    %{library | notes: notes}
  end

  defp fold_note(note), do: %{note | folded_title: fold(note.title), folded_text: fold(note.text)}

  defp walk(brain, dir, acc) do
    case File.ls(dir) do
      {:ok, names} ->
        names
        |> Enum.sort()
        |> Enum.reduce(acc, fn name, acc ->
          abs = Path.join(dir, name)
          rel = Path.relative_to(abs, brain.root)

          case File.lstat(abs) do
            {:ok, %{type: :directory}} ->
              if hidden_dir?(brain, rel), do: acc, else: walk(brain, abs, acc)

            {:ok, %{type: :regular}} ->
              if String.ends_with?(rel, ".md") and (brain.show_private or not Brain.private?(rel)) do
                case File.read(abs) do
                  {:ok, source} -> acc ++ [new_note(rel, source)]
                  _ -> acc
                end
              else
                acc
              end

            _ ->
              acc
          end
        end)

      _ ->
        acc
    end
  end

  defp hidden_dir?(brain, rel) do
    base = Path.basename(rel)

    String.starts_with?(base, ".") or base == "files" or
      (not brain.show_private and Brain.private?(rel))
  end

  defp new_note(rel, source) do
    {meta, body} = Brain.frontmatter(source)

    %{
      path: rel,
      title: Brain.first_of([Map.get(meta, "title_fr", ""), Brain.heading(body), stem(rel)]),
      scope: "",
      distill: Map.get(meta, "distill", ""),
      links: raw_links(rel, body),
      broken: [],
      text: body,
      folded_title: "",
      folded_text: ""
    }
  end

  defp stem(path), do: path |> Path.basename() |> String.replace_suffix(".md", "")

  defp dir_of(path) do
    case Path.dirname(path) do
      "." -> ""
      dir -> dir
    end
  end

  @doc "A note's links to other notes: relative Markdown links resolved from its folder, and `wiki:Name`."
  def raw_links(from, body) do
    md =
      for [_, target] <- Regex.scan(@md_link, body),
          not (String.contains?(target, "://") or String.starts_with?(target, ["#", "mailto:"])),
          target = target |> String.split("#") |> hd() |> decode(),
          String.ends_with?(target, ".md"),
          path =
            (case target do
               "/" <> absolute -> Notes.clean_path(absolute)
               _ -> Notes.clean_path(dir_of(from) <> "/" <> target)
             end),
          not (String.starts_with?(path, "../") or path == ".."),
          do: path

    wiki =
      for [_, name] <- Regex.scan(@wiki_link, body) do
        "wiki:" <> (name |> String.trim() |> String.replace_suffix(".md", ""))
      end

    md ++ wiki
  end

  defp decode(text) do
    URI.decode(text)
  rescue
    ArgumentError -> text
  end

  defp scope_of(path, books) do
    cond do
      MapSet.member?(books, path) or String.starts_with?(path, @books_dir <> "/") -> "books"
      String.starts_with?(path, @sources_dir <> "/") -> "sources"
      String.starts_with?(path, "projects/") -> "projects"
      String.starts_with?(path, "areas/") -> "areas"
      true -> ""
    end
  end

  @doc "Lowers a text and drops its accents, for a search that finds « été » with « ete »."
  def fold(text) do
    text
    |> String.downcase()
    |> :unicode.characters_to_nfd_binary()
    |> String.replace(~r/\p{Mn}/u, "")
    |> :unicode.characters_to_nfc_binary()
  end

  defp books(library) do
    case note(library, @reading_list) do
      nil -> MapSet.new()
      list -> MapSet.new(raw_links(@reading_list, list.text))
    end
  end

  def note(library, path) do
    case Map.fetch(library.by_path, path) do
      {:ok, i} -> Enum.at(library.notes, i)
      :error -> nil
    end
  end

  # ---------- tree ----------

  defp top_name("projects"), do: {"Projets", "ce qui a une fin et une date"}
  defp top_name("areas"), do: {"Domaines", "ce que tu entretiens toujours"}
  defp top_name("resources"), do: {"Ressources", "livres, sources, idées, journal, listes"}
  defp top_name("archives"), do: {"Archives", "projets finis ou abandonnés"}
  defp top_name(_), do: nil

  @doc "The brain's folders and notes, top folders in PARA order, then the notes at the root."
  def tree(%__MODULE__{} = library) do
    root = %{name: "", path: "", label: "Brain", hint: "", notes: [], folders: %{}, count: 0}

    library.notes
    |> Enum.reduce(root, fn note, root ->
      parts = String.split(note.path, "/")
      put_note(root, Enum.drop(parts, -1), [], %{path: note.path, title: note.title})
    end)
    |> sort_tree(true)
  end

  defp put_note(folder, [], _trail, ref), do: %{folder | notes: [ref | folder.notes]}

  defp put_note(folder, [dir | rest], trail, ref) do
    trail = trail ++ [dir]

    child =
      Map.get_lazy(folder.folders, dir, fn ->
        {label, hint} = (length(trail) == 1 && top_name(dir)) || {dir, ""}

        %{
          name: dir,
          path: Enum.join(trail, "/"),
          label: label,
          hint: hint,
          notes: [],
          folders: %{},
          count: 0
        }
      end)

    %{folder | folders: Map.put(folder.folders, dir, put_note(child, rest, trail, ref))}
  end

  @para ~w(projects areas resources archives)

  defp sort_tree(folder, top) do
    children = folder.folders |> Map.values() |> Enum.map(&sort_tree(&1, false))

    children =
      Enum.sort_by(children, fn child ->
        order = if top, do: Enum.find_index(@para, &(&1 == child.name)) || 99, else: 99
        {order, String.downcase(child.label)}
      end)

    notes = Enum.sort_by(folder.notes, &String.downcase(&1.title))
    count = length(notes) + Enum.sum_by(children, & &1.count)
    %{folder | notes: notes, folders: children, count: count}
  end

  # ---------- search ----------

  @doc "The notes whose title or text holds every word of `query`, titles first; `scope` narrows to one filter."
  def search(%__MODULE__{} = library, query, scope, limit) do
    words = query |> fold() |> String.split()

    if words == [] do
      []
    else
      library.notes
      |> Enum.filter(&(scope in ["", "all"] or &1.scope == scope))
      |> Enum.flat_map(fn note ->
        Enum.reduce_while(words, 0, fn word, score ->
          cond do
            String.contains?(note.folded_title, word) -> {:cont, score + 10}
            String.contains?(note.folded_text, word) -> {:cont, score + 1}
            true -> {:halt, nil}
          end
        end)
        |> case do
          nil ->
            []

          score ->
            [
              {score,
               %{
                 path: note.path,
                 title: note.title,
                 scope: note.scope,
                 snippet: snippet(note.text, hd(words))
               }}
            ]
        end
      end)
      |> Enum.sort_by(fn {score, hit} -> {-score, hit.title} end)
      |> Enum.take(limit)
      |> Enum.map(&elem(&1, 1))
    end
  end

  @doc "How many notes each search filter holds."
  def counts(%__MODULE__{} = library) do
    Enum.reduce(library.notes, %{"all" => length(library.notes)}, fn note, acc ->
      if note.scope == "", do: acc, else: Map.update(acc, note.scope, 1, &(&1 + 1))
    end)
  end

  defp snippet(text, word) do
    case Enum.find(String.split(text, "\n"), &String.contains?(fold(&1), word)) do
      nil ->
        ""

      line ->
        line =
          Regex.replace(@md_link, line, fn all, _ ->
            all |> String.split("](") |> hd() |> String.slice(1..-1//1)
          end)
          |> lstrip(~c"#->* ")
          |> strip(~c"| ")
          |> String.trim()

        if String.length(line) > 180, do: String.slice(line, 0, 177) <> "…", else: line
    end
  end

  defp lstrip(<<c, rest::binary>> = text, set),
    do: if(c in set, do: lstrip(rest, set), else: text)

  defp lstrip("", _set), do: ""

  defp strip(text, set),
    do: text |> lstrip(set) |> String.reverse() |> lstrip(set) |> String.reverse()

  # ---------- home ----------

  @doc "« Par où commencer »: the Reading List's « ## Read » rows and the last 5 rows of the sources index."
  def start(%__MODULE__{} = library) do
    read =
      case note(library, @reading_list) do
        nil ->
          []

        list ->
          list.text
          |> String.split("\n")
          |> Enum.reduce({"", []}, fn line, {section, rows} ->
            case line do
              "## " <> title ->
                {String.trim(title), rows}

              _ when section == "Read" ->
                case row_link(library, @reading_list, line) do
                  nil -> {section, rows}
                  row -> {section, rows ++ [row]}
                end

              _ ->
                {section, rows}
            end
          end)
          |> elem(1)
      end

    sources =
      case note(library, @sources_index) do
        nil ->
          []

        index ->
          for line <- String.split(index.text, "\n"),
              cells = String.split(line, "|"),
              length(cells) >= 3,
              row = row_link(library, @sources_index, "|" <> Enum.at(cells, 2)),
              row != nil do
            row
          end
          |> Enum.reverse()
          |> Enum.take(5)
      end

    %{read: read, sources: sources}
  end

  defp row_link(library, from, line) do
    with [_, title, target] <- Regex.run(@table_link, line),
         [link | _] <- raw_links(from, "[#{title}](#{target})"),
         true <- Map.has_key?(library.by_path, link) do
      %{path: link, title: title}
    else
      _ -> nil
    end
  end

  @doc "The broken links (private `files/` left out) and the `resources/reference` pages at distill 0 or none."
  def health(%__MODULE__{} = library) do
    %{
      broken:
        for(
          note <- library.notes,
          to <- note.broken,
          do: %{from: note.path, title: note.title, to: to}
        ),
      undistilled:
        for(
          note <- library.notes,
          String.starts_with?(note.path, "resources/reference/") and note.distill in ["", "0"],
          do: %{path: note.path, title: note.title}
        )
    }
  end

  # ---------- map ----------

  @w 1600.0
  @h 1100.0

  @doc "The map of `brain`, kept with the library while the brain's history does not move."
  def cached_map(%Brain{} = brain, hide_private) do
    key = {:map, brain.root, brain.show_private, hide_private}
    stamp = stamp(brain)

    case :ets.lookup(@table, key) do
      [{^key, ^stamp, map}] ->
        map

      _ ->
        map = map(get(brain), hide_private)
        :ets.insert(@table, {key, stamp, map})
        map
    end
  end

  @doc """
  Lays the notes out with a force layout (Fruchterman–Reingold, fixed start on a spiral, no randomness: same brain,
  same map). With `hide_private` the private notes stay off the map even when shown elsewhere.
  """
  def map(%__MODULE__{} = library, hide_private) do
    notes =
      library.notes
      |> Enum.reject(&(hide_private and Brain.private?(&1.path)))
      |> Enum.sort_by(& &1.path)

    index = notes |> Enum.with_index() |> Map.new(fn {note, i} -> {note.path, i} end)
    n = length(notes)

    {edges, _} =
      notes
      |> Enum.with_index()
      |> Enum.reduce({[], MapSet.new()}, fn {note, i}, acc ->
        Enum.reduce(note.links, acc, fn to, {edges, seen} ->
          j = Map.get(index, to)
          pair = j && {min(i, j), max(i, j)}

          if j != nil and j != i and not MapSet.member?(seen, pair),
            do: {[{i, j} | edges], MapSet.put(seen, pair)},
            else: {edges, seen}
        end)
      end)

    edges = Enum.reverse(edges)

    deg =
      Enum.reduce(edges, :array.new(n, default: 0), fn {a, b}, deg -> deg |> inc(a) |> inc(b) end)

    deg = :array.to_list(deg) |> List.to_tuple()

    start =
      for i <- 0..(n - 1)//1 do
        angle = i * 2.399963
        radius = 18.0 * :math.sqrt(i + 1)
        {@w / 2 + radius * :math.cos(angle), @h / 2 + radius * :math.sin(angle)}
      end
      |> List.to_tuple()

    pos = if n > 1, do: layout(start, deg, edges, n), else: start

    nodes =
      notes
      |> Enum.with_index()
      |> Enum.map(fn {note, i} ->
        {x, y} = elem(pos, i)
        d = elem(deg, i)

        %{
          path: note.path,
          title: note.title,
          kind:
            note.path
            |> String.split("/", parts: 2)
            |> then(&if(length(&1) == 2, do: hd(&1), else: "root")),
          private: Brain.private?(note.path),
          links: d,
          x: round1(x),
          y: round1(y),
          r: round1(2.5 + :math.sqrt(d) * 1.6)
        }
      end)

    %{width: @w, height: @h, nodes: nodes, edges: edges}
  end

  defp inc(array, i), do: :array.set(i, :array.get(i, array) + 1, array)
  defp round1(value), do: Float.round(value * 1.0, 1)

  defp layout(start, deg, edges, n) do
    k = :math.sqrt(@w * @h / n)
    linked = for i <- 0..(n - 1), elem(deg, i) > 0, do: i

    pos =
      Enum.reduce(1..200, {start, @w / 8}, fn _, {pos, temp} ->
        disp = attract(edges, pos, deg, k, repulse(linked, pos, k))

        pos =
          Enum.reduce(linked, pos, fn i, pos ->
            {x, y} = elem(pos, i)
            {dx, dy} = Map.get(disp, i, {0.0, 0.0})
            dx = dx + (@w / 2 - x) * 0.012
            dy = dy + (@h / 2 - y) * 0.012
            d = :math.sqrt(dx * dx + dy * dy) + 0.01
            step = min(d, temp)
            put_elem(pos, i, {x + dx / d * step, y + dy / d * step})
          end)

        {pos, max(temp * 0.97, 1.0)}
      end)
      |> elem(0)

    # notes with no link go in rows at the bottom; the linked ones fill the frame above them
    isolated = n - length(linked)
    per_row = 96
    band = div(isolated + per_row - 1, per_row) * 16.0

    {min_x, max_x, min_y, max_y} =
      Enum.reduce(linked, {:infinity, nil, :infinity, nil}, fn i, {a, b, c, d} ->
        {x, y} = elem(pos, i)
        {min(a, x), max_num(b, x), min(c, y), max_num(d, y)}
      end)

    {min_x, max_x, min_y, max_y} =
      if linked == [], do: {0.0, 0.0, 0.0, 0.0}, else: {min_x, max_x, min_y, max_y}

    scale = min((@w - 60) / max(max_x - min_x, 1.0), (@h - 60 - band) / max(max_y - min_y, 1.0))
    ox = (@w - (max_x - min_x) * scale) / 2
    oy = (@h - band - (max_y - min_y) * scale) / 2

    Enum.reduce(0..(n - 1), {pos, 0}, fn i, {pos, row} ->
      if elem(deg, i) == 0 do
        {put_elem(
           pos,
           i,
           {30.0 + rem(row, per_row) * 16.0, @h - band + div(row, per_row) * 16.0}
         ), row + 1}
      else
        {x, y} = elem(pos, i)
        {put_elem(pos, i, {ox + (x - min_x) * scale, oy + (y - min_y) * scale}), row}
      end
    end)
    |> elem(0)
  end

  defp max_num(nil, x), do: x
  defp max_num(a, x), do: max(a, x)

  # every linked note pushes every other one away: {dx, dy} per linked note, in a map (rows spread over schedulers)
  defp repulse(linked, pos, k) do
    k2 = k * k
    points = Enum.map(linked, &{&1, elem(pos, &1)})
    size = max(div(length(points), System.schedulers_online()) + 1, 16)

    points
    |> Enum.chunk_every(size)
    |> Task.async_stream(fn chunk -> Enum.map(chunk, &push(&1, points, k2)) end,
      timeout: :infinity
    )
    |> Enum.flat_map(fn {:ok, rows} -> rows end)
    |> Map.new()
  end

  defp push({i, {xi, yi}}, points, k2) do
    {fx, fy} =
      Enum.reduce(points, {0.0, 0.0}, fn
        {^i, _}, acc ->
          acc

        {_, {xj, yj}}, {fx, fy} ->
          ddx = xi - xj
          ddy = yi - yj
          force = k2 / (ddx * ddx + ddy * ddy + 0.01)
          {fx + ddx * force, fy + ddy * force}
      end)

    {i, {fx, fy}}
  end

  defp attract(edges, pos, deg, k, disp) do
    Enum.reduce(edges, disp, fn {a, b}, disp ->
      {xa, ya} = elem(pos, a)
      {xb, yb} = elem(pos, b)
      ddx = xa - xb
      ddy = ya - yb
      d = :math.sqrt(ddx * ddx + ddy * ddy) + 0.01
      # hub links pull less (an index note would otherwise collapse everything onto itself)
      force = d / k / :math.sqrt(elem(deg, a) * elem(deg, b))
      {ax, ay} = Map.get(disp, a, {0.0, 0.0})
      {bx, by} = Map.get(disp, b, {0.0, 0.0})

      disp
      |> Map.put(a, {ax - ddx * force, ay - ddy * force})
      |> Map.put(b, {bx + ddx * force, by + ddy * force})
    end)
  end
end
