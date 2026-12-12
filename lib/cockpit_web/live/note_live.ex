defmodule CockpitWeb.NoteLive do
  @moduledoc "One brain note rendered from Markdown; private, unsafe or missing paths are a 404."
  use CockpitWeb, :live_view

  alias Cockpit.Brain

  @impl true
  def mount(_params, _session, socket), do: {:ok, assign(socket, nav: :folders)}

  @impl true
  def handle_params(%{"path" => path}, _uri, socket) when is_binary(path) and path != "" do
    brain = Brain.configured()

    case Brain.note(brain, path) do
      {:ok, note} ->
        {:noreply,
         assign(socket, page_title: note.title, note: note, crumbs: crumbs(brain, note.path))}

      {:error, _} ->
        raise CockpitWeb.NotFoundError
    end
  end

  def handle_params(_params, _uri, _socket), do: raise(CockpitWeb.BadRequestError)

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <nav aria-label="Chemin" class="crumbs">
        <.link navigate={~p"/folders"}>{t("Brain")}</.link>
        <span :for={crumb <- @crumbs}>
          <span aria-hidden="true">/</span>
          <.link :if={crumb.path} navigate={crumb.path}>{crumb.label}</.link>
          <span :if={!crumb.path}>{crumb.label}</span>
        </span>
      </nav>
      <h1 class="page-title mt-2">{@note.title}</h1>
      <article class="note mt-6">{Phoenix.HTML.raw(@note.html)}</article>
    </Layouts.app>
    """
  end

  # Folder crumbs link to the folder's About.md when it has one; the note itself is plain text.
  defp crumbs(brain, path) do
    dirs = path |> Path.dirname() |> String.split("/", trim: true) |> Enum.reject(&(&1 == "."))

    dirs
    |> Enum.scan(&(&2 <> "/" <> &1))
    |> Enum.zip(dirs)
    |> Enum.map(fn {dir, label} ->
      about = dir <> "/About.md"
      linked? = about != path and File.regular?(Path.join(brain.root, about))
      link = if linked?, do: "/notes?" <> URI.encode_query(%{"path" => about})
      %{label: label, path: link}
    end)
  end
end
