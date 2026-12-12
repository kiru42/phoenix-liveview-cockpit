defmodule CockpitWeb.BookmarksLive do
  @moduledoc """
  « Favoris »: the links of Bookmarks.md, pinned first, then by folder; add, move, pin, archive, delete, one commit
  each, with « Annuler ».
  """
  use CockpitWeb, :live_view

  alias Cockpit.Brain
  alias Cockpit.Brain.Bookmarks
  alias CockpitWeb.Writes

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(page_title: "Favoris", nav: :bookmarks)
     |> assign(form: to_form(%{"url" => "", "title" => "", "folder" => ""}, as: :bookmark))
     |> load()}
  end

  @doc "The pinned links, then every folder with its own links (folders with none included, to move into)."
  def load(socket) do
    %{items: items, folders: folders} = Bookmarks.read(Brain.configured())

    paths =
      (if(Enum.any?(items, &(&1.folder == [])), do: [[]], else: []) ++
         Enum.map(folders, & &1.path))
      |> Enum.uniq()

    groups = for path <- paths, do: %{path: path, items: Enum.filter(items, &(&1.folder == path))}

    assign(socket,
      pinned: Enum.filter(items, & &1.pin),
      groups: groups,
      folders: Enum.map(folders, & &1.path)
    )
  end

  @impl true
  def handle_event("add", %{"bookmark" => params}, socket) do
    run(socket, %{
      action: "add",
      url: params["url"] || "",
      title: params["title"] || "",
      folder: split(params["folder"]),
      n: 0,
      item: ""
    })
  end

  def handle_event("bookmark", params, socket) do
    n =
      case Integer.parse(to_string(params["n"] || "")) do
        {n, ""} when n >= 0 -> n
        _ -> -1
      end

    run(socket, %{
      action: params["action"] || "",
      url: "",
      title: "",
      folder: split(params["folder"]),
      n: n,
      item: params["item"] || ""
    })
  end

  defp run(socket, op) do
    what =
      cond do
        String.trim(op.title) != "" -> String.trim(op.title)
        op.action == "add" -> Bookmarks.site(Bookmarks.link_href(op.url))
        true -> Bookmarks.site(op.item)
      end

    outcome = if op.n < 0, do: {:error, :stale}, else: Bookmarks.change(Brain.configured(), op)
    {:noreply, socket |> Writes.done(outcome, "Favoris mis à jour : " <> what) |> load()}
  end

  # a folder is its names joined by « / » (or a line break)
  defp split(nil), do: []

  defp split(text),
    do:
      text |> String.split(["\n", " / "]) |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))

  defp label([]), do: "Sans dossier"
  defp label(path), do: Enum.join(path, " / ")

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <h1 class="page-title">{t("Favoris")}</h1>

      <.form for={@form} id="add-bookmark" phx-submit="add" class="todo-form mt-4">
        <label>{t("Lien")}
        <input
          type="text"
          name={@form[:url].name}
          class="field"
          required
          maxlength="2048"
          placeholder="exemple.fr/page"
        /></label>
        <label>{t("Titre")}
        <input type="text" name={@form[:title].name} class="field" maxlength="300" /></label>
        <label>
          {t("Dossier")}
          <select name={@form[:folder].name} class="field">
            <option value="">{t("Boîte de réception")}</option>
            <option :for={path <- @folders} value={Enum.join(path, " / ")}>{label(path)}</option>
          </select>
        </label>
        <button type="submit" class="btn btn-primary">{t("Ajouter")}</button>
      </.form>

      <section :if={@pinned != []} class="mt-8" aria-labelledby="pinned-title">
        <h2 id="pinned-title" class="section-title">{t("Épinglés")}</h2>
        <ul id="pinned" class="mt-3 space-y-2">
          <li :for={b <- @pinned} class="todo-card">
            <a href={b.url} rel="noopener noreferrer" target="_blank" class="todo-text folder-link">{b.title}</a>
            <span class="muted">{b.site}</span>
          </li>
        </ul>
      </section>

      <section :for={{group, i} <- Enum.with_index(@groups)} id={"group-#{i}"} class="mt-8">
        <h2 class="section-title">
          {label(group.path)} <span class="count">{length(group.items)}</span>
        </h2>
        <ul class="mt-3 space-y-2">
          <li :for={b <- group.items} class="todo-card">
            <a href={b.url} rel="noopener noreferrer" target="_blank" class="todo-text folder-link">{b.title}</a>
            <span class="todo-meta">
              <span class="muted">{b.site}</span>
              <span :if={b.pin} class="pill">épinglé</span>
            </span>
            <div class="todo-actions">
              <button
                type="button"
                class="btn"
                phx-click="bookmark"
                phx-value-action="pin"
                phx-value-n={b.n}
                phx-value-item={b.url}
              >
                {if b.pin, do: "Désépingler", else: "Épingler"}
              </button>
              <form phx-submit="bookmark" class="inline-flex gap-1">
                <input type="hidden" name="action" value="move" />
                <input type="hidden" name="n" value={b.n} />
                <input type="hidden" name="item" value={b.url} />
                <select name="folder" class="field" aria-label={"Déplacer : " <> b.title}>
                  <option
                    :for={path <- @folders}
                    value={Enum.join(path, " / ")}
                    selected={path == b.folder}
                  >
                    {label(path)}
                  </option>
                </select>
                <button type="submit" class="btn">{t("Déplacer")}</button>
              </form>
              <button
                type="button"
                class="btn"
                phx-click="bookmark"
                phx-value-action="archive"
                phx-value-n={b.n}
                phx-value-item={b.url}
              >{t("Archiver")}</button>
              <button
                type="button"
                class="btn"
                phx-click="bookmark"
                phx-value-action="delete"
                phx-value-n={b.n}
                phx-value-item={b.url}
                data-confirm="Supprimer ce favori ?"
              >{t("Supprimer")}</button>
            </div>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end
end
