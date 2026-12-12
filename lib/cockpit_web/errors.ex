defmodule CockpitWeb.NotFoundError do
  @moduledoc "Rendered as a plain 404 (private or missing note)."
  defexception message: "not found", plug_status: 404
end

defmodule CockpitWeb.BadRequestError do
  @moduledoc "Rendered as a plain 400."
  defexception message: "bad request", plug_status: 400
end
