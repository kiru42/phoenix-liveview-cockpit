defmodule CockpitWeb.GoalsLive do
  @moduledoc "« Objectifs »: each pillar's goals with their progress and whether they are behind their plan."
  use CockpitWeb, :live_view

  alias Cockpit.{Brain, Clock}
  alias Cockpit.Brain.Rewards

  @impl true
  def mount(_params, _session, socket),
    do: {:ok, socket |> assign(page_title: "Objectifs", nav: :goals) |> load()}

  def load(socket) do
    goals = Rewards.goals(Brain.configured(), Clock.today())

    pillars =
      goals
      |> Enum.chunk_by(& &1.pillar)
      |> Enum.map(fn [first | _] = goals -> %{name: first.pillar, goals: goals} end)

    assign(socket, pillars: pillars)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <h1 class="page-title">{t("Objectifs")}</h1>
      <p :if={@pillars == []} class="muted mt-4">Aucun objectif écrit pour l'année.</p>
      <section :for={{pillar, i} <- Enum.with_index(@pillars)} id={"pillar-#{i}"} class="mt-8">
        <h2 class="section-title">{pillar.name}</h2>
        <ul class="mt-3 space-y-2">
          <li
            :for={goal <- pillar.goals}
            id={"goal-" <> goal.id}
            class={["todo-card", goal.state == "behind" && "is-late"]}
          >
            <span class="todo-text">
              <span class="pill">{goal.id}</span> {goal.title}
              <span :if={goal.proposed} class="pill">proposé</span>
              <span :if={goal.paused} class="pill">en pause</span>
            </span>
            <span class="todo-meta">
              <span :if={goal.measure != ""} class="muted">{goal.measure}</span>
              <span :if={goal.target > 0} class="pill">{goal.pct} %</span>
              <span :if={goal.label != ""} class="pill">{goal.label}</span>
              <span :if={goal.deadline != ""} class="muted">{goal.deadline}</span>
              <span class="muted">{goal.done} faites · {goal.open} ouvertes</span>
            </span>
            <progress :if={goal.target > 0} class="w-full" max="100" value={goal.pct}>{goal.pct} %</progress>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end
end
