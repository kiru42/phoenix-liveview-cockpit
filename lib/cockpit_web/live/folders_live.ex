defmodule CockpitWeb.FoldersLive do
  @moduledoc "Domaines et projets: every visible area and project with its French title and summary."
  use CockpitWeb, :live_view

  alias Cockpit.Brain

  @impl true
  def mount(_params, _session, socket) do
    folders = Brain.folders(Brain.configured())

    {:ok,
     assign(socket,
       page_title: "Domaines et projets",
       nav: :folders,
       sections: [
         {"areas", "Domaines", Enum.filter(folders, &(&1.kind == "area"))},
         {"projects", "Projets", Enum.filter(folders, &(&1.kind == "project"))}
       ]
     )}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <h1 class="page-title">{t("Domaines et projets")}</h1>

      <section :for={{id, label, folders} <- @sections} class="mt-8" aria-labelledby={id <> "-title"}>
        <h2 id={id <> "-title"} class="section-title">
          {label} <span class="count">{length(folders)}</span>
        </h2>
        <ul id={id} class="mt-3 space-y-2">
          <li :for={folder <- folders} class="todo-card">
            <.link navigate={note_path(folder.path)} class="todo-text font-semibold">
              {folder.title}
            </.link>
            <span :if={folder.summary != ""} class="muted block">{folder.summary}</span>
            <span class="todo-meta">
              <span :if={folder.status == "paused"} class="pill">En pause</span>
              <span class="pill">{CockpitWeb.Format.count(folder.open, "todo", "todos")}</span>
            </span>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end

  defp note_path(folder), do: "/notes?" <> URI.encode_query(%{"path" => folder <> "/About.md"})
end
