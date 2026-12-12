defmodule CockpitWeb.I18nTest do
  # async: false — the language lives in the page process, cookies per request
  use CockpitWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  alias CockpitWeb.{I18n, Palettes}

  test "every t(\"…\") of the code has its English" do
    used =
      for file <- Path.wildcard("lib/**/*.{ex,heex}") -- ["lib/cockpit_web/i18n.ex"],
          [_, text] <- Regex.scan(~r/\bt\("((?:[^"\\]|\\.)*)"\)/u, File.read!(file)),
          uniq: true,
          do: text

    assert length(used) > 50
    assert Enum.reject(used, &Map.has_key?(I18n.english(), &1)) == []
  end

  test "the language is French by default and kept in a cookie", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/today")
    assert html =~ ~s(lang="fr")
    assert html =~ "Prochaine tâche"

    conn = post(conn, ~p"/settings/language", %{"lang" => "en"})
    assert redirected_to(conn) == "/settings"
    assert conn.resp_cookies["lang"].value == "en"

    {:ok, view, html} =
      Cockpit.AccessTeam.sign_in(build_conn()) |> put_req_cookie("lang", "en") |> live(~p"/today")

    assert html =~ ~s(lang="en")
    assert has_element?(view, "nav a", "Today")
    assert has_element?(view, "#next-title", "Next task")

    conn =
      post(Cockpit.AccessTeam.sign_in(build_conn()), ~p"/settings/language", %{"lang" => "de"})

    refute Map.has_key?(conn.resp_cookies, "lang")
  end

  test "the theme is kept in cookies and drawn on the page", %{conn: conn} do
    conn =
      post(conn, ~p"/settings/theme", %{"palette" => "sauge", "night" => "encre", "follow" => "1"})

    assert redirected_to(conn) == "/settings"
    assert conn.resp_cookies["palette"].value == "sauge"
    assert conn.resp_cookies["night"].value == "encre"

    html =
      Cockpit.AccessTeam.sign_in(build_conn())
      |> put_req_cookie("palette", "sauge")
      |> put_req_cookie("night", "nope")
      |> get(~p"/today")
      |> html_response(200)

    assert html =~ ~s(data-palette="sauge")
    assert html =~ ~s(data-night="nuit")
    assert html =~ ~s(data-follow="1")
  end

  # WCAG relative luminance and contrast of two #rrggbb colours
  defp lum("#" <> hex) do
    [r, g, b] =
      for i <- [0, 2, 4] do
        c = String.to_integer(binary_part(hex, i, 2), 16) / 255
        if c <= 0.03928, do: c / 12.92, else: :math.pow((c + 0.055) / 1.055, 2.4)
      end

    0.2126 * r + 0.7152 * g + 0.0722 * b
  end

  defp contrast(a, b) do
    [x, y] = Enum.sort([lum(a), lum(b)], :desc)
    (x + 0.05) / (y + 0.05)
  end

  test "the 21 palettes are here, with a dark night palette, and keep text at 4.5:1" do
    assert length(Palettes.all()) == 21
    assert Enum.find(Palettes.all(), &(&1.id == Palettes.default_night())).dark

    pairs = [
      {"ink", "bg"},
      {"ink", "panel"},
      {"ink", "sunk"},
      {"muted", "bg"},
      {"muted", "panel"},
      {"side-ink", "side"},
      {"accent-ink", "accent"},
      {"state-ink", "done"},
      {"state-ink", "late"},
      {"state-ink", "info"},
      {"late-ink", "panel"}
    ]

    low =
      for p <- Palettes.all(),
          {fg, bg} <- pairs,
          contrast(p.tokens[fg], p.tokens[bg]) < 4.5,
          do: "#{p.id}: #{fg} on #{bg}"

    assert low == []
    css = File.read!("assets/css/palettes.css")
    for p <- Palettes.all(), do: assert(css =~ "html[data-palette='#{p.id}']")
  end
end
