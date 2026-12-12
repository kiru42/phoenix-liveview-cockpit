defmodule CockpitWeb.Gate do
  @moduledoc """
  Runs before everything else in the endpoint, the LiveView websocket upgrade included (see `CockpitWeb.Endpoint.call/2`):
  trusted proxy, security headers, allowed hosts, `/healthz`, then Cloudflare Access.
  """
  use Plug.Builder

  plug CockpitWeb.Plugs.TrustedProxy
  plug CockpitWeb.Plugs.SecurityHeaders
  plug CockpitWeb.Plugs.AllowedHosts
  plug CockpitWeb.Plugs.Healthz
  plug CockpitWeb.Plugs.RequireAccess
end
