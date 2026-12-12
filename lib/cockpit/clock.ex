defmodule Cockpit.Clock do
  @moduledoc "Now, frozen in tests through `Application.put_env(:cockpit, :now, ~U[...])`."

  def now, do: Application.get_env(:cockpit, :now) || DateTime.utc_now()

  def today, do: Cockpit.Brain.today(now())
end
