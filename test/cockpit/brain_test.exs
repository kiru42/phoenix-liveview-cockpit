defmodule Cockpit.BrainTest do
  use ExUnit.Case, async: true

  alias Cockpit.Brain
  import Cockpit.BrainFixture

  test "private parts" do
    for path <- [
          "areas/family/Roadmap.md",
          "areas/kids/About.md",
          "areas/finance",
          "projects/legal/x.md",
          "resources/identity/Passport.md"
        ] do
      assert Brain.private?(path), "#{path} should be private"
    end

    for path <- ["areas/health/About.md", "areas/familyish/About.md", "projects/alpha"] do
      refute Brain.private?(path), "#{path} should not be private"
    end
  end

  test "folders list areas and projects without private ones" do
    folders = Brain.folders(brain())
    by_path = Map.new(folders, &{&1.path, &1})

    assert map_size(by_path) == 3,
           "want alpha, beta and health, got #{inspect(Map.keys(by_path))}"

    alpha = by_path["projects/alpha"]
    assert alpha.kind == "project"
    assert alpha.title == "Projet Alpha"
    assert alpha.summary == "Le projet alpha, un projet de test"
    assert alpha.status == "active"
    assert alpha.open == 5

    beta = by_path["projects/beta"]
    assert beta.title == "Beta — a paused project"
    assert beta.summary == "A paused project without French fields."
    assert beta.status == "paused"

    assert by_path["areas/health"].kind == "area"
    assert by_path["areas/health"].title == "Santé"
  end

  test "folders show private parts on request" do
    assert length(Brain.folders(brain(true))) == 5
  end

  test "today is the day in Paris" do
    assert Brain.today(~U[2026-12-06 23:30:00Z]) == ~D[2026-12-07]
    assert Brain.today(~U[2026-07-06 22:30:00Z]) == ~D[2026-07-07]
    assert Brain.today(~U[2026-07-06 21:30:00Z]) == ~D[2026-07-06]
  end
end
