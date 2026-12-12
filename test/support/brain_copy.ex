defmodule Cockpit.BrainCopy do
  @moduledoc """
  A fresh git repository holding the fixture brain (one commit), for tests that write. `use_for_app/1` points the
  running app at it (application env: tests using it are `async: false`).
  """

  def new do
    dir =
      Path.join(System.tmp_dir!(), "cockpit-phoenix-brain-#{System.unique_integer([:positive])}")

    File.rm_rf!(dir)
    File.cp_r!(Cockpit.BrainFixture.path(), dir)
    git(dir, ~w(init -q -b main))
    git(dir, ~w(add -A))

    git(
      dir,
      ~w(-c user.name=Agent -c user.email=agent@example.com -c commit.gpgsign=false commit -q -m fixture)
    )

    ExUnit.Callbacks.on_exit(fn -> File.rm_rf!(dir) end)
    dir
  end

  def brain(dir, show_private \\ false), do: Cockpit.Brain.new(dir, show_private)

  @doc "Points the app's configured brain at `dir` for the current test."
  def use_for_app(dir) do
    old = Application.fetch_env!(:cockpit, :brain)
    Application.put_env(:cockpit, :brain, Keyword.put(old, :path, dir))
    ExUnit.Callbacks.on_exit(fn -> Application.put_env(:cockpit, :brain, old) end)
    dir
  end

  def git(dir, args) do
    {out, 0} = System.cmd("git", ["-C", dir | args], stderr_to_stdout: true)
    String.trim(out)
  end

  def read(dir, rel), do: File.read!(Path.join(dir, rel))
  def commits(dir), do: git(dir, ~w(rev-list --count HEAD))
  def subject(dir), do: git(dir, ~w(log -1 --format=%s))
end
