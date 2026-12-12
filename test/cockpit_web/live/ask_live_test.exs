defmodule CockpitWeb.AskLiveTest do
  # async: false — engine settings and the brain are application env
  use CockpitWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Cockpit.BrainCopy

  defp engine(settings) do
    Application.put_env(:cockpit, :ask, settings)

    on_exit(fn ->
      Application.put_env(:cockpit, :ask, engine: nil, per_hour: 20, cap_cents: 500)
    end)
  end

  defp ask(view, question) do
    view |> form("#ask-form", ask: %{question: question}) |> render_submit()
    render_async(view)
  end

  test "a question gets an answer citing its notes", %{conn: conn} do
    engine(
      engine: {:fake, "Les petites habitudes se cumulent [1]."},
      per_hour: 20,
      cap_cents: 500
    )

    {:ok, view, html} = live(conn, ~p"/ask")
    refute html =~ "pas branché"

    html = ask(view, "what about habits?")
    assert html =~ "Les petites habitudes se cumulent [1]."

    assert has_element?(
             view,
             ~s(#sources a[href="/notes?path=resources%2Freference%2FBooks%2FBook+-+Atomic+Habits.md"])
           )

    assert html =~ "0.00 $ sur 5.00 $"
  end

  test "asking is refused past the hourly limit", %{conn: conn} do
    engine(engine: {:fake, "x [1]"}, per_hour: 2, cap_cents: 500)
    {:ok, view, _} = live(conn, ~p"/ask")
    ask(view, "habits")
    ask(view, "habits")

    html = view |> form("#ask-form", ask: %{question: "habits"}) |> render_submit()
    assert html =~ "Tu as déjà posé 2 questions dans l&#39;heure : réessaie un peu plus tard."
  end

  test "asking is refused past the monthly cap", %{conn: conn} do
    engine(engine: {:fake, "x"}, per_hour: 20, cap_cents: 0)
    {:ok, view, _} = live(conn, ~p"/ask")
    html = view |> form("#ask-form", ask: %{question: "habits"}) |> render_submit()
    assert html =~ "Plafond du mois atteint : plus de question payante avant le mois prochain."
  end

  test "without an engine asking says it is not set up and never writes", %{conn: conn} do
    dir = use_for_app(new())
    {:ok, view, html} = live(conn, ~p"/ask")
    assert html =~ "n&#39;est pas branché sur cette instance"

    html = view |> form("#ask-form", ask: %{question: "habits"}) |> render_submit()
    assert html =~ "Demander au brain n&#39;est pas branché sur cette instance."
    assert commits(dir) == "1"
  end
end
