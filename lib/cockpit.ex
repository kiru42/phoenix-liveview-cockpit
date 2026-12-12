defmodule Cockpit do
  @moduledoc """
  Cockpit keeps the contexts that define your domain
  and business logic.

  Contexts are also responsible for managing your data, regardless
  if it comes from the database, an external API or others.
  """

  @doc "The running release (`<date>-<sha>`, written by the deploy script into the release root), else \"dev\"."
  def version do
    with root when is_binary(root) <- System.get_env("RELEASE_ROOT"),
         {:ok, version} <- File.read(Path.join(root, "COCKPIT_VERSION")) do
      String.trim(version)
    else
      _ -> "dev"
    end
  end
end
