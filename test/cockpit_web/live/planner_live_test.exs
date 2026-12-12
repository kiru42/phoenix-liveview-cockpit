defmodule CockpitWeb.PlannerLiveTest do
  # async: false — the app's brain and clock are application env
  use CockpitWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Cockpit.BrainCopy

  setup do
    Application.put_env(:cockpit, :now, ~U[2026-12-07 09:00:00Z])
    on_exit(fn -> Application.delete_env(:cockpit, :now) end)
  end

  test "today shows the load, the next task and seven days", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/today")

    assert has_element?(
             view,
             "#load",
             "1h prévues · 30 min en retard · 6h libres · reste 4h30"
           )

    assert has_element?(view, "#load.level-ok")
    assert has_element?(view, "#next", "Write the overdue report")
    assert has_element?(view, "#next", "en retard")
    assert has_element?(view, "#week li:nth-child(2)", "mar. 8")
    assert has_element?(view, "#week li:nth-child(2)", "/ 30m")
    assert has_element?(view, "#due-now li:nth-child(1)", "Write the overdue report")
    assert has_element?(view, "#due-now li:nth-child(2)", "Call the bank today")
  end

  test "the planner zooms day, three days, week and month", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/week")
    assert has_element?(view, "#zoom a[aria-current=page]", "Semaine")
    assert has_element?(view, "#days > li:nth-child(1)[data-day=\"2026-12-07\"]")
    assert has_element?(view, "#days > li:nth-child(7)[data-day=\"2026-12-13\"]")
    refute has_element?(view, "#days > li:nth-child(8)")

    {:ok, view, _} = live(conn, ~p"/week?zoom=day&start=2026-12-08")
    assert has_element?(view, "#days > li[data-day=\"2026-12-08\"]")
    refute has_element?(view, "#days > li:nth-child(2)")

    {:ok, view, _} = live(conn, ~p"/week?zoom=3days")
    assert has_element?(view, "#days > li:nth-child(3)")
    refute has_element?(view, "#days > li:nth-child(4)")
    assert has_element?(view, ~s(a#next-page[href="/week?start=2026-12-10&zoom=3days"]))
    assert has_element?(view, ~s(a#prev-page[href="/week?start=2026-12-04&zoom=3days"]))

    {:ok, view, _} = live(conn, ~p"/week?zoom=month")
    assert has_element?(view, "#days > li:nth-child(1)[data-day=\"2026-12-01\"]")
    assert has_element?(view, "#days > li:nth-child(31)[data-day=\"2026-12-31\"]")
    assert has_element?(view, "#days.lead-1")

    {:ok, view, _} = live(conn, ~p"/week?zoom=year")
    assert has_element?(view, "#zoom a[aria-current=page]", "Semaine")
  end

  test "an overloaded day is red", %{conn: conn} do
    # Tuesday has 30 min free; the 2h beta moved there runs past it
    dir = use_for_app(new())
    brain = brain(dir)
    todo = Enum.find(Cockpit.Brain.todos(brain), &(&1.text == "Ship the beta"))

    {:ok, _} =
      Cockpit.Brain.TodoWrite.postpone(
        brain,
        %{id: todo.id, hash: todo.hash},
        "2026-12-08",
        ~D[2026-12-07]
      )

    {:ok, view, _} = live(conn, ~p"/week?zoom=day&start=2026-12-08")
    assert has_element?(view, "#days > li.level-over")

    assert has_element?(
             view,
             "#days > li",
             "2h10 prévues · 30 min libres · dépasse de 1h40 — au-delà du temps libre"
           )
  end
end
