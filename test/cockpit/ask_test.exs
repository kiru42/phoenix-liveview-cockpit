defmodule Cockpit.AskTest do
  # async: false — engine settings are application env; the SQLite sandbox is shared
  use Cockpit.DataCase, async: false

  alias Cockpit.Brain.{Ask, Library}
  alias Cockpit.Ask, as: Asker
  import Cockpit.BrainFixture

  defp library, do: Library.get(brain())

  test "question words drop filler and plurals" do
    assert Ask.question_words("Que disent mes notes sur les habits ?") == ["disent", "habit"]
    assert Ask.question_words("Été 2026 a b") == ["2026"]
  end

  test "passages and citations" do
    passages = Ask.passages(library(), Ask.question_words("habits"))
    assert hd(passages).title == "Atomic Habits"
    {_, user} = Ask.prompt("habits?", passages)
    assert user =~ "[1] Atomic Habits"
    refute user =~ "Passport"
    assert [%{n: 1}] = Ask.cited_sources("Oui [1]. Inventé [9].", passages)
    assert Ask.cost_usd("claude-haiku-4-5", 1_000_000, 0) == 1.0
  end

  test "an answer cites the notes it used" do
    engine = {:fake, "Les petites habitudes se cumulent [1]. Inventé [9]."}
    {:ok, answer} = Asker.ask(engine, library(), "Que disent mes notes sur les habits ?")
    assert answer.found
    assert [%{title: "Atomic Habits"}] = answer.sources
    assert_received {:fake_engine_prompt, prompt}
    assert prompt =~ "[1] Atomic Habits"
    refute prompt =~ "Passport"
  end

  test "nothing found asks no engine" do
    {:ok, answer} = Asker.ask({:fake, "x"}, library(), "zzzqqq ?")
    assert answer.text == Ask.not_found()
    refute_received {:fake_engine_prompt, _}
    assert Asker.ask(nil, library(), "habits") == {:error, :not_configured}
  end

  test "Claude sends the key from its file and counts the cost" do
    dir =
      Path.join(System.tmp_dir!(), "cockpit-phoenix-key-#{System.unique_integer([:positive])}")

    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    key = Path.join(dir, "key")
    File.write!(key, "sk-test\n")

    Req.Test.stub(Cockpit.Ask, fn conn ->
      assert Plug.Conn.get_req_header(conn, "x-api-key") == ["sk-test"]
      assert conn.request_path == "/v1/messages"

      Req.Test.json(conn, %{
        "content" => [%{"type" => "text", "text" => "ok [1]"}],
        "usage" => %{"input_tokens" => 1_000_000, "output_tokens" => 0}
      })
    end)

    assert {:ok, %{text: "ok [1]", cost_usd: 1.0}} = Asker.complete({:claude, key, ""}, "s", "u")
    assert Asker.complete({:claude, "/nope", ""}, "s", "u") == {:error, :not_configured}
  end

  test "the hourly limit and the month's cap" do
    Application.put_env(:cockpit, :ask, engine: {:fake, "x"}, per_hour: 2, cap_cents: 500)

    on_exit(fn ->
      Application.put_env(:cockpit, :ask, engine: nil, per_hour: 20, cap_cents: 500)
    end)

    assert Asker.budget() == :ok
    Asker.spend(0.001)
    Asker.spend(0.001)

    assert {:refused, "Tu as déjà posé 2 questions dans l'heure : réessaie un peu plus tard."} =
             Asker.budget()

    assert_in_delta Asker.spent_usd(), 0.002, 1.0e-9

    Application.put_env(:cockpit, :ask, engine: {:fake, "x"}, per_hour: 20, cap_cents: 0)

    assert {:refused,
            "Plafond du mois atteint : plus de question payante avant le mois prochain."} =
             Asker.budget()
  end
end
