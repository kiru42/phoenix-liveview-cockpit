defmodule Cockpit.Brain.Folder do
  @moduledoc "An area or a project of the brain (a folder with an About.md)."
  defstruct [:path, :kind, :title, :summary, :status, open: 0]
end
