defmodule CockpitWeb.ConnCase do
  @moduledoc """
  This module defines the test case to be used by
  tests that require setting up a connection.

  Such tests rely on `Phoenix.ConnTest` and also
  import other functionality to make it easier
  to build common data structures and query the data layer.

  Finally, if the test case interacts with the database,
  we enable the SQL sandbox, so changes done to the database
  are reverted at the end of every test. If you are using
  PostgreSQL, you can even run database tests asynchronously
  by setting `use CockpitWeb.ConnCase, async: true`, although
  this option is not recommended for other databases.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      # The default endpoint for testing
      @endpoint CockpitWeb.Endpoint

      use CockpitWeb, :verified_routes

      # Import conveniences for testing with connections
      import Plug.Conn
      import Phoenix.ConnTest
      import CockpitWeb.ConnCase
    end
  end

  setup tags do
    Cockpit.DataCase.setup_sandbox(tags)
    # signed in through the fake Cloudflare Access team; tests of the gate build their own conn
    {:ok, conn: Cockpit.AccessTeam.sign_in(Phoenix.ConnTest.build_conn())}
  end
end
