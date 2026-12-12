defmodule CockpitWeb.BookmarksLiveTest do
  # async: false — the app's brain is application env
  use CockpitWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Cockpit.BrainCopy

  test "Favoris show pinned first, then folders", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/bookmarks")
    refute html =~ "Une note en prose"
    assert has_element?(view, "#pinned li:first-child", "Pinned tool")
    assert has_element?(view, "#group-0 h2", "0 INBOX")
    assert has_element?(view, "#group-0 li:first-child", "Example news")
    assert has_element?(view, "#group-2 h2", "3 RESOURCES / Tech")
    assert has_element?(view, "#group-2 li:first-child", "go.example.dev")
  end

  test "a favori is added to the inbox then moved keeping its fields, with Annuler", %{conn: conn} do
    dir = use_for_app(new())
    file = "resources/bookmarks/Bookmarks.md"
    {:ok, view, _} = live(conn, ~p"/bookmarks")

    html =
      view
      |> form("#add-bookmark", bookmark: %{url: "new.example.com/page", title: "New page"})
      |> render_submit()

    assert html =~ "Favoris mis à jour : New page"
    assert has_element?(view, ~s{#group-0 li:nth-child(2) a[href="https://new.example.com/page"]})

    render_click(view, "bookmark", %{
      "action" => "move",
      "n" => "2",
      "item" => "https://go.example.dev",
      "folder" => "0 INBOX"
    })

    assert read(dir, file) =~
             "## 0 INBOX\n\n- [Example news](https://news.example.com)\n- [New page](https://new.example.com/page)\n- [Go docs](https://go.example.dev) [goal:: W-1] [project:: projects/alpha] [problem:: 2]\n\n## 3 RESOURCES"

    view |> element("#undo") |> render_click()
    assert has_element?(view, "#group-2 li:first-child", "Go docs")

    html =
      render_click(view, "bookmark", %{
        "action" => "move",
        "n" => "0",
        "item" => "https://stale.example",
        "folder" => "0 INBOX"
      })

    assert html =~ "La page n&#39;était plus à jour : recharge et réessaie."
  end
end
