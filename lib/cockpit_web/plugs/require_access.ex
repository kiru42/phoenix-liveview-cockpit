defmodule CockpitWeb.Plugs.RequireAccess do
  @moduledoc """
  Every request needs a valid Cloudflare Access token in `Cf-Access-Jwt-Assertion` (fails closed: 403). The verified
  email goes to `conn.assigns.access_email`. Dev bypass only as validated at boot (dev, 127.0.0.1).
  """
  @behaviour Plug
  import Plug.Conn
  require Logger

  alias Cockpit.Access

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    if Access.Config.current().dev_bypass do
      assign(conn, :access_email, "dev@localhost")
    else
      case Access.verify(token(conn)) do
        {:ok, email} ->
          assign(conn, :access_email, email)

        {:error, reason} ->
          Logger.warning("access: refused #{conn.method} #{conn.request_path} (#{reason})")
          conn |> put_resp_content_type("text/plain") |> send_resp(403, "Forbidden") |> halt()
      end
    end
  end

  defp token(conn) do
    case get_req_header(conn, "cf-access-jwt-assertion") do
      [token | _] -> token
      [] -> nil
    end
  end
end
