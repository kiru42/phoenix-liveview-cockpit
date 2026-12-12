defmodule Cockpit.Events do
  @moduledoc "Brain changes broadcast to every open page (PubSub topic `brain`)."

  @topic "brain"

  def topic, do: @topic

  def subscribe, do: Phoenix.PubSub.subscribe(Cockpit.PubSub, @topic)

  @doc "Tells every subscriber the brain at `commit.root` has a new commit."
  def brain_changed(commit),
    do: Phoenix.PubSub.broadcast(Cockpit.PubSub, @topic, {:brain_changed, commit})
end
