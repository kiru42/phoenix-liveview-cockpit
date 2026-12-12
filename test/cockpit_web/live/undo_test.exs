defmodule CockpitWeb.UndoTest do
  # async: false — the app's brain is application env
  use CockpitWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Cockpit.BrainCopy

  alias Cockpit.Brain.{Change, Tx, Write}

  @roadmap "projects/alpha/Roadmap.md"

  setup do
    {:ok, dir: use_for_app(new())}
  end

  defp cockpit_commit(dir) do
    {:ok, commit} =
      Write.apply(brain(dir), fn tx ->
        Tx.write(tx, @roadmap, Tx.read(tx, @roadmap) <> "- [ ] x\n")
        {:ok, Change.new(@roadmap, "alpha", "add", "x")}
      end)

    commit
  end

  test "Annuler undoes a cockpit commit", %{conn: conn, dir: dir} do
    before = read(dir, @roadmap)
    commit = cockpit_commit(dir)
    {:ok, view, _} = live(conn, ~p"/")

    assert render_hook(view, "undo", %{"sha" => commit.sha}) =~ "Annulé."
    assert read(dir, @roadmap) <> "- [ ] x\n" != before
    assert read(dir, @roadmap) == before
  end

  test "Annuler refuses a commit not from the cockpit", %{conn: conn, dir: dir} do
    {:ok, view, _} = live(conn, ~p"/")

    html = render_hook(view, "undo", %{"sha" => git(dir, ~w(rev-parse HEAD))})
    assert html =~ "Ce changement ne vient pas du cockpit : rien n&#39;a été annulé."
    assert commits(dir) == "1"
  end

  test "a page reloads when the brain changes", %{conn: conn, dir: dir} do
    {:ok, view, _} = live(conn, ~p"/")
    refute render(view) =~ "Live added"

    {:ok, _} =
      Write.apply(brain(dir), fn tx ->
        Tx.write(tx, @roadmap, Tx.read(tx, @roadmap) <> "- [ ] Live added [due:: 2026-12-07]\n")
        {:ok, Change.new(@roadmap, "alpha", "add", "Live added")}
      end)

    assert render(view) =~ "Live added"
  end
end
