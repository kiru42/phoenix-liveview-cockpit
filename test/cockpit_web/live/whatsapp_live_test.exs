defmodule CockpitWeb.WhatsAppLiveTest do
  # async: false — the connector and the ask engine are application env; the inbox is a named process
  use CockpitWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Cockpit.BrainCopy
  alias Cockpit.WhatsApp.{Fake, Inbox}

  @alice "10000000001@s.whatsapp.net"

  defp with_fake_client do
    dir = Path.join(System.tmp_dir!(), "cockpit-phoenix-wa-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(dir) end)
    old = Application.get_env(:cockpit, :whatsapp)
    Application.put_env(:cockpit, :whatsapp, client: :fake, dir: dir)

    Application.put_env(:cockpit, :ask,
      engine: {:fake, "Avec plaisir, à demain !"},
      per_hour: 20,
      cap_cents: 500
    )

    on_exit(fn ->
      Application.put_env(:cockpit, :whatsapp, old)
      Application.put_env(:cockpit, :ask, engine: nil, per_hour: 20, cap_cents: 500)
    end)

    start_supervised!({Inbox, dir: dir, client: Fake, demo: true})
    dir
  end

  test "WhatsApp is disabled and says it is not linked", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/whatsapp")
    assert has_element?(view, ~s(#status[data-state=disabled]), "Non lié")
    assert html =~ "Aucune réponse automatique"
    refute has_element?(view, "#chats")

    assert render_click(view, "send", %{"chat" => @alice, "text" => "Bonjour"}) =~
             "WhatsApp n&#39;est pas lié sur cette instance : rien n&#39;est parti."
  end

  test "the application starts the fake inbox where the connector is on (dev)" do
    old = Application.get_env(:cockpit, :whatsapp)
    Application.put_env(:cockpit, :whatsapp, client: :fake, dir: "/tmp/x")
    on_exit(fn -> Application.put_env(:cockpit, :whatsapp, old) end)
    assert Enum.any?(Cockpit.Application.children(), &match?({Inbox, _}, &1))
  end

  test "the fake client is never used in production" do
    Application.put_env(:cockpit, :env, :prod)
    old = Application.get_env(:cockpit, :whatsapp)
    Application.put_env(:cockpit, :whatsapp, client: :fake, dir: "/nonexistent")

    on_exit(fn ->
      Application.put_env(:cockpit, :env, :test)
      Application.put_env(:cockpit, :whatsapp, old)
    end)

    refute Cockpit.WhatsApp.enabled?()
    assert Cockpit.WhatsApp.children() == []
  end

  test "with the fake client: drafts, then sends only on click, never into the brain", %{
    conn: conn
  } do
    brain = use_for_app(new())
    dir = with_fake_client()

    {:ok, view, _} = live(conn, ~p"/whatsapp")
    assert has_element?(view, ~s(#status[data-state=connected]))
    assert has_element?(view, "#chats li:first-child", "Alice Exemple")

    {:ok, view, _} = live(conn, "/whatsapp?chat=" <> URI.encode_www_form(@alice))
    assert has_element?(view, ~s(#messages li[data-from-me=false]), "Salut ! On se voit demain ?")

    html = view |> element("#suggest") |> render_click()
    assert html =~ "Brouillon proposé : relis-le avant d&#39;envoyer."
    assert has_element?(view, "#draft textarea", "Avec plaisir, à demain !")
    refute has_element?(view, "#messages li:nth-child(2)")
    assert Fake.sent(Inbox.client()) == []

    view |> form("#draft", %{"text" => "Avec plaisir !"}) |> render_change()
    view |> element("button", "Garder le brouillon") |> render_click()
    assert Inbox.draft(@alice) == "Avec plaisir !"

    html = view |> form("#draft", %{"text" => "Avec plaisir !"}) |> render_submit()
    assert html =~ "Message envoyé."
    assert has_element?(view, ~s{#messages li:nth-child(2)[data-from-me=true]}, "Avec plaisir !")
    assert has_element?(view, "#draft textarea", "")
    assert [%{chat: @alice, text: "Avec plaisir !"}] = Fake.sent(Inbox.client())

    # the inbox is its own private file; the brain never sees a message
    assert File.stat!(dir).mode |> Bitwise.band(0o777) == 0o700
    assert File.stat!(Path.join(dir, "messages.db")).mode |> Bitwise.band(0o777) == 0o600
    assert commits(brain) == "1"
    {grep, _} = System.cmd("grep", ["-r", "Avec plaisir", brain])
    assert grep == ""
  end

  test "a new message shows up live", %{conn: conn} do
    with_fake_client()
    {:ok, view, _} = live(conn, "/whatsapp?chat=" <> URI.encode_www_form(@alice))

    Fake.receive_message(Inbox.client(), %{
      id: "live-1",
      chat: @alice,
      chat_name: "Alice Exemple",
      sender: @alice,
      from_me: false,
      text: "Tu es là ?",
      at: ~U[2026-12-07 10:00:00Z]
    })

    _ = Inbox.chats()
    assert render(view) =~ "Tu es là ?"
  end
end
