defmodule CockpitWeb.PwaTest do
  # async: false — the clock and the app's brain are application env
  use CockpitWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Cockpit.BrainCopy

  test "the app can be installed with the cockpit icon", %{conn: conn} do
    manifest = conn |> get("/manifest.webmanifest") |> response(200)
    assert manifest =~ ~s("short_name": "Cockpit Phoenix")
    assert manifest =~ "/icons/icon-512.png"
    assert conn |> get("/icons/icon-192.png") |> response(200)
    sw = conn |> get("/sw.js") |> response(200)
    assert sw =~ "networkFirst"
    html = conn |> get("/today") |> html_response(200)
    assert html =~ ~s(rel="manifest")
    assert html =~ ~s(rel="apple-touch-icon")
    assert html =~ ~s(id="outbox" phx-hook="Outbox")
  end

  test "the install files are behind Access too", %{conn: _conn} do
    assert build_conn() |> get("/manifest.webmanifest") |> response(403)
  end

  test "ticks made offline are replayed in order; a changed line is refused, the others go", %{
    conn: conn
  } do
    Application.put_env(:cockpit, :now, ~U[2026-12-07 09:00:00Z])
    on_exit(fn -> Application.delete_env(:cockpit, :now) end)
    dir = use_for_app(new())
    alpha = "projects/alpha/Roadmap.md"

    ref = fn text ->
      {line, i} =
        dir
        |> read(alpha)
        |> String.split("\n")
        |> Enum.with_index()
        |> Enum.find(fn {l, _} -> String.starts_with?(l, "- [ ] #{text} ") end)

      %{"id" => "#{alpha}##{i}", "hash" => Cockpit.Brain.Line.hash(line)}
    end

    items = [
      ref.("Call the bank today"),
      %{"id" => "#{alpha}#5", "hash" => "000000000000"},
      ref.("Ship the beta")
    ]

    {:ok, view, _} = live(conn, ~p"/today")

    html = render_hook(view, "outbox-replay", %{"items" => items})
    assert html =~ "2 coche(s) enregistrée(s), 1 refusée(s)"
    assert read(dir, alpha) =~ "- [x] Call the bank today"
    assert read(dir, alpha) =~ "- [x] Ship the beta"
    assert commits(dir) == "3"
  end
end
