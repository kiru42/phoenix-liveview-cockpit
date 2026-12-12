defmodule CockpitWeb.TodayLive do
  @moduledoc "« Aujourd'hui »: today's load against the free time, the next task, the 7 next days, what is due now."
  use CockpitWeb, :live_view

  alias Cockpit.{Brain, Clock}
  alias Cockpit.Brain.{Load, TodoWrite, Todos}
  alias CockpitWeb.Writes

  @impl true
  def mount(_params, _session, socket) do
    {:ok, socket |> assign(page_title: "Aujourd'hui", nav: :today) |> load()}
  end

  @doc "Reads the day (again on every brain change)."
  def load(socket) do
    today = Clock.today()
    planner = Load.planner(Brain.configured(), today, Cockpit.Calendar.busy())
    t = Date.to_iso8601(today)

    {focus, rest} = Enum.split_with(planner.todos, & &1.doing)

    due_now =
      rest
      |> Enum.filter(fn todo ->
        overdue =
          case Todos.period(todo.due) do
            {_, last} -> Date.before?(last, today)
            nil -> false
          end

        overdue or todo.due == t or (todo.plan != "" and todo.plan <= t)
      end)
      |> Enum.map(&%{&1 | due_label: Todos.due_label(&1.due, today)})
      |> Enum.sort_by(&(-elem(Load.score(&1, today), 0)))

    next =
      case Load.next(planner) do
        {todo, why} -> %{todo: %{todo | due_label: Todos.due_label(todo.due, today)}, why: why}
        nil -> nil
      end

    assign(socket,
      today: today,
      day: Load.day(planner, today),
      week: for(i <- 0..6, do: Load.day(planner, Date.add(today, i))),
      due_now: due_now,
      focus: focus,
      next: next,
      moves: TodoWrite.moves(today)
    )
  end

  @impl true
  def handle_event("tick", %{"id" => id, "hash" => hash}, socket) do
    text = text_of(socket, id)
    outcome = TodoWrite.tick(Brain.configured(), %{id: id, hash: hash}, socket.assigns.today)
    {:noreply, socket |> Writes.done(outcome, "Fait : " <> text) |> load()}
  end

  def handle_event("postpone", %{"id" => id, "hash" => hash, "day" => day}, socket) do
    text = text_of(socket, id)
    today = socket.assigns.today
    outcome = TodoWrite.postpone(Brain.configured(), %{id: id, hash: hash}, day, today)
    message = "Reportée au #{Todos.due_label(day, today)} : #{text}"
    {:noreply, socket |> Writes.done(outcome, message) |> load()}
  end

  defp text_of(socket, id) do
    todos =
      socket.assigns.due_now ++
        socket.assigns.focus ++ List.wrap(socket.assigns.next && socket.assigns.next.todo)

    case Enum.find(todos, &(&1.id == id)) do
      nil -> ""
      todo -> todo.text
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <p class="eyebrow">{CockpitWeb.Format.long_date(@today)}</p>
      <h1 class="page-title">{t("Aujourd'hui")}</h1>

      <p id="load" class={["load-bar mt-4", "level-" <> @day.level]}>
        <span class="load-figure">{@day.figure}</span> {@day.phrase}
      </p>

      <section :if={@next} id="next" class="mt-8" aria-labelledby="next-title">
        <h2 id="next-title" class="section-title">{t("Prochaine tâche")}</h2>
        <div class="todo-card mt-3">
          <span class="todo-text">{@next.todo.text}</span>
          <span class="todo-meta">
            <span :for={why <- @next.why} class="pill">{why}</span>
            <span class="muted">{@next.todo.folder_title}</span>
          </span>
          <CockpitWeb.TodosLive.todo_actions todo={@next.todo} moves={@moves} edit={false} />
        </div>
      </section>

      <section :if={@focus != []} class="mt-8" aria-labelledby="focus-title">
        <h2 id="focus-title" class="section-title">{t("En focus")}</h2>
        <ul id="focus" class="mt-3 space-y-2">
          <li :for={todo <- @focus} class="todo-card">
            <span class="todo-text">{todo.text}</span>
            <span class="muted">{todo.folder_title}</span>
          </li>
        </ul>
      </section>

      <section class="mt-8" aria-labelledby="due-now-title">
        <h2 id="due-now-title" class="section-title">
          {t("À faire maintenant")} <span class="count">{length(@due_now)}</span>
        </h2>
        <p :if={@due_now == []} class="muted mt-2">{t("Rien ici.")}</p>
        <ul id="due-now" class="mt-3 space-y-2">
          <li :for={todo <- @due_now} class="todo-card" data-todo={todo.id}>
            <span class="todo-text">{todo.text}</span>
            <span class="todo-meta">
              <span :if={todo.due_label != ""} class="pill">{todo.due_label}</span>
              <span class="muted">{todo.folder_title}</span>
            </span>
            <CockpitWeb.TodosLive.todo_actions todo={todo} moves={@moves} edit={false} />
          </li>
        </ul>
      </section>

      <section class="mt-8" aria-labelledby="week-title">
        <h2 id="week-title" class="section-title">
          {t("Les 7 prochains jours")}
          <.link navigate={~p"/week"} class="folder-link text-sm">{t("Planner")}</.link>
        </h2>
        <ul id="week" class="week-strip mt-3">
          <li :for={day <- @week} class={["day-chip", "level-" <> day.level]}>
            <span class="font-semibold">{CockpitWeb.Format.short_day(day.date)}</span>
            <span>{day.figure}</span>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end
end
