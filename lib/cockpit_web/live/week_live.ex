defmodule CockpitWeb.WeekLive do
  @moduledoc "The planner: the load and the content of each day, zoomed on a day, 3 days, a week or a month."
  use CockpitWeb, :live_view

  alias Cockpit.{Brain, Clock}
  alias Cockpit.Brain.{Line, Load, Todos}

  @zooms [{"day", "Jour"}, {"3days", "3 jours"}, {"week", "Semaine"}, {"month", "Mois"}]

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, page_title: "Semaine", nav: :week, zooms: @zooms)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply, socket |> assign(params: params) |> load()}
  end

  @doc "Reads the planner (again on every brain change)."
  def load(socket) do
    params = socket.assigns.params
    today = Clock.today()
    start = Line.valid_day(params["start"]) || today

    {zoom, first, n, prev, next} =
      case params["zoom"] do
        "day" ->
          {"day", start, 1, Date.add(start, -1), Date.add(start, 1)}

        "3days" ->
          {"3days", start, 3, Date.add(start, -3), Date.add(start, 3)}

        "month" ->
          first = Date.beginning_of_month(start)

          {"month", first, Date.days_in_month(first), Date.shift(first, month: -1),
           Date.shift(first, month: 1)}

        _ ->
          first = Date.add(start, -(Date.day_of_week(start) - 1))
          {"week", first, 7, Date.add(first, -7), Date.add(first, 7)}
      end

    planner = Load.planner(Brain.configured(), today, Cockpit.Calendar.busy())

    days =
      for i <- 0..(n - 1) do
        load = Load.day(planner, Date.add(first, i))
        %{load | items: Enum.map(load.items, &%{&1 | due_label: Todos.due_label(&1.due, today)})}
      end

    assign(socket,
      today: today,
      zoom: zoom,
      first: first,
      prev: page(prev, zoom),
      next: page(next, zoom),
      lead: Date.day_of_week(first) - 1,
      days: days
    )
  end

  defp page(day, zoom), do: "/week?" <> URI.encode_query(start: Date.to_iso8601(day), zoom: zoom)

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <p class="eyebrow">{CockpitWeb.Format.long_date(@today)}</p>
      <h1 class="page-title">{t("Planner")}</h1>

      <nav id="zoom" aria-label="Zoom" class="zoom mt-4">
        <.link
          :for={{key, label} <- @zooms}
          patch={"/week?" <> URI.encode_query(start: Date.to_iso8601(@first), zoom: key)}
          aria-current={@zoom == key && "page"}
        >
          {t(label)}
        </.link>
      </nav>
      <div class="pager mt-3">
        <.link id="prev-page" patch={@prev} class="btn">{t("← Avant")}</.link>
        <span class="font-semibold">
          {if @zoom == "month",
            do: CockpitWeb.Format.month(@first),
            else: CockpitWeb.Format.long_date(@first)}
        </span>
        <.link id="next-page" patch={@next} class="btn">{t("Après →")}</.link>
      </div>

      <ol id="days" class={["days mt-4", "zoom-" <> @zoom, @zoom == "month" && "lead-#{@lead}"]}>
        <li
          :for={day <- @days}
          data-day={day.day}
          class={["day-card", "level-" <> day.level, day.date == @today && "is-today"]}
        >
          <h2 class="font-semibold">{CockpitWeb.Format.short_day(day.date)}</h2>
          <p class="load-figure">{day.figure}</p>
          <p :if={@zoom != "month"} class="text-sm">{day.phrase}</p>
          <ul :if={@zoom != "month"} class="mt-2 space-y-1 text-sm">
            <li :for={todo <- day.items}>
              • {todo.text} <span class="muted">{todo.folder_title}</span>
            </li>
            <li :for={r <- day.routine_items} class="muted">↻ {r.name}</li>
          </ul>
        </li>
      </ol>
    </Layouts.app>
    """
  end
end
