defmodule Cockpit.Brain.BookmarksTest do
  use ExUnit.Case, async: true

  alias Cockpit.Brain.Bookmarks
  import Cockpit.BrainCopy

  @source ~S"""
  # Bookmarks

  - [Root](https://root.example)

  ## 0 INBOX

  - [A](https://a.example)

  ## 3 RESOURCES

  ### Tech

  - [B \[beta\]](https://b.example/x\(1\)) [goal:: W-1, H-2] [project:: projects/alpha] [problem:: 2] note
  * [C](https://c.example) [pin:: true]
  """

  test "parse reads folders and fields" do
    {items, folders} = Bookmarks.parse(@source)
    assert {length(items), length(folders)} == {4, 3}
    b = Enum.at(items, 2)
    assert b.title == "B [beta]"
    assert b.url == "https://b.example/x(1)"
    assert Enum.join(b.folder, "/") == "3 RESOURCES/Tech"
    assert b.goals == ["W-1", "H-2"]
    assert {b.project, length(b.problems), b.rest} == {"projects/alpha", 1, "note"}
    assert Enum.at(items, 3).pin and hd(items).folder == []

    assert Bookmarks.format_line(b) ==
             ~S"- [B \[beta\]](https://b.example/x\(1\)) [goal:: W-1, H-2] [project:: projects/alpha] [problem:: 2] note"
  end

  test "link_href" do
    for {link, want} <- [
          {"https://x.fr/a", "https://x.fr/a"},
          {"x.fr/a", "https://x.fr/a"},
          {"javascript:alert(1)", ""},
          {"a b", ""},
          {"", ""}
        ] do
      assert Bookmarks.link_href(link) == want, link
    end
  end

  test "insert creates missing folders" do
    lines = String.split(@source, "\n")
    {:ok, lines} = Bookmarks.insert(lines, ["3 RESOURCES", "Design"], "- [D](https://d.example)")
    text = Enum.join(lines, "\n")

    assert String.ends_with?(
             text,
             "* [C](https://c.example) [pin:: true]\n\n### Design\n\n- [D](https://d.example)\n"
           )

    {:ok, lines} = Bookmarks.insert(lines, ["0 INBOX"], "- [E](https://e.example)")

    assert Enum.join(lines, "\n") =~
             "- [A](https://a.example)\n- [E](https://e.example)\n\n## 3 RESOURCES"
  end

  test "a move keeps the fields and a stale one is refused" do
    dir = new()
    File.mkdir_p!(Path.join(dir, "resources/bookmarks"))
    File.write!(Path.join(dir, Bookmarks.file()), @source)
    git(dir, ~w(add -A))
    git(dir, ~w(-c user.name=T -c user.email=t@example.com commit -qm bookmarks))
    brain = Cockpit.Brain.new(dir)
    mv = &%{action: "move", n: 2, item: &1, folder: ["0 INBOX"], url: "", title: ""}

    assert Bookmarks.change(brain, mv.("https://wrong.example")) == {:error, :stale}
    {:ok, _} = Bookmarks.change(brain, mv.("https://b.example/x(1)"))
    moved = Enum.at(Bookmarks.read(brain).items, 2)
    assert moved.title == "B [beta]"
    assert moved.folder == ["0 INBOX"]

    assert {moved.project, length(moved.goals), length(moved.problems)} ==
             {"projects/alpha", 2, 1}

    bad = %{action: "add", url: "javascript:x", title: "", folder: [], n: 0, item: ""}
    assert Bookmarks.change(brain, bad) == {:error, :bad_input}
  end
end
