defmodule Cockpit.Brain.WriteTest do
  use ExUnit.Case, async: true

  alias Cockpit.Brain.{Change, Tx, Write}
  import Cockpit.BrainCopy

  @roadmap "projects/alpha/Roadmap.md"

  defp append_line(line) do
    fn tx ->
      Tx.write(tx, @roadmap, Tx.read(tx, @roadmap) <> line <> "\n")
      {:ok, Change.new(@roadmap, "alpha", "add", line)}
    end
  end

  test "a write makes exactly one cockpit commit with the owner's identity" do
    dir = new()
    {:ok, commit} = Write.apply(brain(dir), append_line(~s(- [ ] Say "hi")))

    assert commits(dir) == "2"
    want = ~s(done: alpha: cockpit add "- [ ] Say 'hi'")
    assert subject(dir) == want
    assert commit.subject == want
    assert commit.sha == git(dir, ~w(rev-parse HEAD))
    assert git(dir, ~w(log -1 --format=%an|%ae)) == "Cockpit|owner@example.com"
    assert git(dir, ~w(status --porcelain)) == ""
  end

  test "the subject cuts long summaries" do
    change = Change.new("x", "p", "done", String.duplicate("é", 80))
    assert Write.subject(change) == ~s(done: p: cockpit done "#{String.duplicate("é", 57)}...")
  end

  test "a write on a file edited outside is refused and the file stays" do
    dir = new()
    edited = read(dir, @roadmap) <> "- [ ] Agent is typing\n"
    File.write!(Path.join(dir, @roadmap), edited)

    assert Write.apply(brain(dir), append_line("- [ ] From the cockpit")) ==
             {:error, :edited_outside}

    assert read(dir, @roadmap) == edited
    assert commits(dir) == "1"
  end

  test "a failed write puts back every file it touched" do
    dir = new()
    before = read(dir, @roadmap)

    result =
      Write.apply(brain(dir), fn tx ->
        Tx.write(tx, @roadmap, "broken")
        Tx.write(tx, "projects/gamma/new/Roadmap.md", "new")
        {:error, :bad_input}
      end)

    assert result == {:error, :bad_input}
    assert read(dir, @roadmap) == before
    refute File.exists?(Path.join(dir, "projects/gamma"))
    assert git(dir, ~w(status --porcelain)) == ""
  end

  test "a write that raises also puts files back" do
    dir = new()
    before = read(dir, @roadmap)

    assert_raise RuntimeError, fn ->
      Write.apply(brain(dir), fn tx ->
        Tx.write(tx, @roadmap, "broken")
        raise "boom"
      end)
    end

    assert read(dir, @roadmap) == before
  end

  test "a write refuses paths out of the brain" do
    dir = new()

    for path <- ["../escape.md", "/etc/passwd", ".git/config", "a/../../b.md", "a//b.md", ""] do
      result =
        Write.apply(brain(dir), fn tx ->
          Tx.write(tx, path, "x")
          {:ok, Change.new(path, "p", "add", "x")}
        end)

      assert result == {:error, :invalid}, path
    end

    assert commits(dir) == "1"
  end

  test "writes are atomic: the file is replaced, never half written" do
    dir = new()
    {:ok, _} = Write.apply(brain(dir), append_line("- [ ] One"))
    assert Path.wildcard(Path.join(dir, "projects/alpha/.*.tmp*")) == []
    assert read(dir, @roadmap) =~ "- [ ] One\n"
  end

  test "undo reverts a cockpit commit" do
    dir = new()
    before = read(dir, @roadmap)
    {:ok, commit} = Write.apply(brain(dir), append_line("- [ ] Undo me"))

    {:ok, undo} = Write.undo(brain(dir), binary_part(commit.sha, 0, 12))
    assert read(dir, @roadmap) == before
    assert undo.subject == ~s(done: alpha: cockpit undo "add '- [ ] Undo me'")
    assert git(dir, ~w(log -1 --format=%an)) == "Cockpit"
    assert commits(dir) == "3"
  end

  test "undo refuses a commit the cockpit did not make" do
    dir = new()
    head = git(dir, ~w(rev-parse HEAD))

    for sha <- [head, "not-a-sha", "0123456789abcdef"] do
      assert Write.undo(brain(dir), sha) == {:error, :not_cockpit}, sha
    end

    assert commits(dir) == "1"
  end

  test "undo refuses when the file changed since" do
    dir = new()
    {:ok, first} = Write.apply(brain(dir), append_line("- [ ] A"))

    {:ok, _} =
      Write.apply(brain(dir), fn tx ->
        text = String.replace(Tx.read(tx, @roadmap), "- [ ] A\n", "- [x] A changed\n")
        Tx.write(tx, @roadmap, text)
        {:ok, Change.new(@roadmap, "alpha", "edit", "A")}
      end)

    assert Write.undo(brain(dir), first.sha) == {:error, :cannot_undo}
    assert git(dir, ~w(status --porcelain)) == ""
  end

  test "a write that changes nothing makes no commit" do
    dir = new()

    {:ok, commit} =
      Write.apply(brain(dir), fn tx ->
        Tx.write(tx, @roadmap, Tx.read(tx, @roadmap))
        {:ok, Change.new(@roadmap, "alpha", "edit", "")}
      end)

    assert commit.sha == ""
    assert commits(dir) == "1"
  end

  test "a write never pushes" do
    dir = new()
    git(dir, ~w(remote add origin https://example.invalid/brain.git))
    git(dir, ~w(remote set-url --push origin no-push://never))
    {:ok, _} = Write.apply(brain(dir), append_line("- [ ] Local"))
    assert git(dir, ~w(status -sb)) =~ "main"
    refute git(dir, ~w(branch -r)) =~ "origin/main"
  end

  test "subscribers hear about every commit" do
    dir = new()
    Phoenix.PubSub.subscribe(Cockpit.PubSub, Cockpit.Events.topic())
    {:ok, commit} = Write.apply(brain(dir), append_line("- [ ] Hear me"))
    sha = commit.sha
    assert_receive {:brain_changed, %{sha: ^sha}}
  end

  test "concurrent writers are serialized: every write lands, one commit each" do
    dir = new()
    brain = brain(dir)
    lines = for i <- 1..16, do: "- [ ] Concurrent #{i}"

    results =
      lines
      |> Enum.map(fn line ->
        Task.async(fn ->
          Write.apply(brain, fn tx ->
            text = Tx.read(tx, @roadmap)
            # widen the read-modify-write window so a lock that excludes nobody shows
            Process.sleep(5)
            Tx.write(tx, @roadmap, text <> line <> "\n")
            {:ok, Change.new(@roadmap, "alpha", "add", line)}
          end)
        end)
      end)
      |> Task.await_many(30_000)

    assert Enum.all?(results, &match?({:ok, %{sha: <<_::binary-size(40)>>}}, &1)),
           inspect(Enum.reject(results, &match?({:ok, _}, &1)))

    assert commits(dir) == "17"
    roadmap = read(dir, @roadmap)
    assert Enum.all?(lines, &String.contains?(roadmap, &1 <> "\n"))
    assert git(dir, ~w(status --porcelain)) == ""
  end

  test "concurrent writes and undos are serialized" do
    dir = new()
    brain = brain(dir)

    {:ok, first} = Write.apply(brain, append_line("- [ ] To undo"))

    results =
      [Task.async(fn -> Write.undo(brain, first.sha) end)] ++
        for i <- 1..10 do
          Task.async(fn ->
            Write.apply(brain, fn tx ->
              rel = "projects/alpha/notes-#{i}.md"
              Tx.write(tx, rel, "note #{i}\n")
              Process.sleep(5)
              {:ok, Change.new(rel, "alpha", "add", "note #{i}")}
            end)
          end)
        end

    results = Task.await_many(results, 30_000)
    assert Enum.all?(results, &match?({:ok, _}, &1)), inspect(results)
    assert commits(dir) == "13"
    refute read(dir, @roadmap) =~ "To undo"
    assert git(dir, ~w(status --porcelain)) == ""
  end
end
