defmodule CockpitWeb.ReviewLiveTest do
  # async: false — the clock and the app's brain are application env
  use CockpitWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Cockpit.BrainCopy

  setup do
    Application.put_env(:cockpit, :now, ~U[2026-12-07 09:00:00Z])
    on_exit(fn -> Application.delete_env(:cockpit, :now) end)
    {:ok, dir: use_for_app(new())}
  end

  # Appends text to a brain file and commits it on the given day.
  defp commit_at(dir, file, text, day) do
    File.write!(Path.join(dir, file), read(dir, file) <> text)
    env = [{"GIT_AUTHOR_DATE", day <> "T10:00:00Z"}, {"GIT_COMMITTER_DATE", day <> "T10:00:00Z"}]
    {_, 0} = System.cmd("git", ["-C", dir, "add", "--", file], env: env)

    {_, 0} =
      System.cmd(
        "git",
        ~w(-C #{dir} -c user.name=T -c user.email=t@example.com commit -q -m hand),
        env: env
      )
  end

  test "Échanger ticks the reward and logs the points in one commit, with Annuler", %{
    conn: conn,
    dir: dir
  } do
    {jeux, log} = {"resources/lists/Jeux.md", "resources/lists/Points Log.md"}
    {:ok, view, _} = live(conn, ~p"/rewards")
    redeem = &render_click(view, "redeem", %{"file" => jeux, "n" => &1, "item" => &2})

    assert redeem.("1", "Mario (58€)") =~ "Pas assez de points pour cet échange."
    assert redeem.("0", "Switch 2 (492€)") =~ "Cette demande n&#39;est pas valide."

    commit_at(dir, log, "- 2026-12-02 · +300 · Bonus · Test\n", "2026-12-02")
    before = commits(dir)
    html = redeem.("1", "Mario (58€)")
    assert html =~ "Échangé : Mario (58€) (-232 pts)"
    assert has_element?(view, "#balance", "53")
    assert read(dir, jeux) =~ "- [x] Mario (58€) [done:: 2026-12-07]\n"
    assert String.ends_with?(read(dir, log), "- 2026-12-07 · -232 · Loisirs · Mario (58€)\n")
    refute commits(dir) == before
    head = git(dir, ~w(rev-parse HEAD))

    assert git(dir, ["show", "--name-only", "--format=", head]) |> String.split("\n") |> length() ==
             2

    view |> element("#undo") |> render_click()
    assert has_element?(view, "#balance", "285")
  end

  test "Revue lists old todos and brain lines to fix", %{conn: conn, dir: dir} do
    file = "projects/alpha/Roadmap.md"

    commit_at(
      dir,
      file,
      "- [ ] Old idea [est:: 10m]\n- [ ] Old but kept [kept:: 2026-12-01]\n",
      "2026-10-01"
    )

    commit_at(
      dir,
      file,
      "- [ ] Bad slot [slot:: whenever]\n- [ ] Bad when [every:: day] [when:: lunchtime]\n- [ ] Unknown goal [goal:: Z-9]\n",
      "2026-12-06"
    )

    {:ok, view, _} = live(conn, ~p"/review")
    assert has_element?(view, "#triage-title .count", "1")
    assert has_element?(view, "#triage li:first-child", "Old idea")
    assert has_element?(view, "#triage li:first-child", "67 jours")
    assert has_element?(view, "#issues li:nth-child(1)", "Bad slot")

    assert has_element?(
             view,
             "#issues li:nth-child(1)",
             "moment de la journée illisible : whenever"
           )

    assert has_element?(view, "#issues li:nth-child(2)", "Bad when")

    assert has_element?(
             view,
             "#issues li:nth-child(2)",
             "moment de la journée illisible : lunchtime"
           )

    assert has_element?(view, "#issues li:nth-child(3)", "objectif inconnu : Z-9")
    assert has_element?(view, "#issues li:nth-child(3)", "Projet Alpha")

    view |> element("#triage li:first-child button[phx-click=tick]") |> render_click()
    assert read(dir, file) =~ "- [x] Old idea [est:: 10m] [done:: 2026-12-07]"
  end
end
