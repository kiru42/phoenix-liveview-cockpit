defmodule CockpitWeb.BrainLiveTest do
  # async: false — the clock and BRAIN_SHOW_PRIVATE are application env
  use CockpitWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  setup do
    Application.put_env(:cockpit, :now, ~U[2026-12-07 09:00:00Z])
    on_exit(fn -> Application.delete_env(:cockpit, :now) end)
  end

  defp show_private do
    brain = Application.fetch_env!(:cockpit, :brain)
    Application.put_env(:cockpit, :brain, Keyword.put(brain, :show_private, true))
    on_exit(fn -> Application.put_env(:cockpit, :brain, brain) end)
  end

  test "the home page lists dated todos by group", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/")

    refute html =~ "secret"
    assert has_element?(view, "#overdue li", "Month deadline")
    assert has_element?(view, "#overdue li", "Write the overdue report")
    assert has_element?(view, "#overdue li", "1 déc.")
    assert has_element?(view, "#overdue li", "Projet Alpha")
    assert has_element?(view, "#today li", "Book the doctor")
    assert has_element?(view, "#today li", "5 min")
    assert has_element?(view, "#today li", "Call the bank today")
    assert has_element?(view, "#upcoming li", "Ship the beta")
    assert has_element?(view, "#upcoming li", "T1 2027")
    assert has_element?(view, "#undated", "1 todo sans échéance")
    assert html =~ "En retard"
    assert html =~ "Aujourd&#39;hui"
    assert html =~ "À venir"
    refute html =~ "[due::"
  end

  test "the home page shows private todos only when asked", %{conn: conn} do
    show_private()
    {:ok, _view, html} = live(conn, ~p"/")
    assert html =~ "Family secret todo"
  end

  test "the folders page lists areas and projects", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/folders")

    refute html =~ "Famille"
    assert has_element?(view, "#areas li:nth-child(1)", "Santé")
    assert has_element?(view, "#projects li:nth-child(1)", "Beta — a paused project")
    assert has_element?(view, "#projects li:nth-child(2)", "Projet Alpha")
    assert has_element?(view, "#projects li:nth-child(2)", "Le projet alpha, un projet de test")
    assert has_element?(view, "#projects li:nth-child(2)", "5 todos")
    assert has_element?(view, ~s(a[href="/notes?path=projects%2Falpha%2FAbout.md"]))
  end

  test "a note renders as HTML with in-app links", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/notes?path=resources/reference/Guide.md")

    assert has_element?(view, "h1", "Guide")
    assert html =~ "<strong>bold</strong>"
    refute html =~ "alert(1)"
    assert has_element?(view, ~s(article a[href="/notes?path=projects%2Falpha%2FAbout.md"]))
    assert has_element?(view, "nav[aria-label=Chemin]", "resources")
    assert has_element?(view, ~s(nav[aria-label=Chemin] a[href="/folders"]), "Brain")
  end

  test "private and unsafe notes are refused", %{conn: conn} do
    for path <- [
          "areas/family/About.md",
          "../../README.md",
          "areas/health/files/Secret%20scan.md",
          "projects/alpha/Nope.md"
        ] do
      assert_error_sent 404, fn -> get(conn, "/notes?path=" <> path) end
    end

    assert_error_sent 400, fn -> get(conn, "/notes") end
  end
end
