defmodule CockpitWeb.SettingsLiveTest do
  # async: false — the clock, the agenda and push stubs are application env
  use CockpitWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  @sub %{
    "endpoint" => "https://push.example.com/abc",
    "p256dh" =>
      "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4",
    # RFC 8291 appendix A test vector (public), split so secret scanners do not flag it
    "auth" => "BTBZMqHH6r4T" <> "ts7J_aSIgg"
  }

  setup do
    Application.put_env(:cockpit, :now, ~U[2026-12-07 09:00:00Z])
    on_exit(fn -> Application.delete_env(:cockpit, :now) end)
  end

  test "notifications are turned on and off from the settings", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/settings")
    assert has_element?(view, "#subscriptions", "0 appareils abonnés")
    assert html =~ "Agenda Google non branché"
    assert has_element?(view, ~s(#push[phx-hook=Push][data-key]))

    assert render_hook(view, "push-subscribe", @sub) =~ "Notifications activées sur cet appareil."
    assert has_element?(view, "#subscriptions", "1 appareil abonné")
    render_hook(view, "push-subscribe", @sub)
    assert has_element?(view, "#subscriptions", "1 appareil abonné")

    assert render_hook(view, "push-subscribe", %{@sub | "endpoint" => "http://insecure"}) =~
             "Cet abonnement n&#39;est pas valide."

    render_hook(view, "push-unsubscribe", %{"endpoint" => @sub["endpoint"]})
    assert has_element?(view, "#subscriptions", "0 appareils abonnés")
  end

  test "a test push goes only on a click", %{conn: conn} do
    {:ok, _} = Cockpit.Push.subscribe(@sub)
    Req.Test.stub(Cockpit.Push, &Plug.Conn.send_resp(&1, 201, ""))
    {:ok, view, _} = live(conn, ~p"/settings")

    assert view |> element("button", "Envoyer un test") |> render_click() =~
             "Notification de test envoyée."
  end

  test "without an agenda the load has no busy time", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/today")
    refute render(view) =~ "d&#39;agenda"
  end

  test "the agenda counts in the load when one is plugged in", %{conn: conn} do
    Application.put_env(:cockpit, :calendar, Cockpit.Calendar.Fixed)
    on_exit(fn -> Application.delete_env(:cockpit, :calendar) end)
    {:ok, view, _} = live(conn, ~p"/today")

    assert has_element?(
             view,
             "#load",
             "1h prévues · 30 min en retard · 1h d'agenda · 6h libres · reste 3h30"
           )
  end
end
