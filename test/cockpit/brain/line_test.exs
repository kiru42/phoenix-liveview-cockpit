defmodule Cockpit.Brain.LineTest do
  use ExUnit.Case, async: true

  alias Cockpit.Brain.Line

  test "a line keeps its fields through parse and format" do
    for raw <- [
          "- [ ] Text [goal:: AI-11, F-2] [due:: 2026-11-30] [est:: 1h] [plan:: 2026-12-01] [slot:: soir] [status:: doing]",
          "- [x] Text [goal:: AI-11] [done:: 2026-11-10]",
          "- [ ] Walk [goal:: H-1] [every:: 2d] [when:: morning] [est:: 30m] [short:: Marche]",
          "  - [ ] Subtask [link:: https://example.com]",
          "- [ ] Unknown [foo:: bar] stays [due:: 2026]"
        ] do
      assert raw |> Line.parse() |> Line.format() == raw
    end

    assert Line.parse("not a todo") == nil
  end

  test "repeats shift dates" do
    for {text, repeat, want} <- [
          {"2026-12-05", "monthly", "2027-01-05"},
          {"2026-01-31", "monthly", "2026-02-28"},
          {"2026-12-07", "weekly", "2026-12-14"},
          {"2026-12", "monthly", "2027-01"},
          {"2026-Q4", "quarterly", "2027-Q1"},
          {"2026", "yearly", "2027"}
        ] do
      assert Line.shift_date(text, repeat) == want, "#{text} #{repeat}"
    end
  end

  test "estimates and dues are checked" do
    assert Line.normalize_est("45 min") == {:ok, "45m"}
    assert Line.normalize_est("1h30") == {:ok, "1h30"}
    assert Line.normalize_est("forever") == {:error, :bad_input}
    assert Line.normalize_due(" 2027-Q1 ") == {:ok, "2027-Q1"}
    assert Line.normalize_due("soon") == {:error, :bad_input}
  end

  test "the hash names the exact line" do
    assert String.length(Line.hash("- [ ] x")) == 12
    refute Line.hash("- [ ] x") == Line.hash("- [ ] y")
  end
end
