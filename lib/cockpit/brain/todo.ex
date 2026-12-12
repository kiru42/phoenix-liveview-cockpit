defmodule Cockpit.Brain.Todo do
  @moduledoc "An open todo read from a Roadmap.md line."
  defstruct text: "",
            due: "",
            due_label: "",
            est: "",
            est_label: "",
            goal: "",
            folder: "",
            folder_title: "",
            file: "",
            # `<file>#<line index>` and the line's hash name the line a write is about
            id: "",
            hash: "",
            plan: "",
            doing: false,
            repeat: "",
            planned: "",
            prio: "",
            goals: [],
            meta: false
end
