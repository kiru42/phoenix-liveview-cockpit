defmodule Cockpit.Brain.TodosTest do
  use ExUnit.Case, async: true

  alias Cockpit.Brain
  alias Cockpit.Brain.Todos
  import Cockpit.BrainFixture

  defp texts(todos), do: Enum.map_join(todos, " | ", & &1.text)

  test "parse reads text and fields" do
    todo =
      Todos.parse("- [ ] Write the overdue report [goal:: W-1] [due:: 2026-12-01] [est:: 30m]")

    assert todo.text == "Write the overdue report"
    assert todo.due == "2026-12-01"
    assert todo.est == "30m"
    assert todo.goal == "W-1"
  end

  test "parse skips done lines, routines, subtasks and prose" do
    for line <- [
          "- [x] Already done [due:: 2026-11-01]",
          "- [ ] Daily standup [every:: day]",
          "  - [ ] Subtask stays out [due:: 2026-12-02]",
          "Some prose - [ ] not a todo",
          "## Heading"
        ] do
      assert Todos.parse(line) == nil, "#{inspect(line)} should not be an open todo"
    end
  end

  test "due periods" do
    for {due, first, last} <- [
          {"2026-12-07", ~D[2026-12-07], ~D[2026-12-07]},
          {"2026-11", ~D[2026-11-01], ~D[2026-11-30]},
          {"2027-Q1", ~D[2027-01-01], ~D[2027-03-31]},
          {"2027", ~D[2027-01-01], ~D[2027-12-31]}
        ] do
      assert Todos.period(due) == {first, last}, "period(#{inspect(due)})"
    end

    assert Todos.period("soon") == nil
    assert Todos.period("2026-13") == nil
    assert Todos.period("2026-02-30") == nil
  end

  test "due labels speak French" do
    for {due, want} <- [
          {"2026-12-07", "7 déc."},
          {"2027-01-15", "15 janv. 2027"},
          {"2026-11", "nov. 2026"},
          {"2027-Q1", "T1 2027"},
          {"2027", "2027"}
        ] do
      assert Todos.due_label(due, ~D[2026-12-07]) == want, "due_label(#{inspect(due)})"
    end
  end

  test "estimate labels" do
    for {est, want} <- [
          {"30m", "30 min"},
          {"2h", "2 h"},
          {"1h30m", "1 h 30"},
          {"", ""},
          {"1h30", "1 h 30"}
        ] do
      assert Todos.estimate_label(est) == want, "estimate_label(#{inspect(est)})"
    end
  end

  test "the agenda sorts and buckets open todos" do
    agenda = Todos.plan(Brain.todos(brain()), ~D[2026-12-07])

    assert texts(agenda.overdue) == "Month deadline | Write the overdue report"
    assert texts(agenda.today) == "Book the doctor | Call the bank today"
    assert texts(agenda.upcoming) == "Ship the beta | Plan the quarter"
    assert agenda.undated == 1
    assert Enum.at(agenda.today, 1).folder == "projects/alpha"
    assert Enum.at(agenda.today, 1).folder_title == "Projet Alpha"
    assert Enum.at(agenda.overdue, 1).due_label == "1 déc."
  end

  test "todos leave private and archived folders out" do
    for todo <- Brain.todos(brain()) do
      refute todo.text =~ "secret" or todo.text =~ "Archived", "#{todo.text} should be hidden"
    end

    assert Enum.any?(Brain.todos(brain(true)), &(&1.text =~ "secret"))
  end
end
