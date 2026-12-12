defmodule Cockpit.Brain.NotesTest do
  use ExUnit.Case, async: true

  alias Cockpit.Brain
  alias Cockpit.Brain.Notes
  import Cockpit.BrainFixture

  test "a note renders Markdown with in-app links" do
    {:ok, note} = Brain.note(brain(), "resources/reference/Guide.md")

    assert note.title == "Guide"
    assert note.path == "resources/reference/Guide.md"

    for want <- [
          "<strong>bold</strong>",
          "<li>one</li>",
          ~s(href="/notes?path=projects%2Falpha%2FAbout.md"),
          ~s(href="https://example.com"),
          "<table>"
        ] do
      assert note.html =~ want, "html misses #{want}:\n#{note.html}"
    end

    for bad <- ["<script", "type: reference", "<h1"] do
      refute note.html =~ bad, "html should not hold #{bad}:\n#{note.html}"
    end
  end

  test "script links and quotes in URLs are neutralised" do
    html =
      Notes.render(
        ~s{[click](javascript:alert(1\)) ![x](data:text/html,hi) [ok](Other%20note.md#part) [q](http://e.com/?a=x" onerror="y)},
        "a/b"
      )

    refute html =~ "javascript:"
    refute html =~ "data:"
    refute html =~ ~s(" onerror)
    assert html =~ ~s(href="/notes?path=a%2Fb%2FOther+note.md")
  end

  test "a note refuses unsafe and private paths" do
    for path <- [
          "../README.md",
          "/etc/passwd",
          "areas/health/files/Secret scan.md",
          "areas/family/About.md",
          "resources/identity/Passport.md",
          "projects/alpha",
          ".git/config",
          "projects/alpha/../../../x.md",
          "projects/alpha/../../areas/family/About.md",
          ""
        ] do
      assert {:error, reason} = Brain.note(brain(), path),
             "note(#{inspect(path)}) should be refused"

      assert reason in [:not_found, :invalid]
    end

    assert Brain.note(brain(), "projects/alpha/Nope.md") == {:error, :not_found}
    assert {:ok, _} = Brain.note(brain(true), "areas/family/About.md")
  end

  @tag :tmp_dir
  test "a symlink never leads out of the brain or to a private part", %{tmp_dir: tmp} do
    root = Path.join(tmp, "brain")
    File.cp_r!(path(), root)
    File.write!(Path.join(tmp, "outside.md"), "# Outside")
    File.ln_s!(Path.join(tmp, "outside.md"), Path.join(root, "resources/reference/Out.md"))
    File.ln_s!(Path.join(root, "areas/family"), Path.join(root, "resources/fam"))

    brain = Cockpit.Brain.new(root)
    assert {:error, :invalid} = Brain.note(brain, "resources/reference/Out.md")
    assert {:error, :invalid} = Brain.note(brain, "resources/fam/About.md")
    assert {:ok, _} = Brain.note(brain, "resources/reference/Guide.md")
  end
end
