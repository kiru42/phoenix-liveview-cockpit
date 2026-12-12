defmodule CockpitWeb.BrainLive do
  @moduledoc "The Brain view, read only: home (« Par où commencer », santé), tree, search and map."

  use Phoenix.Component
  import CockpitWeb.I18n, only: [t: 1]
  alias Cockpit.Brain.Library

  @doc "The in-app reader of a note."
  def note_path(path), do: "/notes?" <> URI.encode_query(%{"path" => path})

  def library, do: Library.get(Cockpit.Brain.configured())

  attr :current, :atom, required: true

  @doc "Accueil · Arborescence · Recherche · Carte"
  def tabs(assigns) do
    ~H"""
    <nav aria-label="Brain" class="zoom mt-4">
      <.link
        :for={
          {key, label, path} <- [
            {:home, "Accueil", "/brain"},
            {:tree, "Arborescence", "/brain/tree"},
            {:search, "Recherche", "/brain/search"},
            {:map, "Carte", "/brain/map"},
            {:folders, "Domaines et projets", "/folders"}
          ]
        }
        navigate={path}
        aria-current={@current == key && "page"}
      >
        {t(label)}
      </.link>
    </nav>
    """
  end
end

defmodule CockpitWeb.BrainHomeLive do
  @moduledoc "« Par où commencer », the top folders and the brain's health."
  use CockpitWeb, :live_view

  alias Cockpit.Brain.Library
  import CockpitWeb.BrainLive, only: [note_path: 1, tabs: 1]

  @impl true
  def mount(_params, _session, socket),
    do: {:ok, socket |> assign(page_title: "Brain", nav: :brain) |> load()}

  def load(socket) do
    library = CockpitWeb.BrainLive.library()
    tops = Enum.filter(Library.tree(library).folders, &(&1.hint != ""))

    assign(socket,
      start: Library.start(library),
      tops: tops,
      health: Library.health(library),
      counts: Library.counts(library)
    )
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <h1 class="page-title">{t("Brain")}</h1>
      <.tabs current={:home} />
      <p class="muted mt-4">{@counts["all"]} notes</p>

      <section class="mt-6" aria-labelledby="start-title">
        <h2 id="start-title" class="section-title">{t("Par où commencer")}</h2>
        <h3 class="mt-3 font-semibold">{t("Livres lus")}</h3>
        <ul id="start-read" class="mt-2 space-y-1">
          <li :for={note <- @start.read}>
            <.link navigate={note_path(note.path)} class="folder-link">{note.title}</.link>
          </li>
        </ul>
        <h3 class="mt-3 font-semibold">{t("Dernières sources")}</h3>
        <ul id="start-sources" class="mt-2 space-y-1">
          <li :for={note <- @start.sources}>
            <.link navigate={note_path(note.path)} class="folder-link">{note.title}</.link>
          </li>
        </ul>
      </section>

      <section class="mt-6" aria-labelledby="tops-title">
        <h2 id="tops-title" class="section-title">{t("Les grands dossiers")}</h2>
        <ul id="tops" class="mt-3 space-y-2">
          <li :for={top <- @tops} class="todo-card">
            <.link navigate={"/brain/tree#" <> top.path} class="todo-text font-semibold">{top.label}</.link>
            <span class="muted">{top.hint} · {top.count} notes</span>
          </li>
        </ul>
      </section>

      <section class="mt-6" aria-labelledby="health-title">
        <h2 id="health-title" class="section-title">{t("Santé du brain")}</h2>
        <h3 class="mt-3 font-semibold">
          {t("Liens cassés")} <span class="count">{length(@health.broken)}</span>
        </h3>
        <ul id="broken" class="mt-2 space-y-1">
          <li :for={link <- Enum.take(@health.broken, 50)}>
            <.link navigate={note_path(link.from)} class="folder-link">{link.title}</.link>
            <span class="muted">→ {link.to}</span>
          </li>
        </ul>
        <h3 class="mt-3 font-semibold">
          {t("Pages jamais distillées")} <span class="count">{length(@health.undistilled)}</span>
        </h3>
        <ul id="undistilled" class="mt-2 space-y-1">
          <li :for={note <- Enum.take(@health.undistilled, 50)}>
            <.link navigate={note_path(note.path)} class="folder-link">{note.title}</.link>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end
end

defmodule CockpitWeb.BrainTreeLive do
  @moduledoc "Every visible folder and note."
  use CockpitWeb, :live_view

  alias Cockpit.Brain.Library
  import CockpitWeb.BrainLive, only: [note_path: 1, tabs: 1]

  @impl true
  def mount(_params, _session, socket),
    do: {:ok, socket |> assign(page_title: "Arborescence", nav: :brain) |> load()}

  def load(socket), do: assign(socket, tree: Library.tree(CockpitWeb.BrainLive.library()))

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <h1 class="page-title">{t("Arborescence")}</h1>
      <.tabs current={:tree} />
      <ul id="tree" class="tree mt-4">
        <li :for={folder <- @tree.folders}><.folder folder={folder} /></li>
        <li :for={note <- @tree.notes}>
          <.link navigate={note_path(note.path)}>{note.title}</.link>
        </li>
      </ul>
    </Layouts.app>
    """
  end

  attr :folder, :map, required: true

  defp folder(assigns) do
    ~H"""
    <details id={@folder.path}>
      <summary>
        <span class="font-semibold">{@folder.label}</span>
        <span :if={@folder.hint != ""} class="muted">— {@folder.hint}</span>
        <span class="count">{@folder.count}</span>
      </summary>
      <ul>
        <li :for={child <- @folder.folders}><.folder folder={child} /></li>
        <li :for={note <- @folder.notes}>
          <.link navigate={note_path(note.path)}>{note.title}</.link>
        </li>
      </ul>
    </details>
    """
  end
end

defmodule CockpitWeb.BrainSearchLive do
  @moduledoc "Finds notes by title or text, filtered by Livres, Sources, Projets, Domaines."
  use CockpitWeb, :live_view

  alias Cockpit.Brain.Library
  import CockpitWeb.BrainLive, only: [note_path: 1, tabs: 1]

  @labels [
    {"all", "Tout"},
    {"books", "Livres"},
    {"sources", "Sources"},
    {"projects", "Projets"},
    {"areas", "Domaines"}
  ]

  @impl true
  def mount(_params, _session, socket),
    do: {:ok, assign(socket, page_title: "Recherche", nav: :brain, labels: @labels)}

  @impl true
  def handle_params(params, _uri, socket) do
    scope = if params["scope"] in Library.scopes(), do: params["scope"], else: "all"
    q = params |> Map.get("q", "") |> to_string() |> String.slice(0, 200)
    {:noreply, socket |> assign(q: q, scope: scope) |> load()}
  end

  def load(socket) do
    library = CockpitWeb.BrainLive.library()

    assign(socket,
      hits: Library.search(library, socket.assigns.q, socket.assigns.scope, 60),
      counts: Library.counts(library)
    )
  end

  @impl true
  def handle_event("search", %{"q" => q}, socket) do
    {:noreply,
     push_patch(socket,
       to: "/brain/search?" <> URI.encode_query(q: q, scope: socket.assigns.scope)
     )}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <h1 class="page-title">{t("Recherche")}</h1>
      <.tabs current={:search} />
      <form id="search" phx-change="search" phx-submit="search" class="mt-4" role="search">
        <label class="sr-only" for="q">Chercher dans le brain</label>
        <input
          id="q"
          type="search"
          name="q"
          value={@q}
          class="field w-full"
          placeholder="Chercher…"
          phx-debounce="250"
          autocomplete="off"
        />
      </form>
      <nav id="scopes" aria-label="Filtres" class="zoom mt-3">
        <.link
          :for={{key, label} <- @labels}
          patch={"/brain/search?" <> URI.encode_query(q: @q, scope: key)}
          aria-current={@scope == key && "page"}
        >
          {t(label)} ({Map.get(@counts, key, 0)})
        </.link>
      </nav>
      <p :if={@q != "" and @hits == []} class="muted mt-4">{t("Rien trouvé.")}</p>
      <ul id="hits" class="mt-4 space-y-2">
        <li :for={hit <- @hits} class="todo-card">
          <.link navigate={note_path(hit.path)} class="todo-text font-semibold">{hit.title}</.link>
          <span class="muted text-sm">{hit.snippet}</span>
        </li>
      </ul>
    </Layouts.app>
    """
  end
end

defmodule CockpitWeb.BrainMapLive do
  @moduledoc "Draws the notes and their links (SVG, laid out on the server); `?private=hide` leaves the private parts off."
  use CockpitWeb, :live_view

  alias Cockpit.Brain.Library
  import CockpitWeb.BrainLive, only: [note_path: 1, tabs: 1]

  @impl true
  def mount(_params, _session, socket),
    do: {:ok, assign(socket, page_title: "Carte", nav: :brain)}

  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply, socket |> assign(hide: params["private"] == "hide") |> load()}
  end

  def load(socket) do
    brain = Cockpit.Brain.configured()
    map = Library.cached_map(brain, socket.assigns.hide)
    nodes = List.to_tuple(map.nodes)
    assign(socket, map: map, nodes: nodes, can_show: brain.show_private)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <h1 class="page-title">{t("Carte du brain")}</h1>
      <.tabs current={:map} />
      <p :if={@can_show} class="mt-3">
        <.link :if={!@hide} patch="/brain/map?private=hide" class="btn">{t("Cacher le privé")}</.link>
        <.link :if={@hide} patch="/brain/map" class="btn">{t("Montrer le privé")}</.link>
      </p>
      <svg
        id="map"
        class="brain-map mt-4"
        viewBox={"0 0 #{trunc(@map.width)} #{trunc(@map.height)}"}
        role="img"
        aria-label="Carte des notes et de leurs liens"
      >
        <line
          :for={{a, b} <- @map.edges}
          class="map-edge"
          x1={elem(@nodes, a).x}
          y1={elem(@nodes, a).y}
          x2={elem(@nodes, b).x}
          y2={elem(@nodes, b).y}
        />
        <a :for={node <- @map.nodes} href={note_path(node.path)}>
          <circle
            class={["map-node", "kind-" <> node.kind, node.private && "is-private"]}
            cx={node.x}
            cy={node.y}
            r={node.r}
          >
            <title>{node.title} — {node.path}</title>
          </circle>
        </a>
      </svg>
    </Layouts.app>
    """
  end
end
