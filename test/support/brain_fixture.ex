defmodule Cockpit.BrainFixture do
  @moduledoc "The fixture brain under test/fixtures/brain (never the real brain)."

  def path, do: Path.expand("../fixtures/brain", __DIR__)

  def brain(show_private \\ false), do: Cockpit.Brain.new(path(), show_private)
end
