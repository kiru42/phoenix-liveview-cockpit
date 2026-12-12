defmodule CockpitWeb.Plugs.Preferences do
  @moduledoc """
  Per-device preferences from cookies: the language (`lang`: fr, en) and the theme (`palette`, `night`,
  `follow`). Assigned for the root layout and put in the session for the page's LiveView.
  """
  @behaviour Plug
  import Plug.Conn

  alias CockpitWeb.{I18n, Palettes}

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    conn = fetch_cookies(conn)
    lang = I18n.known(conn.cookies["lang"])
    I18n.put_lang(lang)

    conn
    |> assign(:lang, lang)
    |> assign(:palette, Palettes.known(conn.cookies["palette"], Palettes.default()))
    |> assign(:night, Palettes.known(conn.cookies["night"], Palettes.default_night()))
    |> assign(:follow, conn.cookies["follow"] != "0")
    |> put_session("lang", lang)
  end
end
