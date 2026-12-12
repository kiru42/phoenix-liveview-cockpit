defmodule Cockpit.Access.Jwks do
  @moduledoc """
  The team's signing keys (`<team>/cdn-cgi/access/certs`), cached. An unknown `kid` refetches the certs, at most once
  per 30 s (key rotation without letting junk tokens hammer Cloudflare). A failed fetch keeps the old keys.
  """
  use GenServer
  require Logger

  @min_refresh_ms 30_000

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc "The public key for `kid`, `{:ok, key}` or `:error`."
  def key(kid), do: GenServer.call(__MODULE__, {:key, kid}, 15_000)

  @doc false
  def flush, do: GenServer.call(__MODULE__, :flush)

  @doc false
  def expire_throttle, do: GenServer.call(__MODULE__, :expire_throttle)

  @impl true
  def init(_), do: {:ok, %{keys: %{}, fetched_at: nil}}

  @impl true
  def handle_call({:key, kid}, _from, state) do
    case state.keys do
      %{^kid => key} ->
        {:reply, {:ok, key}, state}

      _ ->
        state = if may_refresh?(state), do: refresh(state), else: state
        {:reply, Map.fetch(state.keys, kid), state}
    end
  end

  def handle_call(:flush, _from, _state), do: {:reply, :ok, %{keys: %{}, fetched_at: nil}}

  def handle_call(:expire_throttle, _from, state), do: {:reply, :ok, %{state | fetched_at: nil}}

  defp may_refresh?(%{fetched_at: nil}), do: true
  defp may_refresh?(%{fetched_at: at}), do: now() - at >= @min_refresh_ms

  defp refresh(state) do
    url = Cockpit.Access.Config.current().team_domain <> "/cdn-cgi/access/certs"
    {module, function} = Application.get_env(:cockpit, :jwks_fetcher, {__MODULE__, :fetch})

    case apply(module, function, [url]) do
      {:ok, %{"keys" => keys}} when is_list(keys) ->
        parsed =
          for %{"kid" => kid} = jwk <- keys,
              key = Cockpit.Access.public_key(jwk),
              key != nil,
              into: %{},
              do: {kid, key}

        Logger.info("access: team certs fetched (#{map_size(parsed)} keys)")
        %{keys: parsed, fetched_at: now()}

      other ->
        Logger.warning("access: team certs fetch failed: #{inspect(error_kind(other))}")
        %{state | fetched_at: now()}
    end
  end

  @doc false
  def fetch(url) do
    case Req.get(url, retry: false, receive_timeout: 5_000, connect_options: [timeout: 5_000]) do
      {:ok, %Req.Response{status: 200, body: %{} = body}} -> {:ok, body}
      {:ok, %Req.Response{status: status}} -> {:error, {:status, status}}
      {:error, error} -> {:error, error}
    end
  end

  defp error_kind({:error, {:status, status}}), do: {:status, status}
  defp error_kind({:error, %{__exception__: true} = e}), do: e.__struct__
  defp error_kind(_), do: :unexpected

  defp now, do: System.monotonic_time(:millisecond)
end
