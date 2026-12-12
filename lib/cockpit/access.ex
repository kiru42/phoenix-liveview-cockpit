defmodule Cockpit.Access do
  @moduledoc """
  Checks a Cloudflare Access token (`Cf-Access-Jwt-Assertion`): RS256 only, signed by a key of the team's certs
  (JWKS), for this app (`aud`), from this team (`iss`), in date (`exp`/`nbf` with a 30 s leeway), for an allowed
  email. Verified with `:public_key` directly: the algorithm is fixed here, never taken from the token.
  """

  alias Cockpit.Access.{Config, Jwks}

  @leeway 30

  @type reason ::
          :malformed
          | :alg
          | :unknown_key
          | :signature
          | :aud
          | :iss
          | :expired
          | :not_yet_valid
          | :email

  @doc "Verifies `token` against the configured team; `{:ok, email}` or `{:error, reason}`."
  @spec verify(term()) :: {:ok, String.t()} | {:error, reason()}
  def verify(token), do: verify(token, Config.current(), &Jwks.key/1, System.os_time(:second))

  def verify(token, %Config{} = config, key_for, now) when is_binary(token) do
    with [h, p, s] <- String.split(token, "."),
         {:ok, header} <- decode_json(h),
         {:ok, claims} <- decode_json(p),
         {:ok, signature} <- decode(s),
         :ok <- check_alg(header),
         {:ok, key} <- find_key(header, key_for),
         :ok <- check_signature(h <> "." <> p, signature, key) do
      check_claims(claims, config, now)
    else
      {:error, reason} -> {:error, reason}
      _ -> {:error, :malformed}
    end
  end

  def verify(_token, _config, _key_for, _now), do: {:error, :malformed}

  defp decode(part), do: Base.url_decode64(part, padding: false)

  defp decode_json(part) do
    with {:ok, json} <- decode(part),
         {:ok, %{} = map} <- Jason.decode(json) do
      {:ok, map}
    else
      _ -> {:error, :malformed}
    end
  end

  defp check_alg(%{"alg" => "RS256"}), do: :ok
  defp check_alg(_), do: {:error, :alg}

  defp find_key(%{"kid" => kid}, key_for) when is_binary(kid) do
    case key_for.(kid) do
      {:ok, key} -> {:ok, key}
      _ -> {:error, :unknown_key}
    end
  end

  defp find_key(_, _), do: {:error, :unknown_key}

  defp check_signature(input, signature, key) do
    if :public_key.verify(input, :sha256, signature, key), do: :ok, else: {:error, :signature}
  rescue
    _ -> {:error, :signature}
  end

  defp check_claims(claims, config, now) do
    cond do
      config.aud not in List.wrap(claims["aud"]) -> {:error, :aud}
      claims["iss"] != config.team_domain -> {:error, :iss}
      not (is_integer(claims["exp"]) and now <= claims["exp"] + @leeway) -> {:error, :expired}
      is_integer(claims["nbf"]) and claims["nbf"] > now + @leeway -> {:error, :not_yet_valid}
      not allowed_email?(claims["email"], config) -> {:error, :email}
      true -> {:ok, String.downcase(claims["email"])}
    end
  end

  defp allowed_email?(email, config) when is_binary(email),
    do: String.downcase(email) in config.allowed_emails

  defp allowed_email?(_, _), do: false

  @doc "An RSA public key from a JWK (`kty: RSA`), or nil."
  def public_key(%{"kty" => "RSA", "n" => n, "e" => e}) do
    with {:ok, n} <- decode(n), {:ok, e} <- decode(e) do
      {:RSAPublicKey, :binary.decode_unsigned(n), :binary.decode_unsigned(e)}
    else
      _ -> nil
    end
  end

  def public_key(_), do: nil
end
