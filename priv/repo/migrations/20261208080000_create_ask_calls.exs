defmodule Cockpit.Repo.Migrations.CreateAskCalls do
  use Ecto.Migration

  # « Demander au brain »: one row per engine call (hourly limit, month's spend). Never the question nor the answer.
  def change do
    create table(:ask_calls) do
      add :at, :utc_datetime, null: false
      add :cost_micro, :integer, null: false, default: 0
    end

    create index(:ask_calls, [:at])
  end
end
