defmodule Cockpit.AccessTeam do
  @moduledoc """
  A fake Cloudflare Access team for tests: RSA keys generated at run time (no PEM in the repo), a JWKS served by
  `fetch/1` (the configured `:jwks_fetcher`), and signed tokens.
  """

  @team "https://test-team.cloudflareaccess.com"
  @aud "test-aud-0123456789"
  @email "owner@example.com"

  def team, do: @team
  def aud, do: @aud
  def email, do: @email

  def key(name) do
    case :persistent_term.get({__MODULE__, name}, nil) do
      nil ->
        key = :public_key.generate_key({:rsa, 2048, 65_537})
        :persistent_term.put({__MODULE__, name}, key)
        key

      key ->
        key
    end
  end

  @doc "The JWKS the fake team publishes: kid team-1 only (stranger is never published)."
  def jwks do
    %{
      "keys" => [jwk(key(:team), "team-1")] ++ Application.get_env(:cockpit, :test_extra_jwks, [])
    }
  end

  def jwk(private_key, kid) do
    {:RSAPrivateKey, _, n, e, _, _, _, _, _, _, _} = private_key

    %{
      "kty" => "RSA",
      "alg" => "RS256",
      "use" => "sig",
      "kid" => kid,
      "n" => b64(:binary.encode_unsigned(n)),
      "e" => b64(:binary.encode_unsigned(e))
    }
  end

  @doc "The fetcher used by Cockpit.Access.Jwks in tests; counts calls."
  def fetch(url) do
    send_count()

    if url == @team <> "/cdn-cgi/access/certs",
      do: {:ok, jwks()},
      else: {:error, :unexpected_url}
  end

  defp send_count do
    :counters.add(counter(), 1, 1)
  end

  def fetches, do: :counters.get(counter(), 1)

  defp counter do
    case :persistent_term.get({__MODULE__, :counter}, nil) do
      nil ->
        ref = :counters.new(1, [])
        :persistent_term.put({__MODULE__, :counter}, ref)
        ref

      ref ->
        ref
    end
  end

  def claims(overrides \\ %{}) do
    now = System.os_time(:second)

    Map.merge(
      %{
        "aud" => [@aud],
        "iss" => @team,
        "email" => @email,
        "exp" => now + 600,
        "iat" => now,
        "nbf" => now - 5,
        "sub" => "user-1",
        "type" => "app"
      },
      overrides
    )
  end

  @doc "A token signed RS256 by the team key (opts: :key, :kid, :header)."
  def token(overrides \\ %{}, opts \\ []) do
    key = Keyword.get(opts, :key, key(:team))

    header =
      Map.merge(
        %{"alg" => "RS256", "typ" => "JWT", "kid" => Keyword.get(opts, :kid, "team-1")},
        Keyword.get(opts, :header, %{})
      )

    input = b64(Jason.encode!(header)) <> "." <> b64(Jason.encode!(claims(overrides)))
    input <> "." <> b64(:public_key.sign(input, :sha256, key))
  end

  @doc "An unsigned token with any header (alg none, HS256 confusion...)."
  def raw_token(header, claims, signature) do
    b64(Jason.encode!(header)) <> "." <> b64(Jason.encode!(claims)) <> "." <> b64(signature)
  end

  def sign_in(conn, token \\ token()) do
    Plug.Conn.put_req_header(conn, "cf-access-jwt-assertion", token)
  end

  def b64(data), do: Base.url_encode64(data, padding: false)
end
