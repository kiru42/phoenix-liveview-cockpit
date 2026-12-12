defmodule CockpitWeb.Plugs.AllowedHosts do
  @moduledoc "Serves only the app's host (PHX_HOST), 127.0.0.1 and localhost; anything else is a 400."
  @behaviour Plug
  import Plug.Conn

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    if conn.host in ["127.0.0.1", "localhost" | Application.get_env(:cockpit, :allowed_hosts, [])] do
      conn
    else
      conn |> put_resp_content_type("text/plain") |> send_resp(400, "Bad Request") |> halt()
    end
  end
end
