defmodule CockpitWeb.ListsLive do
  @moduledoc "« Listes »: every never-ending list of the brain; add, tick and move items (one commit each, « Annuler »)."
  use CockpitWeb, :live_view

  alias Cockpit.{Brain, Clock}
  alias Cockpit.Brain.Rewards
  alias CockpitWeb.Writes

  @impl true
  def mount(_params, _session, socket),
    do: {:ok, socket |> assign(page_title: "Listes", nav: :lists) |> load()}

  def load(socket), do: assign(socket, lists: Rewards.lists(Brain.configured()))

  @impl true
  def handle_event("list", params, socket) do
    op = %{
      action: params["action"] || "",
      text: params["text"] || "",
      n: int(params["n"]),
      to: int(params["to"]),
      item: params["item"] || ""
    }

    what = if op.action == "add", do: String.trim(op.text), else: op.item
    outcome = Rewards.change_list(Brain.configured(), params["file"] || "", op, Clock.today())
    {:noreply, socket |> Writes.done(outcome, "Liste mise à jour : " <> what) |> load()}
  end

  defp int(nil), do: 0

  defp int(text) do
    case Integer.parse(to_string(text)) do
      {n, ""} when n >= 0 -> n
      _ -> 0
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <h1 class="page-title">{t("Listes")}</h1>
      <section :for={{list, i} <- Enum.with_index(@lists)} id={"list-#{i}"} class="mt-8">
        <h2 class="section-title">
          {list.name} <span :if={list.rewards} class="pill">récompenses</span>
        </h2>
        <ul class="mt-3 space-y-2">
          <li
            :for={item <- list.items}
            class={["todo-card", item.done && "is-done"]}
            data-item={item.n}
          >
            <span class="todo-text">{item.text}</span>
            <div class="todo-actions">
              <button
                type="button"
                class="btn"
                phx-click="list"
                phx-value-action="toggle"
                phx-value-file={list.file}
                phx-value-n={item.n}
                phx-value-item={item.text}
              >
                {if item.done, do: "Décocher", else: "Cocher"}
              </button>
              <button
                :if={item.n > 0}
                type="button"
                class="btn"
                aria-label={"Monter : " <> item.text}
                phx-click="list"
                phx-value-action="move"
                phx-value-file={list.file}
                phx-value-n={item.n}
                phx-value-to={item.n - 1}
                phx-value-item={item.text}
              >↑</button>
              <button
                :if={item.n < length(list.items) - 1}
                type="button"
                class="btn"
                aria-label={"Descendre : " <> item.text}
                phx-click="list"
                phx-value-action="move"
                phx-value-file={list.file}
                phx-value-n={item.n}
                phx-value-to={item.n + 1}
                phx-value-item={item.text}
              >↓</button>
              <button
                :if={item.n > 0}
                type="button"
                class="btn"
                aria-label={"En haut : " <> item.text}
                phx-click="list"
                phx-value-action="move"
                phx-value-file={list.file}
                phx-value-n={item.n}
                phx-value-to="0"
                phx-value-item={item.text}
              >{t("En haut")}</button>
            </div>
          </li>
        </ul>
        <form id={"add-#{i}"} phx-submit="list" class="todo-form mt-3">
          <input type="hidden" name="action" value="add" />
          <input type="hidden" name="file" value={list.file} />
          <label>{t("Ajouter")}
          <input type="text" name="text" class="field" maxlength="200" required /></label>
          <button type="submit" class="btn btn-primary">{t("Ajouter")}</button>
        </form>
      </section>
    </Layouts.app>
    """
  end
end
