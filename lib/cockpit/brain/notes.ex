defmodule Cockpit.Brain.Notes do
  @moduledoc """
  Reads one Markdown note and renders it: frontmatter and title left out (the page shows the title), raw HTML dropped,
  links to other notes pointed at the in-app viewer. Paths out of the brain, private, in `files/`, in dot folders,
  through a symlink or not Markdown are refused.
  """

  alias Cockpit.Brain
  alias Cockpit.Brain.Note

  @extension [table: true, strikethrough: true, tasklist: true, autolink: false]
  # comrak escapes attributes and drops raw HTML and javascript:/vbscript:/file:/data: URLs while `unsafe` is off.
  @render [unsafe: false, escape: false]

  def note(%Brain{} = brain, rel) when is_binary(rel) do
    with {:ok, clean} <- note_path(brain, rel),
         {:ok, real} <- real_path(brain, clean),
         {:ok, source} <- read(real) do
      {meta, body} = Brain.frontmatter(source)

      title =
        Brain.first_of([
          Map.get(meta, "title_fr", ""),
          Brain.heading(body),
          Path.basename(clean, ".md")
        ])

      dir = if Path.dirname(clean) == ".", do: "", else: Path.dirname(clean)

      {:ok, %Note{path: clean, title: title, html: render(drop_title(body), dir)}}
    end
  end

  def note(_brain, _rel), do: {:error, :invalid}

  defp note_path(brain, rel) do
    cond do
      rel == "" or String.contains?(rel, ["\0", "\\"]) or String.starts_with?(rel, "/") ->
        {:error, :invalid}

      ".." in String.split(rel, "/") ->
        {:error, :invalid}

      true ->
        clean = clean_path(rel)
        dirs = clean |> String.split("/") |> Enum.drop(-1)

        cond do
          not String.ends_with?(clean, ".md") -> {:error, :invalid}
          Enum.any?(dirs, &(&1 == "files" or String.starts_with?(&1, "."))) -> {:error, :invalid}
          not brain.show_private and Brain.private?(clean) -> {:error, :not_found}
          true -> {:ok, clean}
        end
    end
  end

  # Symlinks inside the brain are never followed (as for folders): a link cannot lead out of it or to a private part.
  defp real_path(brain, clean) do
    parts = String.split(clean, "/")

    parts
    |> Enum.scan(&Path.join(&2, &1))
    |> Enum.reduce_while({:ok, Path.join(brain.root, clean)}, fn rel, ok ->
      case File.lstat(Path.join(brain.root, rel)) do
        {:ok, %File.Stat{type: :symlink}} -> {:halt, {:error, :invalid}}
        {:ok, %File.Stat{type: :regular}} -> {:cont, ok}
        {:ok, %File.Stat{type: :directory}} when rel != clean -> {:cont, ok}
        _ -> {:halt, {:error, :not_found}}
      end
    end)
  end

  defp read(real) do
    case File.read(real) do
      {:ok, source} -> {:ok, source}
      {:error, _} -> {:error, :not_found}
    end
  end

  defp drop_title(body), do: Regex.replace(~r/^#[ \t]+.+$/m, body, "", global: false)

  @doc "Renders Markdown to safe HTML; relative links to `.md` notes open the in-app viewer."
  def render(body, dir) do
    {:ok, doc} = MDEx.parse_document(body, extension: @extension)

    doc
    |> MDEx.traverse_and_update(fn
      %MDEx.Link{url: url} = link -> %{link | url: note_link(url, dir)}
      %MDEx.Image{url: url} = image -> %{image | url: safe_url(url)}
      %MDEx.HtmlBlock{} -> %MDEx.Text{literal: ""}
      %MDEx.HtmlInline{} -> %MDEx.Text{literal: ""}
      node -> node
    end)
    |> MDEx.to_html!(extension: @extension, render: @render)
  end

  defp note_link(dest, dir) do
    dest = safe_url(dest)

    cond do
      String.contains?(dest, "://") or String.starts_with?(dest, ["#", "mailto:"]) ->
        dest

      true ->
        target = dest |> String.split("#") |> hd() |> URI.decode()

        if String.ends_with?(target, ".md") do
          joined = if dir == "", do: target, else: dir <> "/" <> target
          "/notes?" <> URI.encode_query(%{"path" => clean_path(joined)})
        else
          dest
        end
    end
  rescue
    ArgumentError -> "#"
  end

  defp safe_url(url) do
    scheme = url |> String.split(":", parts: 2) |> hd() |> String.trim() |> String.downcase()

    if String.contains?(url, ":") and scheme in ~w(javascript vbscript data file),
      do: "#",
      else: url
  end

  @doc "`path.Clean` for slash paths: drops empty and `.` segments and resolves `..` (leading ones kept)."
  def clean_path(path) do
    path
    |> String.split("/")
    |> Enum.reduce([], fn
      segment, acc when segment in ["", "."] -> acc
      "..", [last | rest] when last != ".." -> rest
      segment, acc -> [segment | acc]
    end)
    |> Enum.reverse()
    |> Enum.join("/")
  end
end
