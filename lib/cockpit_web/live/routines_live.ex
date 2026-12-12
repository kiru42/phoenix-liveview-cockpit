defmodule CockpitWeb.RoutinesLive do
  @moduledoc "Routines: today's routines by part of the day (Valider / Annuler la validation), then the ones not due."
  use CockpitWeb, :live_view

  alias Cockpit.{Brain, Clock}
  alias Cockpit.Brain.Routines
  alias CockpitWeb.Writes

  @impl true
  def mount(_params, _session, socket) do
    {:ok, socket |> assign(page_title: "Routines", nav: :routines) |> load()}
  end

  @doc "Reads the routines (again on every brain change)."
  def load(socket) do
    today = Clock.today()
    all = Brain.configured() |> Routines.list(today) |> Enum.sort_by(& &1.name)
    {now, later} = Enum.split_with(all, &(&1.due_today or &1.done_today))

    groups =
      for part <- Routines.parts(),
          do: {part, Routines.part_label(part), Enum.filter(now, &(&1.part == part))}

    assign(socket, today: today, groups: groups, later: later)
  end

  @impl true
  def handle_event("check-in", %{"id" => id, "hash" => hash, "done" => done}, socket) do
    done = done == "true"
    routine = Enum.find(all(socket), &(&1.id == id))
    text = if routine, do: routine.text, else: ""

    outcome =
      Routines.check_in(Brain.configured(), %{id: id, hash: hash}, socket.assigns.today, done)

    message = if done, do: "Validée : " <> text, else: "Plus validée aujourd'hui : " <> text
    {:noreply, socket |> Writes.done(outcome, message) |> load()}
  end

  defp all(socket), do: Enum.flat_map(socket.assigns.groups, &elem(&1, 2)) ++ socket.assigns.later

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <p class="eyebrow">{CockpitWeb.Format.long_date(@today)}</p>
      <h1 class="page-title">{t("Routines")}</h1>

      <section
        :for={{part, label, routines} <- @groups}
        id={"part-" <> part}
        class="mt-8"
        aria-labelledby={"part-" <> part <> "-title"}
      >
        <h2 id={"part-" <> part <> "-title"} class="section-title">
          {t(label)} <span class="count">{length(routines)}</span>
        </h2>
        <p :if={routines == []} class="muted mt-2">{t("Rien ici.")}</p>
        <ul :if={routines != []} class="mt-3 space-y-2">
          <li :for={r <- routines} class={["todo-card", r.done_today && "is-done"]}>
            <span class="todo-text">{r.name}</span>
            <span class="todo-meta">
              <span class="pill">{r.cadence}</span>
              <span :if={r.est_label != ""} class="pill">{r.est_label}</span>
              <span :if={r.progress} class="pill">{r.progress.count}/{r.progress.target}</span>
              <span :if={r.streak > 0} class="pill" title="Série">{r.streak} {r.unit}</span>
              <span :if={r.grace} class="pill">À reprendre aujourd'hui</span>
              <span class="muted">{r.folder_title}</span>
            </span>
            <div class="todo-actions">
              <button
                :if={!r.done_today}
                type="button"
                class="btn btn-primary"
                phx-click="check-in"
                phx-value-id={r.id}
                phx-value-hash={r.hash}
                phx-value-done="true"
              >
                <.icon name="hero-check" class="size-4" /> {t("Valider")}
              </button>
              <button
                :if={r.done_today}
                type="button"
                class="btn"
                phx-click="check-in"
                phx-value-id={r.id}
                phx-value-hash={r.hash}
                phx-value-done="false"
              >
                {t("Validée · retirer")}
              </button>
            </div>
          </li>
        </ul>
      </section>

      <section class="mt-8" aria-labelledby="later-title">
        <h2 id="later-title" class="section-title">{t("Pas aujourd'hui")}</h2>
        <ul id="later" class="mt-3 space-y-2">
          <li :for={r <- @later} class="todo-card">
            <span class="todo-text">{r.name}</span>
            <span class="todo-meta">
              <span class="pill">{r.cadence}</span>
              <span class="muted">{r.folder_title}</span>
            </span>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end
end
