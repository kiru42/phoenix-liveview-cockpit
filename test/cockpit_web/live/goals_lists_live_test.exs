defmodule CockpitWeb.GoalsListsLiveTest do
  # async: false — the clock and the app's brain are application env
  use CockpitWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Cockpit.BrainCopy

  setup do
    Application.put_env(:cockpit, :now, ~U[2026-12-07 09:00:00Z])
    on_exit(fn -> Application.delete_env(:cockpit, :now) end)
  end

  test "Objectifs show each pillar's goals", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/goals")
    assert has_element?(view, "#pillar-0 h2", "Work")
    assert has_element?(view, "#pillar-0 #goal-W-1", "25 %")
    assert has_element?(view, "#pillar-0 #goal-W-1", "En avance sur le plan")
    assert has_element?(view, "#pillar-1 h2", "Health")
  end

  test "Récompenses show the balance, Karma and tiers", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/rewards")
    refute html =~ "Private done"
    assert has_element?(view, "#balance", "-15")
    assert has_element?(view, "#karma", "25")
    assert has_element?(view, "#rewards-0 h2", "Loisirs")
    assert has_element?(view, "#rewards-0 li:first-child", "Mario (58€)")
    assert has_element?(view, "#tiers li:first-child", "Switch 2 (492€)")
    assert has_element?(view, "#tiers li:first-child", "100 Karma")
  end

  test "a list item is added, ticked and moved, with Annuler", %{conn: conn} do
    dir = use_for_app(new())
    file = "resources/lists/Shopping.md"
    {:ok, view, _} = live(conn, ~p"/lists")

    html = view |> form("#add-1", %{"text" => "Tea"}) |> render_submit()
    assert html =~ "Liste mise à jour : Tea"

    render_click(view, "list", %{
      "action" => "toggle",
      "file" => file,
      "n" => "0",
      "item" => "Milk"
    })

    html =
      render_click(view, "list", %{
        "action" => "move",
        "file" => file,
        "n" => "3",
        "to" => "0",
        "item" => "Tea"
      })

    assert html =~ "Liste mise à jour : Tea"
    assert has_element?(view, "#list-1 li:first-child", "Tea")
    assert read(dir, file) =~ ~r/^# Shopping\n\n- \[ \] Tea\n- \[x\] Milk \[done:: 2026-12-07\]\n/

    view |> element("#undo") |> render_click()
    assert has_element?(view, "#list-1 li:nth-child(4)", "Tea")
  end
end
