defmodule Cockpit.Brain.LoadTest do
  use ExUnit.Case, async: true

  alias Cockpit.Brain.Load
  import Cockpit.BrainFixture

  @monday ~D[2026-12-07]

  test "the load of a day counts todos, late, routines against the free time" do
    planner = Load.planner(brain(), @monday)
    load = Load.day(planner, @monday)
    # todos 15m + 5m, late 30m (overdue report), routines: stretch 10m + walk 30m (2d, due today)
    assert {load.todos, load.late, load.late_count, load.routines, load.cap, load.total} ==
             {50, 30, 1, 40, 360, 90}

    assert load.phrase == "1h prévues · 30 min en retard · 6h libres · reste 4h30"
    assert {load.level, load.figure} == {"ok", "1h30 / 6h"}

    tuesday = Load.day(planner, Date.add(@monday, 1))
    assert {tuesday.cap, tuesday.routines, tuesday.level} == {30, 10, "ok"}
    wednesday = Load.day(planner, Date.add(@monday, 2))
    assert {wednesday.routines, wednesday.cap} == {40, 120}
  end

  test "load levels" do
    for {total, cap, want} <- [
          {90, 100, "ok"},
          {100, 100, "high"},
          {101, 100, "over"},
          {10, 0, "over"},
          {0, 0, "ok"}
        ] do
      assert Load.level(total, cap) == want, "#{total}/#{cap}"
    end
  end

  test "the next task is the best-scored open todo of active projects" do
    {next, why} = Load.next(Load.planner(brain(), @monday))
    assert next.text == "Write the overdue report"
    assert why == ["en retard"]
  end

  test "minutes" do
    assert Load.est_min("1h30") == 90
    assert Load.est_min("45m") == 45
    assert Load.est_min("2h") == 120
    assert Load.est_min("soon") == 0
    assert Load.fmt_min(65) == "1h05"
  end
end
