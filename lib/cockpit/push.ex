defmodule Cockpit.Push do
  @moduledoc """
  Web Push notifications (VAPID RFC 8292, aes128gcm RFC 8291) to the subscriptions the settings page saved, with
  `:crypto` only. The VAPID keys belong to cockpit-phoenix (made on first use in its data folder, 0600), never the TS
  cockpit's. Sent through Req, so tests stub the push services (`Req.Test`, never the network). A subscription the
  push service says is gone is removed.
  """

  import Ecto.Query
  alias Cockpit.Push.Subscription
  alias Cockpit.Repo

  @curve :prime256v1

  defp settings, do: Application.get_env(:cockpit, :push, [])
  def keys_file, do: Keyword.fetch!(settings(), :keys_file)
  def subject, do: Keyword.get(settings(), :subject, "mailto:owner@example.com")

  @doc "The VAPID keys `%{public: b64url(65 bytes), private: b64url(32 bytes)}`, made (0600) on first use."
  def keys(file \\ keys_file()) do
    # requester = this process (a constant requester would exclude nobody)
    :global.trans({__MODULE__, self()}, fn ->
      with {:ok, text} <- File.read(file),
           {:ok, %{"public" => public, "private" => private}} when public != "" <-
             Jason.decode(text) do
        # the private key stays readable by the service alone, even if a copy or a deploy widened it
        File.chmod(file, 0o600)
        %{public: public, private: private}
      else
        _ ->
          {public, private} = :crypto.generate_key(:ecdh, @curve)
          keys = %{public: b64(public), private: b64(private)}
          File.mkdir_p!(Path.dirname(file))
          File.write!(file, Jason.encode!(keys))
          File.chmod!(file, 0o600)
          keys
      end
    end)
  end

  defp b64(bytes), do: Base.url_encode64(bytes, padding: false)
  defp unb64(text), do: Base.url_decode64(String.trim_trailing(text, "="), padding: false)

  @doc "The `Authorization: vapid t=…, k=…` header for an endpoint (RFC 8292), valid 12 hours."
  def vapid(keys, subject, endpoint, now \\ System.os_time(:second)) do
    {:ok, private} = unb64(keys.private)
    origin = endpoint |> String.split("/", parts: 4) |> Enum.take(3) |> Enum.join("/")
    header = b64(Jason.encode!(%{typ: "JWT", alg: "ES256"}))
    claims = b64(Jason.encode!(%{aud: origin, exp: now + 12 * 3600, sub: subject}))
    signed = header <> "." <> claims
    der = :crypto.sign(:ecdsa, :sha256, signed, [private, @curve])
    {:"ECDSA-Sig-Value", r, s} = :public_key.der_decode(:"ECDSA-Sig-Value", der)
    signature = <<r::unsigned-big-256, s::unsigned-big-256>>
    "vapid t=#{signed}.#{b64(signature)}, k=#{keys.public}"
  end

  @doc "Encrypts a payload for a browser (RFC 8291, aes128gcm, one record). `salt` and the sender keys are random."
  def encrypt(
        payload,
        ua_public,
        auth_secret,
        salt \\ :crypto.strong_rand_bytes(16),
        sender \\ nil
      ) do
    {as_public, as_private} = sender || :crypto.generate_key(:ecdh, @curve)
    secret = :crypto.compute_key(:ecdh, ua_public, as_private, @curve)
    prk_key = hmac(auth_secret, secret)

    ikm =
      hmac(prk_key, "WebPush: info" <> <<0>> <> ua_public <> as_public <> <<1>>)
      |> binary_part(0, 32)

    prk = hmac(salt, ikm)
    cek = hmac(prk, "Content-Encoding: aes128gcm" <> <<0, 1>>) |> binary_part(0, 16)
    nonce = hmac(prk, "Content-Encoding: nonce" <> <<0, 1>>) |> binary_part(0, 12)

    {cipher, tag} =
      :crypto.crypto_one_time_aead(:aes_128_gcm, cek, nonce, payload <> <<2>>, "", true)

    salt <> <<4096::unsigned-big-32, byte_size(as_public)::8>> <> as_public <> cipher <> tag
  end

  defp hmac(key, data), do: :crypto.mac(:hmac, :sha256, key, data)

  @doc "Sends one notification (`%{title, body, url, tag}`) to one subscription: `:ok | :gone | {:error, reason}`."
  def send_one(keys, %{endpoint: endpoint, p256dh: p256dh, auth: auth}, push) do
    with {:ok, ua_public} <- unb64(p256dh),
         {:ok, auth_secret} <- unb64(auth),
         65 <- byte_size(ua_public),
         16 <- byte_size(auth_secret),
         "https://" <> _ <- endpoint do
      body = encrypt(Jason.encode!(push), ua_public, auth_secret)

      request =
        Req.new(
          [
            url: endpoint,
            body: body,
            headers: [
              {"authorization", vapid(keys, subject(), endpoint)},
              {"content-encoding", "aes128gcm"},
              {"content-type", "application/octet-stream"},
              {"ttl", "3600"},
              {"topic", push.tag}
            ],
            retry: false,
            receive_timeout: 15_000
          ] ++ Application.get_env(:cockpit, :push_req_options, [])
        )

      case Req.post(request) do
        {:ok, %{status: status}} when status in [404, 410] -> :gone
        {:ok, %{status: status}} when status < 300 -> :ok
        {:ok, %{status: status}} -> {:error, "service answered #{status}"}
        {:error, _} -> {:error, "unreachable"}
      end
    else
      _ -> {:error, "bad subscription"}
    end
  end

  @doc "Sends one push to every subscription: `{sent, first_error | nil}`; gone subscriptions are removed."
  def send_all(push) do
    case Repo.all(Subscription) do
      [] ->
        {0, nil}

      subscriptions ->
        keys = keys()

        Enum.reduce(subscriptions, {0, nil}, fn sub, {sent, error} ->
          case send_one(keys, sub, push) do
            :ok ->
              {sent + 1, error}

            :gone ->
              require Logger
              Logger.info("push subscription #{sub.id} gone, removed")
              Repo.delete(sub)
              {sent, error}

            {:error, reason} ->
              {sent, error || reason}
          end
        end)
    end
  end

  def count, do: Repo.aggregate(Subscription, :count)

  @doc "Turns notifications on for a browser (replacing an older subscription of the same endpoint)."
  def subscribe(%{"endpoint" => endpoint, "p256dh" => p256dh, "auth" => auth})
      when is_binary(endpoint) and is_binary(p256dh) and is_binary(auth) do
    changeset =
      Subscription.changeset(%Subscription{}, %{endpoint: endpoint, p256dh: p256dh, auth: auth})

    if changeset.valid? do
      hash = Subscription.hash(endpoint)
      Repo.delete_all(from s in Subscription, where: s.endpoint_hash == ^hash)
      Repo.insert(changeset)
    else
      {:error, changeset}
    end
  end

  def subscribe(_), do: {:error, :invalid}

  @doc "Turns them off for a browser."
  def unsubscribe(endpoint) when is_binary(endpoint) do
    hash = Subscription.hash(endpoint)
    Repo.delete_all(from s in Subscription, where: s.endpoint_hash == ^hash)
    :ok
  end
end
