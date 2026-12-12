defmodule Cockpit.Brain.Bookmarks do
  @moduledoc """
  Bookmarks (`resources/bookmarks/Bookmarks.md`): headings `##`…`######` are folders, one
  `- [Title](url) [pin:: true] [goal:: …] [project:: …] [problem:: …]` line per bookmark. A write changes one line;
  every other line stays byte for byte.
  """

  alias Cockpit.Brain
  alias Cockpit.Brain.{Change, Tx, Write}

  @file_path "resources/bookmarks/Bookmarks.md"
  @max_depth 5
  @header "# Bookmarks\n\nBrowser bookmarks managed from the cockpit's « Favoris » view: headings are folders, one link per line.\n"
  @inbox_default "0 INBOX"
  @archive_default "4 ARCHIVE"

  @link ~r/^[-*] \[((?:\\.|[^\]\\])*)\]\(((?:\\.|[^)\\\s])+)\)(.*)$/u
  @field ~r/\s*\[(pin|goal|project|problem):: ([^\]]*)\]/u
  @heading ~r/^(\#{2,6})\s+(.+?)\s*$/u
  @any_heading ~r/^(\#{1,6})\s/
  @escaped ~r/\\(.)/u
  @inbox ~r/^\d*\s*inbox$/i
  @archive ~r/^\d*\s*archives?$/i
  @host ~r/^https?:\/\/([^\/?#:]+)/i
  @scheme ~r/^[a-z][a-z0-9+.-]*:/i
  @http ~r/^https?:\/\/[^\/?#\s]+/i
  @bare_host ~r/^[\w-]+(\.[\w-]+)+([\/?#]\S*)?$/u
  @one_line ~r/\s*[\r\n\t]\s*/

  def file, do: @file_path

  @doc "A link as the cockpit opens it: an http(s) URL, a bare host gets https://, anything else \"\"."
  def link_href(link) do
    link = String.trim(link || "")

    cond do
      link == "" or String.contains?(link, [" ", "\t", "\r", "\n"]) -> ""
      Regex.match?(@http, link) -> link
      Regex.match?(@scheme, link) -> ""
      Regex.match?(@bare_host, link) -> "https://" <> link
      true -> ""
    end
  end

  @doc "A link's host without « www. »."
  def site(href) do
    host =
      case Regex.run(@host, href) do
        [_, host] -> host
        nil -> href
      end

    host
    |> String.replace_prefix("www.", "")
    |> String.replace_prefix("WWW.", "")
    |> String.downcase()
  end

  defp one_line(text), do: @one_line |> Regex.replace(text || "", " ") |> String.trim()

  defp problem_numbers(raw) do
    raw
    |> String.split(",")
    |> Enum.map(&String.trim/1)
    |> Enum.flat_map(fn part ->
      case Integer.parse(part) do
        {n, ""} when n >= 1 -> if Integer.to_string(n) == part, do: [n], else: []
        _ -> []
      end
    end)
    |> Enum.uniq()
  end

  defp read_line(line) do
    case Regex.run(@link, line) do
      [_, title, url, rest] ->
        base = %{
          n: 0,
          title: Regex.replace(@escaped, title, "\\1"),
          url: Regex.replace(@escaped, url, "\\1"),
          folder: [],
          pin: false,
          goals: [],
          project: "",
          problems: [],
          line: 0
        }

        bookmark =
          Enum.reduce(Regex.scan(@field, rest), base, fn [_, key, value], b ->
            value = String.trim(value)

            case key do
              "pin" ->
                %{b | pin: value == "true"}

              "goal" ->
                %{
                  b
                  | goals:
                      value
                      |> String.split(",")
                      |> Enum.map(&String.trim/1)
                      |> Enum.reject(&(&1 == ""))
                }

              "problem" ->
                %{b | problems: problem_numbers(value)}

              _ ->
                %{b | project: value}
            end
          end)

        bookmark
        |> Map.put(:rest, @field |> Regex.replace(rest, "") |> String.trim())
        |> Map.put(:site, site(bookmark.url))

      nil ->
        nil
    end
  end

  @doc "A bookmark's line: brackets escaped, fields in a fixed order, then what else it held."
  def format_line(b) do
    title =
      b.title
      |> one_line()
      |> String.replace("\\", "\\\\")
      |> String.replace("[", "\\[")
      |> String.replace("]", "\\]")

    url =
      b.url
      |> String.trim()
      |> String.replace("\\", "\\\\")
      |> String.replace("(", "\\(")
      |> String.replace(")", "\\)")
      |> String.replace(" ", "%20")

    Enum.join(
      [
        "- [#{title}](#{url})",
        if(b.pin, do: " [pin:: true]", else: ""),
        if(b.goals != [], do: " [goal:: #{Enum.join(b.goals, ", ")}]", else: ""),
        if(b.project != "", do: " [project:: #{b.project}]", else: ""),
        if(b.problems != [], do: " [problem:: #{Enum.join(b.problems, ", ")}]", else: ""),
        if(Map.get(b, :rest, "") != "", do: " " <> b.rest, else: "")
      ],
      ""
    )
  end

  @doc "Every bookmark with its folder, and every folder once, in file order: `{items, folders}`."
  def parse(source) do
    {items, folders, _, _} =
      source
      |> String.split("\n")
      |> Enum.with_index()
      |> Enum.reduce({[], [], [], MapSet.new()}, fn {raw, i}, {items, folders, stack, seen} ->
        line = String.trim_trailing(raw, "\r")

        case Regex.run(@heading, line) do
          [_, hashes, name] ->
            level = byte_size(hashes)
            stack = Enum.take(stack, min(level - 2, length(stack))) ++ [name]

            if MapSet.member?(seen, stack),
              do: {items, folders, stack, seen},
              else:
                {items, [%{path: stack, line: i, level: level} | folders], stack,
                 MapSet.put(seen, stack)}

          nil ->
            case read_line(line) do
              nil ->
                {items, folders, stack, seen}

              b ->
                {[%{b | n: length(items), folder: stack, line: i} | items], folders, stack, seen}
            end
        end
      end)

    {Enum.reverse(items), Enum.reverse(folders)}
  end

  defp top_folder(folders, pattern, fallback) do
    case Enum.find(folders, &(length(&1.path) == 1 and Regex.match?(pattern, hd(&1.path)))) do
      nil -> fallback
      folder -> hd(folder.path)
    end
  end

  @doc "Reads Bookmarks.md (empty when missing): `%{items, folders}`."
  def read(%Brain{root: root}) do
    source =
      case File.read(Path.join(root, @file_path)) do
        {:ok, source} -> source
        _ -> ""
      end

    {items, folders} = parse(source)
    %{items: items, folders: folders}
  end

  defp level_at(lines, i) do
    case Regex.run(@any_heading, Enum.at(lines, i)) do
      [_, hashes] -> byte_size(hashes)
      nil -> 0
    end
  end

  defp heading?(lines, i), do: Regex.match?(@any_heading, Enum.at(lines, i))

  @doc """
  Puts `line` at the end of `folder`'s own links (else right under its heading), creating the headings it lacks at the
  end of the deepest folder that exists.
  """
  def insert(lines, folder, line) do
    {items, folders} = parse(Enum.join(lines, "\n"))
    find = fn path -> Enum.find(folders, &(&1.path == path)) end
    depth = Enum.find(length(folder)..0//-1, &(&1 == 0 or find.(Enum.take(folder, &1)))) || 0
    found = find.(Enum.take(folder, depth))
    {start, level} = if found, do: {found.line, found.level}, else: {nil, 1}
    after_start = if start, do: start + 1, else: 0
    count = length(lines)

    last_own =
      if depth == length(folder),
        do: items |> Enum.filter(&(&1.folder == folder)) |> List.last(),
        else: nil

    cond do
      last_own ->
        {:ok, List.insert_at(lines, last_own.line + 1, line)}

      depth != length(folder) and level + length(folder) - depth > 6 ->
        {:error, :bad_input}

      true ->
        {position, block} =
          if depth == length(folder) do
            position =
              if start,
                do:
                  Enum.find((start + 1)..count//1, count, &(&1 == count or heading?(lines, &1))),
                else:
                  Enum.find(
                    0..(count - 1)//1,
                    count,
                    &(heading?(lines, &1) and level_at(lines, &1) >= 2)
                  )

            {position, []}
          else
            position =
              if start,
                do:
                  Enum.find((start + 1)..count//1, count, fn p ->
                    p == count or
                      (heading?(lines, p) and level_at(lines, p) <= level and
                         level_at(lines, p) >= 2)
                  end),
                else: count

            block =
              folder
              |> Enum.drop(depth)
              |> Enum.with_index()
              |> Enum.flat_map(fn {name, i} ->
                [String.duplicate("#", level + 1 + i) <> " " <> name, ""]
              end)

            {position, block}
          end

        block = block ++ [line]
        position = back_over_blanks(lines, position, after_start)

        block =
          if position > 0 and Enum.at(lines, position - 1) != "", do: ["" | block], else: block

        block =
          if position < count and Enum.at(lines, position) != "", do: block ++ [""], else: block

        {:ok, Enum.take(lines, position) ++ block ++ Enum.drop(lines, position)}
    end
  end

  defp back_over_blanks(lines, position, floor) do
    if position > floor and Enum.at(lines, position - 1) == "",
      do: back_over_blanks(lines, position - 1, floor),
      else: position
  end

  defp check_folder(folder) do
    out = Enum.map(folder, &String.trim/1)

    if Enum.any?(out, &(&1 == "" or String.contains?(&1, ["\r", "\n"]))) or
         length(out) > @max_depth,
       do: Tx.refuse!(:bad_input),
       else: out
  end

  @doc """
  Applies one bookmark operation (`%{action: "add" | "move" | "pin" | "archive" | "delete", url:, title:, folder:
  [names], n:, item: url as the page saw it}`) and commits it: `done: bookmarks: cockpit bookmark "…"`.
  """
  def change(%Brain{} = brain, op) do
    Write.apply(brain, fn tx ->
      exists = Tx.exists?(tx, @file_path)
      source = if exists, do: Tx.read(tx, @file_path), else: @header
      lines = String.split(source, "\n")
      {items, folders} = parse(source)

      result =
        if op.action == "add" do
          url = link_href(op.url)
          if url == "", do: Tx.refuse!(:bad_input)
          title = one_line(op.title)
          title = if title == "", do: site(url), else: title
          if String.length(title) > 300, do: Tx.refuse!(:bad_input)

          folder =
            if op.folder == [],
              do: [top_folder(folders, @inbox, @inbox_default)],
              else: check_folder(op.folder)

          line =
            format_line(%{
              title: title,
              url: url,
              pin: false,
              goals: [],
              project: "",
              problems: [],
              rest: ""
            })

          {:write, ok!(insert(lines, folder, line)), "add " <> title}
        else
          current = Enum.at(items, op.n)
          if not exists or current == nil or current.url != op.item, do: Tx.refuse!(:stale)

          case op.action do
            "delete" ->
              {:write, List.delete_at(lines, current.line), "delete " <> current.title}

            "pin" ->
              next = %{current | pin: not current.pin}

              {:write, List.replace_at(lines, current.line, format_line(next)),
               "#{if next.pin, do: "pin", else: "unpin"} #{current.title}"}

            action when action in ["archive", "move"] ->
              {to, label} =
                if action == "archive" do
                  root = top_folder(folders, @archive, @archive_default)
                  if List.first(current.folder) == root, do: Tx.refuse!(:bad_input)

                  to =
                    if length(current.folder) > 1,
                      do: [root, List.last(current.folder)],
                      else: [root]

                  {to, "archive " <> current.title}
                else
                  to = check_folder(op.folder)
                  if to == [], do: Tx.refuse!(:bad_input)
                  {to, "move #{current.title} → #{Enum.join(to, " / ")}"}
                end

              if to == current.folder,
                do: :nothing,
                else:
                  {:write,
                   ok!(insert(List.delete_at(lines, current.line), to, format_line(current))),
                   label}

            _ ->
              Tx.refuse!(:bad_input)
          end
        end

      case result do
        :nothing ->
          {:ok, %Change{}}

        {:write, lines, label} ->
          Tx.write(tx, @file_path, Enum.join(lines, "\n"))
          {:ok, Change.new(@file_path, "bookmarks", "bookmark", label)}
      end
    end)
  end

  defp ok!({:ok, lines}), do: lines
  defp ok!({:error, reason}), do: Tx.refuse!(reason)
end
