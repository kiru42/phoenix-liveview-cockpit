defmodule Cockpit.PushTest do
  # async: false — the SQLite sandbox is shared, push stubs and the clock are global
  use Cockpit.DataCase, async: false

  alias Cockpit.Brain.Recap
  alias Cockpit.Push
  import Cockpit.BrainFixture

  defp browser do
    {public, private} = :crypto.generate_key(:ecdh, :prime256v1)
    auth = :crypto.strong_rand_bytes(16)
    b64 = &Base.url_encode64(&1, padding: false)

    %{
      private: private,
      public: public,
      auth: auth,
      sub: %{
        "endpoint" => "https://push.example.com/abc",
        "p256dh" => b64.(public),
        "auth" => b64.(auth)
      }
    }
  end

  # RFC 8291 decryption, as a browser does it
  defp decrypt(body, browser) do
    <<salt::binary-16, _rs::32, idlen::8, rest::binary>> = body
    <<as_public::binary-size(^idlen), cipher::binary>> = rest
    hmac = &:crypto.mac(:hmac, :sha256, &1, &2)
    secret = :crypto.compute_key(:ecdh, as_public, browser.private, :prime256v1)

    ikm =
      hmac.(
        hmac.(browser.auth, secret),
        "WebPush: info" <> <<0>> <> browser.public <> as_public <> <<1>>
      )

    prk = hmac.(salt, binary_part(ikm, 0, 32))
    cek = binary_part(hmac.(prk, "Content-Encoding: aes128gcm" <> <<0, 1>>), 0, 16)
    nonce = binary_part(hmac.(prk, "Content-Encoding: nonce" <> <<0, 1>>), 0, 12)

    {ct, tag} =
      {binary_part(cipher, 0, byte_size(cipher) - 16),
       binary_part(cipher, byte_size(cipher), -16)}

    plain = :crypto.crypto_one_time_aead(:aes_128_gcm, cek, nonce, ct, "", tag, false)
    String.trim_trailing(plain, <<2>>)
  end

  test "the evening recap says what was done, what is left and asks the mood" do
    push = Recap.evening(~w(A B C D), ~w(Stretch), false)
    assert push.title == "🌙 Récap du soir"
    assert push.body == "✅ 4 faites : A, B, C +1\n🔁 Encore : Stretch\n🙂 Humeur ?"
    assert Recap.evening(~w(A), [], true).body == "✅ 1 faite : A"
    assert Recap.evening([], [], true) == nil

    assert Recap.short_name("", "Read the long book about the history of everything: chapter 2") ==
             "Read the long book about the…"
  end

  test "the recap reads the brain" do
    push = Recap.recap(brain(), ~D[2026-12-07])
    assert push.body == "🔁 Encore : Daily standup, Walk 10,000 steps, Stretch\n🙂 Humeur ?"
  end

  test "a push is encrypted for the browser and signed with this instance's VAPID key" do
    b = browser()
    {:ok, _} = Push.subscribe(b.sub)
    me = self()

    Req.Test.stub(Cockpit.Push, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(me, {:pushed, conn.request_path, Map.new(conn.req_headers), body})
      Plug.Conn.send_resp(conn, 201, "")
    end)

    assert Push.send_all(%{title: "T", body: "B", url: "/", tag: "test"}) == {1, nil}
    assert_received {:pushed, "/abc", headers, body}

    # (Req.Test's plug adapter drops `content-encoding: aes128gcm` from the request; the body is what matters)
    assert headers["ttl"] == "3600"

    assert Jason.decode!(decrypt(body, b)) == %{
             "title" => "T",
             "body" => "B",
             "url" => "/",
             "tag" => "test"
           }

    "vapid t=" <> rest = headers["authorization"]
    [token, "k=" <> key] = String.split(rest, ", ")
    assert key == Push.keys().public
    [h, c, s] = String.split(token, ".")

    assert Jason.decode!(Base.url_decode64!(c, padding: false))["aud"] ==
             "https://push.example.com"

    <<r::binary-32, ss::binary-32>> = Base.url_decode64!(s, padding: false)

    der =
      :public_key.der_encode(
        :"ECDSA-Sig-Value",
        {:"ECDSA-Sig-Value", :binary.decode_unsigned(r), :binary.decode_unsigned(ss)}
      )

    public = Base.url_decode64!(key, padding: false)
    assert :crypto.verify(:ecdsa, :sha256, h <> "." <> c, der, [public, :prime256v1])
  end

  test "the VAPID key file is kept private (0600), even when found readable" do
    file =
      Path.join(
        System.tmp_dir!(),
        "cockpit-phoenix-vapid-#{System.unique_integer([:positive])}.json"
      )

    on_exit(fn -> File.rm(file) end)
    keys = Push.keys(file)
    assert File.stat!(file).mode |> Bitwise.band(0o777) == 0o600
    File.chmod!(file, 0o640)
    assert Push.keys(file) == keys
    assert File.stat!(file).mode |> Bitwise.band(0o777) == 0o600
  end

  test "VAPID keys made by concurrent callers are the same keys" do
    file =
      Path.join(
        System.tmp_dir!(),
        "cockpit-phoenix-vapid-#{System.unique_integer([:positive])}.json"
      )

    on_exit(fn -> File.rm(file) end)

    keys =
      1..16
      |> Enum.map(fn _ -> Task.async(fn -> Push.keys(file) end) end)
      |> Task.await_many(10_000)

    assert keys |> Enum.uniq() |> length() == 1
    assert Push.keys(file) == hd(keys)
  end

  test "a gone subscription is removed" do
    {:ok, _} = Push.subscribe(browser().sub)
    Req.Test.stub(Cockpit.Push, &Plug.Conn.send_resp(&1, 410, ""))
    assert Push.send_all(%{title: "T", body: "B", url: "/", tag: "t"}) == {0, nil}
    assert Push.count() == 0
  end

  test "the scheduler sends the recap once, at 21:00 in Paris" do
    {:ok, _} = Push.subscribe(browser().sub)
    me = self()

    Req.Test.stub(Cockpit.Push, fn conn ->
      send(me, :pushed)
      Plug.Conn.send_resp(conn, 201, "")
    end)

    assert Cockpit.Jobs.run_due(~U[2026-12-07 19:59:00Z]) == []
    assert Cockpit.Jobs.run_due(~U[2026-12-07 20:00:00Z]) == [{"recap", "sent to 1"}]
    assert_received :pushed
    assert Cockpit.Jobs.run_due(~U[2026-12-07 20:30:00Z]) == []
  end

  test "busy minutes merge overlaps" do
    assert Cockpit.Calendar.busy_minutes(Cockpit.Calendar.Fixed.events(~D[2026-12-07])) == 60
  end
end
