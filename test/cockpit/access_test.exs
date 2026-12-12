defmodule Cockpit.AccessTest do
  # async: false — shares the JWKS cache and the fetch counter
  use ExUnit.Case, async: false

  alias Cockpit.Access
  alias Cockpit.Access.Jwks
  alias Cockpit.AccessTeam, as: Team

  setup do
    Jwks.flush()
    :ok
  end

  test "a token signed by the team for the app and an allowed email passes" do
    assert Access.verify(Team.token()) == {:ok, "owner@example.com"}
  end

  test "the email allowlist is case-insensitive and anyone else is refused" do
    assert {:ok, _} = Access.verify(Team.token(%{"email" => "Owner@Example.com"}))
    assert Access.verify(Team.token(%{"email" => "eve@example.com"})) == {:error, :email}
    assert Access.verify(Team.token(%{"email" => nil})) == {:error, :email}
  end

  test "aud and iss must be the app's" do
    assert Access.verify(Team.token(%{"aud" => ["other-app"]})) == {:error, :aud}
    assert {:ok, _} = Access.verify(Team.token(%{"aud" => Team.aud()}))

    assert Access.verify(Team.token(%{"iss" => "https://evil.cloudflareaccess.com"})) ==
             {:error, :iss}
  end

  test "exp and nbf are checked with a 30 s leeway" do
    now = System.os_time(:second)
    assert Access.verify(Team.token(%{"exp" => now - 60})) == {:error, :expired}
    assert {:ok, _} = Access.verify(Team.token(%{"exp" => now - 10}))
    assert Access.verify(Team.token(%{"nbf" => now + 120})) == {:error, :not_yet_valid}
    assert {:ok, _} = Access.verify(Team.token(%{"nbf" => now + 10}))
    assert Access.verify(Team.token(%{"exp" => nil})) == {:error, :expired}
  end

  test "alg none and HS256 are refused, whatever the signature" do
    claims = Team.claims()
    none = Team.raw_token(%{"alg" => "none", "kid" => "team-1"}, claims, "")
    assert Access.verify(none) == {:error, :alg}

    # classic RS256/HS256 confusion: HMAC keyed with the public key
    {:RSAPrivateKey, _, n, e, _, _, _, _, _, _, _} = Team.key(:team)

    public_pem =
      :public_key.pem_encode([:public_key.pem_entry_encode(:RSAPublicKey, {:RSAPublicKey, n, e})])

    header = %{"alg" => "HS256", "kid" => "team-1"}
    input = Team.b64(Jason.encode!(header)) <> "." <> Team.b64(Jason.encode!(claims))
    hs = input <> "." <> Team.b64(:crypto.mac(:hmac, :sha256, public_pem, input))
    assert Access.verify(hs) == {:error, :alg}
  end

  test "a forged or tampered token is refused" do
    assert Access.verify(Team.token(%{}, key: Team.key(:stranger))) == {:error, :signature}

    [h, _p, s] = String.split(Team.token(), ".")

    tampered =
      h <>
        "." <>
        Team.b64(Jason.encode!(Team.claims(%{"email" => "owner@example.com", "sub" => "x"}))) <>
        "." <> s

    assert Access.verify(tampered) == {:error, :signature}

    for junk <- ["", "abc", "a.b.c", "a.b", nil] do
      assert {:error, _} = Access.verify(junk)
    end
  end

  test "an unknown kid refetches the team certs, at most once per 30 s" do
    before = Team.fetches()

    assert Access.verify(Team.token(%{}, kid: "rotated", key: Team.key(:stranger))) ==
             {:error, :unknown_key}

    assert Access.verify(Team.token(%{}, kid: "rotated", key: Team.key(:stranger))) ==
             {:error, :unknown_key}

    assert Team.fetches() - before == 1

    # a rotated key published by the team is picked up after the throttle window
    Application.put_env(:cockpit, :test_extra_jwks, [Team.jwk(Team.key(:stranger), "rotated")])
    on_exit(fn -> Application.delete_env(:cockpit, :test_extra_jwks) end)
    Jwks.expire_throttle()
    assert {:ok, _} = Access.verify(Team.token(%{}, kid: "rotated", key: Team.key(:stranger)))
    assert Team.fetches() - before == 2
    # the known kid is served from the cache
    assert {:ok, _} = Access.verify(Team.token())
    assert Team.fetches() - before == 2
  end
end
