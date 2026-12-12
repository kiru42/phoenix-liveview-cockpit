defmodule CockpitWeb.ReviewLive do
  @moduledoc "« Revue »: the backlog to sort out (Fait, Reporter à…) and the brain lines to fix."
  use CockpitWeb, :live_view

  alias Cockpit.{Brain, Clock}
  alias Cockpit.Brain.{Review, TodoWrite, Todos}
  alias CockpitWeb.Writes

  @impl true
  def mount(_params, _session, socket),
    do: {:ok, socket |> assign(page_title: "Revue", nav: :review) |> load()}

  def load(socket) do
    today = Clock.today()
    review = Review.review(Brain.configured(), today)

    assign(socket,
      today: today,
      triage: review.triage,
      issues: review.issues,
      moves: TodoWrite.moves(today)
    )
  end

  @impl true
  def handle_event("tick", %{"id" => id, "hash" => hash}, socket) do
    outcome = TodoWrite.tick(Brain.configured(), %{id: id, hash: hash}, socket.assigns.today)
    {:noreply, socket |> Writes.done(outcome, "Fait : " <> text_of(socket, id)) |> load()}
  end

  def handle_event("postpone", %{"id" => id, "hash" => hash, "day" => day}, socket) do
    today = socket.assigns.today
    outcome = TodoWrite.postpone(Brain.configured(), %{id: id, hash: hash}, day, today)
    message = "Reportée au #{Todos.due_label(day, today)} : #{text_of(socket, id)}"
    {:noreply, socket |> Writes.done(outcome, message) |> load()}
  end

  defp text_of(socket, id) do
    case Enum.find(socket.assigns.triage.items, &(&1.todo.id == id)) do
      nil -> ""
      stale -> stale.todo.text
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <h1 class="page-title">{t("Revue")}</h1>

      <section class="mt-6" aria-labelledby="triage-title">
        <h2 id="triage-title" class="section-title">
          {t("À trier")} <span class="count">{@triage.total}</span>
        </h2>
        <p class="muted mt-1">
          Des todos qui n'ont pas bougé depuis 30 jours : fais-les, reporte-les ou garde-les.
        </p>
        <p :if={@triage.items == []} class="muted mt-2">{t("Rien à trier.")}</p>
        <ul id="triage" class="mt-3 space-y-2">
          <li :for={stale <- @triage.items} class="todo-card" data-todo={stale.todo.id}>
            <span class="todo-text">{stale.todo.text}</span>
            <span class="todo-meta">
              <span class="pill">{stale.days} jours</span>
              <span class="muted">{stale.todo.folder_title}</span>
            </span>
            <CockpitWeb.TodosLive.todo_actions todo={stale.todo} moves={@moves} edit={false} />
          </li>
        </ul>
      </section>

      <section class="mt-8" aria-labelledby="issues-title">
        <h2 id="issues-title" class="section-title">
          {t("Lignes à corriger")} <span class="count">{length(@issues)}</span>
        </h2>
        <p :if={@issues == []} class="muted mt-2">{t("Tout se lit bien.")}</p>
        <ul id="issues" class="mt-3 space-y-2">
          <li :for={issue <- @issues} class="todo-card">
            <span class="todo-text">{issue.text}</span>
            <span class="todo-meta"><span class="pill">{issue.problem}</span><span class="muted">{issue.folder}</span></span>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end
end
