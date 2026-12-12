defmodule CockpitWeb.Plugs.Healthz do
  @moduledoc "`GET`/`HEAD /healthz` → `{status, version}`, without a token: the only open path."
  @behaviour Plug
  import Plug.Conn

  @impl true
  def init(opts), do: opts

  @impl true
  def call(%{method: method, path_info: ["healthz"]} = conn, _opts)
      when method in ["GET", "HEAD"] do
    body = Jason.encode!(%{status: "ok", version: Cockpit.version()})
    conn |> put_resp_content_type("application/json") |> send_resp(200, body) |> halt()
  end

  def call(conn, _opts), do: conn
end
