defmodule Cockpit.Repo.Migrations.CreatePushSubscriptionsAndJobRuns do
  use Ecto.Migration

  def change do
    create table(:push_subscriptions) do
      add :endpoint, :text, null: false
      add :endpoint_hash, :string, null: false
      add :p256dh, :string, null: false
      add :auth, :string, null: false
      timestamps(type: :utc_datetime)
    end

    create unique_index(:push_subscriptions, [:endpoint_hash])

    # one row per job and day it ran (the evening recap goes once a day, even across restarts)
    create table(:job_runs, primary_key: false) do
      add :name, :string, primary_key: true
      add :day, :string, primary_key: true
      add :result, :string
    end
  end
end
