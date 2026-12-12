defmodule CockpitWeb.TodoWritesTest do
  # async: false — the app's brain and clock are application env
  use CockpitWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Cockpit.BrainCopy

  @alpha "projects/alpha/Roadmap.md"

  setup do
    Application.put_env(:cockpit, :now, ~U[2026-12-07 09:00:00Z])
    on_exit(fn -> Application.delete_env(:cockpit, :now) end)
    {:ok, dir: use_for_app(new())}
  end

  defp todo_id(dir, text) do
    {line, index} =
      dir
      |> read(@alpha)
      |> String.split("\n")
      |> Enum.with_index()
      |> Enum.find(fn {line, _} -> String.starts_with?(line, "- [ ] #{text} ") end)

    {"#{@alpha}##{index}", Cockpit.Brain.Line.hash(line)}
  end

  defp card(dir, text) do
    {id, _} = todo_id(dir, text)
    "[data-todo=\"#{id}\"]"
  end

  test "ticking a todo writes it done, offers Annuler, which undoes it", %{conn: conn, dir: dir} do
    {:ok, view, _} = live(conn, ~p"/")
    sel = card(dir, "Call the bank today")

    html = view |> element(sel <> " button[phx-click=tick]") |> render_click()
    assert html =~ "Fait : Call the bank today"

    assert read(dir, @alpha) =~
             "- [x] Call the bank today [due:: 2026-12-07] [est:: 15m] [done:: 2026-12-07]"

    refute has_element?(view, "#today li", "Call the bank today")
    assert has_element?(view, "#undo")

    view |> element("#undo") |> render_click()
    assert has_element?(view, "#today li", "Call the bank today")
    assert read(dir, @alpha) =~ "- [ ] Call the bank today [due:: 2026-12-07] [est:: 15m]\n"
  end

  test "creating a todo adds it to the project", %{conn: conn, dir: dir} do
    {:ok, view, html} = live(conn, ~p"/")
    assert html =~ "Nouvelle todo"

    html =
      view
      |> form("#new-todo",
        todo: %{folder: "projects/beta", text: "Send the invoice", due: "2026-12-15", est: "45m"}
      )
      |> render_submit()

    assert html =~ "Ajoutée : Send the invoice"

    assert read(dir, "projects/beta/Roadmap.md") =~
             "- [ ] Send the invoice [due:: 2026-12-15] [est:: 45m]\n"

    assert has_element?(view, "#upcoming li", "Send the invoice")
  end

  test "creating a todo refuses a bad due", %{conn: conn, dir: dir} do
    {:ok, view, _} = live(conn, ~p"/")

    html =
      view
      |> form("#new-todo", todo: %{folder: "projects/beta", text: "x", due: "bientôt"})
      |> render_submit()

    assert html =~ "Cette demande n&#39;est pas valide."
    assert commits(dir) == "1"
  end

  test "postponing moves the due", %{conn: conn, dir: dir} do
    {:ok, view, _} = live(conn, ~p"/")
    {id, hash} = todo_id(dir, "Ship the beta")

    html = render_click(view, "postpone", %{"id" => id, "hash" => hash, "day" => "2026-12-22"})
    assert html =~ "Reportée au 22 déc. : Ship the beta"
    assert read(dir, @alpha) =~ "- [ ] Ship the beta [due:: 2026-12-22] [est:: 2h]"
  end

  test "the quick moves are offered on each todo", %{conn: conn, dir: dir} do
    {:ok, view, _} = live(conn, ~p"/")
    sel = card(dir, "Ship the beta")

    assert has_element?(view, sel <> " button[phx-value-day=\"2026-12-08\"]", "Demain")
    view |> element(sel <> " button[phx-value-day=\"2026-12-14\"]") |> render_click()
    assert read(dir, @alpha) =~ "- [ ] Ship the beta [due:: 2026-12-14] [est:: 2h]"
  end

  test "editing a todo rewrites it", %{conn: conn, dir: dir} do
    {:ok, view, _} = live(conn, ~p"/")
    sel = card(dir, "Ship the beta")

    view |> element(sel <> " button[phx-click=edit]") |> render_click()

    html =
      view
      |> form("#edit-todo", edit: %{text: "Ship the beta v2", due: "2027-01", est: "3h"})
      |> render_submit()

    assert html =~ "Modifiée : Ship the beta v2"
    assert read(dir, @alpha) =~ "- [ ] Ship the beta v2 [due:: 2027-01] [est:: 3h]"
  end

  test "a stale todo is refused with a plain reason", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/")
    html = render_click(view, "tick", %{"id" => "#{@alpha}#4", "hash" => "000000000000"})
    assert html =~ "La page n&#39;était plus à jour : recharge et réessaie."
  end
end
