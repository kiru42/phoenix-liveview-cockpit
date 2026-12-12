defmodule CockpitWeb.Plugs.SecurityHeaders do
  @moduledoc """
  The cockpit's headers on every response, static files and refusals included: a CSP without inline script or
  style (LiveView needs only `app.js` and its websocket), no framing, no sniffing, HSTS.
  """
  @behaviour Plug
  import Plug.Conn

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    register_before_send(conn, fn conn ->
      conn
      |> put_resp_header("content-security-policy", csp())
      |> put_resp_header("x-content-type-options", "nosniff")
      |> put_resp_header("x-frame-options", "DENY")
      |> put_resp_header("referrer-policy", "same-origin")
      |> put_resp_header("cross-origin-opener-policy", "same-origin")
      |> put_resp_header("cross-origin-resource-policy", "same-origin")
      |> put_resp_header(
        "permissions-policy",
        "camera=(), microphone=(), geolocation=(), payment=(), usb=()"
      )
      |> put_resp_header("strict-transport-security", "max-age=31536000; includeSubDomains")
    end)
  end

  defp csp do
    host = :cockpit |> Application.get_env(CockpitWeb.Endpoint, []) |> get_in([:url, :host])
    socket = if host in [nil, "localhost"], do: "", else: " wss://#{host}"

    Enum.join(
      [
        "default-src 'self'",
        "script-src 'self'",
        "style-src 'self'",
        "img-src 'self' data:",
        "font-src 'self'",
        "connect-src 'self'" <> socket,
        "object-src 'none'",
        "base-uri 'self'",
        "form-action 'self'",
        "frame-ancestors 'none'",
        "manifest-src 'self'",
        "worker-src 'self'"
      ],
      "; "
    )
  end
end
