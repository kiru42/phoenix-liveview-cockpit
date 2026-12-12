defmodule CockpitWeb.Plugs.TrustedProxy do
  @moduledoc "Believes `X-Forwarded-For` / `X-Forwarded-Proto` only from nginx on 127.0.0.1."
  @behaviour Plug
  import Plug.Conn

  @proxy {127, 0, 0, 1}

  @impl true
  def init(opts), do: opts

  @impl true
  def call(%{remote_ip: @proxy} = conn, _opts) do
    conn |> client_ip() |> scheme()
  end

  def call(conn, _opts), do: conn

  # nginx appends the address it saw: the last entry is the only one it vouches for.
  defp client_ip(conn) do
    with [value | _] <- get_req_header(conn, "x-forwarded-for"),
         last when is_binary(last) <- value |> String.split(",") |> List.last(),
         {:ok, ip} <- last |> String.trim() |> String.to_charlist() |> :inet.parse_address() do
      %{conn | remote_ip: ip}
    else
      _ -> conn
    end
  end

  defp scheme(conn) do
    case get_req_header(conn, "x-forwarded-proto") do
      ["https" | _] -> %{conn | scheme: :https, port: 443}
      ["http" | _] -> %{conn | scheme: :http}
      _ -> conn
    end
  end
end
