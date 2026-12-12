defmodule Cockpit.Brain.RoutinesTest do
  use ExUnit.Case, async: true

  alias Cockpit.Brain.{Routines, Write}
  import Cockpit.BrainCopy

  test "an N per week routine is due only until N check-ins since Monday" do
    wed = ~D[2026-12-09]
    r = Routines.status("3/week", ~w(2026-12-03 2026-12-04 2026-12-07 2026-12-08), [], wed)
    assert r.due_today and r.progress == %{count: 2, target: 3}

    r = Routines.status("3/week", ~w(2026-12-07 2026-12-08 2026-12-09), [], wed)
    assert not r.due_today and r.done_today

    r = Routines.status("3/week", ~w(2026-12-07 2026-12-08), ~w(2026-12-09), wed)
    assert not r.due_today and r.progress.target == 2
  end

  test "scheduled and interval routines" do
    monday = ~D[2026-12-07]
    r = Routines.status("tue", [], [], monday)
    assert not r.due_today and r.cadence == "le mardi"
    r = Routines.status("mon,thu", [], [], monday)
    assert r.due_today and r.cadence == "lun, jeu"
    refute Routines.status("2d", ~w(2026-12-06), [], monday).due_today
    r = Routines.status("2d", ~w(2026-12-05), [], monday)
    assert r.due_today and r.cadence == "un jour sur deux"
    r = Routines.status("day", ~w(2026-12-04 2026-12-05), [], monday)
    assert r.streak == 2 and r.grace
    assert Routines.status("day", ~w(2026-12-04), [], monday).streak == 0
  end

  test "parts of the day" do
    for {when_, want} <- [
          {"", "anytime"},
          {"matin", "morning"},
          {"soir", "evening"},
          {"20:00", "evening"},
          {"14h", "afternoon"},
          {"après-midi", "afternoon"},
          {"weird", "anytime"}
        ] do
      assert Routines.part_of(when_) == want, when_
    end
  end

  test "a check-in adds a line to the routine log and can be undone" do
    dir = new()
    brain = brain(dir)
    monday = ~D[2026-12-07]
    find = fn -> Enum.find(Routines.list(brain, monday), &(&1.text == "Daily standup")) end
    routine = find.()
    assert routine.due_today and not routine.done_today and routine.part == "anytime"

    {:ok, commit} = Routines.check_in(brain, %{id: routine.id, hash: routine.hash}, monday, true)
    log = read(dir, "projects/alpha/Routine Log.md")
    assert String.starts_with?(log, "# Routine Log\n")
    assert log =~ "\n- 2026-12-07 · Daily standup\n"
    assert commit.subject == ~s(done: alpha: cockpit check-in "Daily standup ✓ 2026-12-07")
    assert find.().done_today

    {:ok, _} = Write.undo(brain, commit.sha)
    refute find.().done_today

    todo = Enum.find(Cockpit.Brain.todos(brain), &(&1.text == "Ship the beta"))
    assert {:error, _} = Routines.check_in(brain, %{id: todo.id, hash: todo.hash}, monday, true)
  end
end
