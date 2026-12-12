defmodule Cockpit.Brain.TodoWriteTest do
  use ExUnit.Case, async: true

  alias Cockpit.Brain
  alias Cockpit.Brain.TodoWrite
  import Cockpit.BrainCopy

  @roadmap "projects/alpha/Roadmap.md"
  @monday ~D[2026-12-07]

  defp ref_of(brain, text) do
    todo = Enum.find(Brain.todos(brain), &(&1.text == text)) || flunk("no todo #{text}")
    %{id: todo.id, hash: todo.hash}
  end

  defp line_with(dir, file, text) do
    dir |> read(file) |> String.split("\n") |> Enum.find("", &String.contains?(&1, text))
  end

  defp write_and_commit(dir, file, text) do
    File.write!(Path.join(dir, file), text)
    git(dir, ~w(-c user.name=Agent -c user.email=agent@example.com commit -qam agent))
  end

  test "ticking writes the todo as done today" do
    dir = new()
    brain = brain(dir)
    {:ok, commit} = TodoWrite.tick(brain, ref_of(brain, "Call the bank today"), @monday)

    assert line_with(dir, @roadmap, "Call the bank") ==
             "- [x] Call the bank today [due:: 2026-12-07] [est:: 15m] [done:: 2026-12-07]"

    assert commit.subject == ~s(done: alpha: cockpit done "Call the bank today")
    refute Enum.any?(Brain.todos(brain), &(&1.text == "Call the bank today"))
  end

  test "ticking a repeating todo leaves the next one" do
    dir = new()
    brain = brain(dir)

    {:ok, %{sha: sha}} =
      TodoWrite.add(brain, %{
        folder: "projects/alpha",
        text: "Pay rent 2026-12",
        due: "2026-12-05",
        est: ""
      })

    assert sha != ""

    text =
      read(dir, @roadmap)
      |> String.replace("[due:: 2026-12-05]", "[due:: 2026-12-05] [repeat:: monthly]",
        global: false
      )

    write_and_commit(dir, @roadmap, text)

    {:ok, _} = TodoWrite.tick(brain, ref_of(brain, "Pay rent 2026-12"), @monday)

    assert read(dir, @roadmap) =~
             "- [x] Pay rent 2026-12 [due:: 2026-12-05] [done:: 2026-12-07]\n- [ ] Pay rent 2027-01 [due:: 2027-01-05] [repeat:: monthly]"
  end

  test "postpone follows the cockpit rule" do
    dir = new()
    brain = brain(dir)

    {:ok, _} = TodoWrite.postpone(brain, ref_of(brain, "Ship the beta"), "2026-12-22", @monday)

    assert line_with(dir, @roadmap, "Ship the beta") ==
             "- [ ] Ship the beta [due:: 2026-12-22] [est:: 2h]"

    {:ok, _} = TodoWrite.postpone(brain, ref_of(brain, "Undated idea"), "2026-12-08", @monday)

    assert line_with(dir, @roadmap, "Undated idea") ==
             "- [ ] Undated idea [est:: 10m] [plan:: 2026-12-08]"

    {:ok, _} = TodoWrite.postpone(brain, ref_of(brain, "Undated idea"), "2026-12-09", @monday)

    assert line_with(dir, @roadmap, "Undated idea") ==
             "- [ ] Undated idea [est:: 10m] [plan:: 2026-12-09]"

    assert TodoWrite.postpone(brain, ref_of(brain, "Undated idea"), "2026-12-06", @monday) ==
             {:error, :bad_input}
  end

  test "adding a todo writes the brain format after the last todo" do
    dir = new()
    brain = brain(dir)

    {:ok, commit} =
      TodoWrite.add(brain, %{
        folder: "projects/beta",
        text: "  Send [the] invoice ",
        due: "2026-12-15",
        est: "45 min"
      })

    assert line_with(dir, "projects/beta/Roadmap.md", "invoice") ==
             "- [ ] Send (the) invoice [due:: 2026-12-15] [est:: 45m]"

    assert commit.subject == ~s{done: beta: cockpit add "Send (the) invoice"}

    for {folder, text, due, est} <- [
          {"projects/beta", "x", "soon", ""},
          {"projects/beta", "x", "", "forever"},
          {"projects/beta", "  ", "", ""},
          {"areas/finance", "private", "", ""},
          {"projects/nope", "x", "", ""}
        ] do
      assert TodoWrite.add(brain, %{folder: folder, text: text, due: due, est: est}) ==
               {:error, :bad_input}
    end
  end

  test "editing keeps the other fields" do
    dir = new()
    brain = brain(dir)

    {:ok, _} =
      TodoWrite.edit(brain, ref_of(brain, "Write the overdue report"), %{
        text: "Write the report",
        due: "2026-12",
        est: "1h"
      })

    assert line_with(dir, @roadmap, "Write the report") ==
             "- [ ] Write the report [goal:: W-1] [due:: 2026-12] [est:: 1h]"
  end

  test "a write on a line that changed is refused" do
    dir = new()
    brain = brain(dir)
    todo = ref_of(brain, "Ship the beta")

    write_and_commit(
      dir,
      @roadmap,
      String.replace(read(dir, @roadmap), "Ship the beta", "Ship the beta now", global: false)
    )

    assert TodoWrite.tick(brain, todo, @monday) == {:error, :stale}

    assert TodoWrite.tick(brain, %{id: "areas/finance/Roadmap.md#0", hash: "x"}, @monday) ==
             {:error, :invalid}
  end

  test "moves offer tomorrow, next Monday and the end of the week" do
    days = fn today -> today |> TodoWrite.moves() |> Enum.map(& &1.day) end
    assert days.(~D[2026-12-07]) == ["2026-12-08", "2026-12-14", "2026-12-13"]
    assert days.(~D[2026-12-12]) == ["2026-12-13", "2026-12-14"]
  end
end
