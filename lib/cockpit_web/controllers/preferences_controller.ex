defmodule CockpitWeb.PreferencesController do
  @moduledoc "Keeps the language and the theme of this device for a year in cookies; the settings page reloads in them."
  use CockpitWeb, :controller

  alias CockpitWeb.Palettes

  @year 365 * 24 * 3600

  defp keep(conn, name, value),
    do:
      put_resp_cookie(conn, name, value,
        max_age: @year,
        http_only: true,
        secure: true,
        same_site: "Lax"
      )

  def language(conn, %{"lang" => lang}) when lang in ["fr", "en"],
    do: conn |> keep("lang", lang) |> redirect(to: ~p"/settings")

  def language(conn, _params), do: redirect(conn, to: ~p"/settings")

  def theme(conn, params) do
    conn =
      case params do
        %{"palette" => palette} ->
          if palette in Palettes.ids(), do: keep(conn, "palette", palette), else: conn

        _ ->
          conn
      end

    conn =
      case params do
        %{"night" => night} ->
          if night in Palettes.ids(), do: keep(conn, "night", night), else: conn

        _ ->
          conn
      end

    conn
    |> keep("follow", if(params["follow"] == "1", do: "1", else: "0"))
    |> redirect(to: ~p"/settings")
  end
end
