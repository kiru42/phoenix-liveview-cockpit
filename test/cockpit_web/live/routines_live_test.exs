defmodule CockpitWeb.RoutinesLiveTest do
  # async: false — the app's brain and clock are application env
  use CockpitWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Cockpit.BrainCopy

  setup do
    Application.put_env(:cockpit, :now, ~U[2026-12-07 09:00:00Z])
    on_exit(fn -> Application.delete_env(:cockpit, :now) end)
  end

  test "the routines page groups today's routines by part of the day", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/routines")

    refute html =~ "Family dinner"
    assert has_element?(view, "#part-morning h2", "Matin")
    assert has_element?(view, "#part-morning li", "Stretch")
    assert has_element?(view, "#part-afternoon h2", "Après-midi")
    assert has_element?(view, "#part-evening h2", "Soir")
    assert html =~ "N&#39;importe quand"
    assert has_element?(view, "#part-anytime li", "Daily standup")
    assert has_element?(view, "#later li", "Weekly review")
    assert has_element?(view, "#later li", "le mercredi")
  end

  test "validating a routine writes the routine log, then it can be taken back", %{conn: conn} do
    dir = use_for_app(new())
    {:ok, view, _} = live(conn, ~p"/routines")

    html =
      view
      |> element(~s(#part-anytime button[phx-value-done=true][phx-value-id^="projects/alpha"]))
      |> render_click()

    assert html =~ "Validée : Daily standup"
    assert read(dir, "projects/alpha/Routine Log.md") =~ "- 2026-12-07 · Daily standup\n"
    assert has_element?(view, "#part-anytime li.is-done", "Daily standup")

    html =
      view
      |> element(~s(#part-anytime button[phx-value-done=false][phx-value-id^="projects/alpha"]))
      |> render_click()

    assert html =~ "Plus validée aujourd&#39;hui : Daily standup"
    refute read(dir, "projects/alpha/Routine Log.md") =~ "- 2026-12-07 · Daily standup\n"
  end
end
