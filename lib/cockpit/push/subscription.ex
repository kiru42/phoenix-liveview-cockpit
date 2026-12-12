defmodule Cockpit.Push.Subscription do
  @moduledoc "A browser's push subscription (what its PushManager gives); the only push data kept, in SQLite."
  use Ecto.Schema
  import Ecto.Changeset

  schema "push_subscriptions" do
    field :endpoint, :string
    field :endpoint_hash, :string
    field :p256dh, :string
    field :auth, :string
    timestamps(type: :utc_datetime)
  end

  def hash(endpoint), do: :crypto.hash(:sha256, endpoint) |> Base.encode16(case: :lower)

  def changeset(sub, attrs) do
    sub
    |> cast(attrs, [:endpoint, :p256dh, :auth])
    |> validate_required([:endpoint, :p256dh, :auth])
    |> validate_length(:endpoint, max: 2048)
    |> validate_length(:p256dh, max: 200)
    |> validate_length(:auth, max: 100)
    |> validate_format(:endpoint, ~r/^https:\/\//)
    |> then(&put_change(&1, :endpoint_hash, hash(get_field(&1, :endpoint) || "")))
  end
end
