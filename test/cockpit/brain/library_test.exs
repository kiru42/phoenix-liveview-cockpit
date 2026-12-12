defmodule Cockpit.Brain.LibraryTest do
  use ExUnit.Case, async: true

  alias Cockpit.Brain.Library
  import Cockpit.BrainFixture

  defp library(show_private), do: Library.get(brain(show_private))

  defp walk(folder),
    do:
      [folder.path | Enum.map(folder.notes, & &1.path)] ++ Enum.flat_map(folder.folders, &walk/1)

  test "the tree lists visible folders and notes without private files" do
    tree = Library.tree(library(false))
    assert Enum.map(tree.folders, & &1.label) == ["Projets", "Domaines", "Ressources", "Archives"]
    all = tree |> walk() |> Enum.join(";")

    for hidden <- ["areas/family", "areas/finance", "resources/identity", "files/"] do
      refute all =~ hidden
    end

    assert all =~ "resources/reference/Books/Book - Atomic Habits.md"
  end

  test "the search finds by title or text and filters by scope" do
    library = library(false)
    hits = Library.search(library, "atomic", "all", 10)
    assert length(hits) == 2
    assert Enum.at(hits, 0).scope == "books"
    assert Enum.at(hits, 1).snippet == "Atomic Habits — James Clear | 2026-11 | read"

    assert [%{title: "A talk about été habits"}] =
             Library.search(library, "ete habits", "sources", 10)

    assert Library.search(library, "habits", "projects", 10) == []
    assert Library.search(library, "passport", "all", 10) == []
    counts = Library.counts(library)
    assert {counts["books"], counts["sources"]} == {1, 2}
  end

  test "the home shows where to start and the brain health" do
    library = library(false)
    start = Library.start(library)
    assert [%{title: "Atomic Habits"}] = start.read
    assert [%{path: "resources/sources/2026-12-01 A talk.md"}] = start.sources
    health = Library.health(library)
    assert [%{to: "resources/reference/Missing.md"}] = health.broken
    assert [%{title: "Guide"}] = health.undistilled
  end

  test "the map draws notes and links and can hide the private" do
    map = Library.map(library(true), false)
    assert Enum.any?(map.nodes, & &1.private)
    assert length(map.edges) >= 3
    assert hd(Library.map(library(true), false).nodes).x == hd(map.nodes).x
    refute Enum.any?(Library.map(library(true), true).nodes, & &1.private)
  end

  test "fold drops accents" do
    assert Library.fold("Été Ça") == "ete ca"
  end
end
