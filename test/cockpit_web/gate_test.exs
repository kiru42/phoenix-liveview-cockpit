defmodule CockpitWeb.GateTest do
  use CockpitWeb.ConnCase, async: false

  alias Cockpit.AccessTeam, as: Team

  setup do
    Cockpit.Access.Jwks.flush()
    %{anon: Phoenix.ConnTest.build_conn()}
  end

  test "a page without an Access token is refused", %{anon: anon} do
    conn = get(anon, ~p"/")
    assert conn.status == 403
    refute conn.resp_body =~ "todo"
  end

  test "static files need a token too", %{anon: anon} do
    assert get(anon, "/favicon.ico").status == 403
  end

  test "a forged token is refused", %{anon: anon} do
    assert get(Team.sign_in(anon, Team.token(%{}, key: Team.key(:stranger))), ~p"/").status == 403

    none = Team.raw_token(%{"alg" => "none", "kid" => "team-1"}, Team.claims(), "")
    assert get(Team.sign_in(anon, none), ~p"/").status == 403
  end

  test "a valid token opens the page", %{anon: anon} do
    assert html_response(get(Team.sign_in(anon), ~p"/folders"), 200) =~ "Domaines et projets"
  end

  test "healthz answers GET and HEAD without a token, and nothing else", %{anon: anon} do
    conn = get(anon, "/healthz")
    assert %{"status" => "ok", "version" => _} = json_response(conn, 200)
    assert head(anon, "/healthz").status == 200
    assert post(anon, "/healthz").status == 403
    assert get(anon, "/healthz/x").status == 403
  end

  test "unknown hosts get a 400, even on healthz", %{anon: anon} do
    assert get(%{anon | host: "evil.example"}, "/healthz").status == 400
    assert get(%{Team.sign_in(anon) | host: "evil.example"}, ~p"/").status == 400
    assert get(%{anon | host: "localhost"}, "/healthz").status == 200
    assert get(%{anon | host: "127.0.0.1"}, "/healthz").status == 200
  end

  test "every response carries a strict CSP and the security headers", %{anon: anon} do
    for conn <- [get(Team.sign_in(anon), ~p"/"), get(anon, "/healthz"), get(anon, ~p"/")] do
      [csp] = get_resp_header(conn, "content-security-policy")
      assert csp =~ "default-src 'self'"
      assert csp =~ "script-src 'self'"
      assert csp =~ "frame-ancestors 'none'"
      assert csp =~ "object-src 'none'"
      refute csp =~ "unsafe-inline"
      refute csp =~ "unsafe-eval"
      assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]
      assert get_resp_header(conn, "x-frame-options") == ["DENY"]
      assert get_resp_header(conn, "referrer-policy") == ["same-origin"]
      assert [_] = get_resp_header(conn, "permissions-policy")
      assert [_] = get_resp_header(conn, "strict-transport-security")
    end
  end

  test "pages hold no inline script nor inline style", %{anon: anon} do
    html = html_response(get(Team.sign_in(anon), ~p"/"), 200)
    for [tag] <- Regex.scan(~r/<script\b[^>]*>/, html), do: assert(tag =~ ~s(src=))
    refute html =~ ~r/<style\b/
    refute html =~ ~r/\sstyle="/
    refute html =~ ~r/\son[a-z]+="/
  end

  test "X-Forwarded-* is trusted from 127.0.0.1 only", %{anon: anon} do
    from_proxy =
      %{anon | remote_ip: {127, 0, 0, 1}}
      |> put_req_header("x-forwarded-for", "1.2.3.4, 203.0.113.9")
      |> put_req_header("x-forwarded-proto", "https")
      |> get("/healthz")

    assert from_proxy.remote_ip == {203, 0, 113, 9}
    assert from_proxy.scheme == :https

    from_elsewhere =
      %{anon | remote_ip: {10, 0, 0, 7}}
      |> put_req_header("x-forwarded-for", "203.0.113.9")
      |> put_req_header("x-forwarded-proto", "https")
      |> get("/healthz")

    assert from_elsewhere.remote_ip == {10, 0, 0, 7}
    assert from_elsewhere.scheme == :http
  end

  describe "the LiveView websocket" do
    defp upgrade(conn, origin) do
      conn
      |> put_req_header("origin", origin)
      |> put_req_header("connection", "Upgrade")
      |> put_req_header("upgrade", "websocket")
      |> put_req_header("sec-websocket-version", "13")
      |> put_req_header("sec-websocket-key", Base.encode64("the sample nonce"))
      |> get("/live/websocket?vsn=2.0.0")
    end

    test "is refused without an Access token", %{anon: anon} do
      assert upgrade(anon, "https://cockpit-phoenix.example.com").status == 403
    end

    test "is refused with a forged token", %{anon: anon} do
      forged = Team.sign_in(anon, Team.token(%{}, key: Team.key(:stranger)))
      assert upgrade(forged, "https://cockpit-phoenix.example.com").status == 403
    end

    test "is refused from another origin even with a token", %{anon: anon} do
      assert upgrade(Team.sign_in(anon), "https://evil.example").status == 403
    end

    test "reaches the LiveView socket with a token and the app's origin", %{anon: anon} do
      conn = upgrade(Team.sign_in(anon), "https://cockpit-phoenix.example.com")
      assert conn.halted

      # past the gate and check_origin, into WebSockAdapter's upgrade validation, which a test conn cannot pass
      # (no Host request header in Plug.Test): the real upgrade is checked against the running service
      assert conn.status == 400
      assert conn.resp_body =~ "'host' header is absent"
    end

    test "has no long-poll fallback", %{anon: anon} do
      assert get(Team.sign_in(anon), "/live/longpoll").status == 404
    end
  end

  test "a LiveView never mounts without the Access email in its session" do
    socket = %Phoenix.LiveView.Socket{}
    assert {:halt, _} = CockpitWeb.AccessHook.on_mount(:default, %{}, %{}, socket)

    assert {:cont, socket} =
             CockpitWeb.AccessHook.on_mount(
               :default,
               %{},
               %{"access_email" => "owner@example.com"},
               socket
             )

    assert socket.assigns.access_email == "owner@example.com"
  end
end
