defmodule CockpitWeb.BrainViewLiveTest do
  # async: false — BRAIN_SHOW_PRIVATE is application env
  use CockpitWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  defp show_private do
    brain = Application.fetch_env!(:cockpit, :brain)
    Application.put_env(:cockpit, :brain, Keyword.put(brain, :show_private, true))
    on_exit(fn -> Application.put_env(:cockpit, :brain, brain) end)
  end

  test "the brain home shows where to start and its health", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/brain")
    refute html =~ "Passport"
    assert has_element?(view, "#start-read li", "Atomic Habits")

    assert has_element?(
             view,
             ~s(#start-sources a[href="/notes?path=resources%2Fsources%2F2026-12-01+A+talk.md"])
           )

    assert has_element?(view, "#broken li", "resources/reference/Missing.md")
    assert has_element?(view, "#tops li:first-child", "Projets")
  end

  test "the brain tree hides private parts", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/brain/tree")
    refute html =~ "areas/finance"
    refute html =~ "Passport"
    assert has_element?(view, "#tree > li:nth-child(2) > details > summary", "Domaines")
  end

  test "the brain search filters by scope", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/brain/search?q=habits&scope=books")
    assert has_element?(view, "#hits li", "Atomic Habits")
    assert view |> element("#hits") |> render() |> String.split("<li") |> length() == 2
    assert has_element?(view, "#scopes a[aria-current=page]", "Livres (1)")

    {:ok, view, _} = live(conn, ~p"/brain/search?q=habits&scope=nope")
    assert has_element?(view, "#scopes a[aria-current=page]", "Tout")

    view |> form("#search", q: "talk") |> render_change()
    assert_patch(view, "/brain/search?q=talk&scope=all")
    assert has_element?(view, "#hits li", "A talk about été habits")
  end

  test "the brain map can hide the private", %{conn: conn} do
    show_private()
    {:ok, view, html} = live(conn, ~p"/brain/map")
    assert html =~ "areas/finance/About.md"
    assert has_element?(view, "svg#map circle")

    {:ok, _view, html} = live(conn, ~p"/brain/map?private=hide")
    refute html =~ "areas/finance/About.md"
  end
end
