defmodule Cockpit.Access.Config do
  @moduledoc """
  Cloudflare Access settings, checked at boot: the app refuses to start without `ACCESS_TEAM_DOMAIN` (https) and
  `ACCESS_AUD`, unless `ACCESS_DEV_BYPASS=true` in dev bound to 127.0.0.1. Error messages never show the aud.
  """

  defstruct team_domain: nil, aud: nil, allowed_emails: ["owner@example.com"], dev_bypass: false

  @default_emails "owner@example.com"

  @doc "The validated settings of this run (stored by `load!/0` at boot)."
  def current, do: :persistent_term.get(__MODULE__)

  @doc "Validates the configured settings and stores them; raises (the app does not start) when they are wrong."
  def load! do
    raw =
      :cockpit
      |> Application.get_env(:access, [])
      |> Map.new()
      |> Map.merge(%{
        env: Application.fetch_env!(:cockpit, :env),
        ip: :cockpit |> Application.get_env(CockpitWeb.Endpoint, []) |> get_in([:http, :ip])
      })

    case validate(raw) do
      {:ok, config} ->
        :persistent_term.put(__MODULE__, config)
        config

      {:error, message} ->
        raise ArgumentError, "Cloudflare Access: " <> message
    end
  end

  def validate(raw) do
    bypass = raw[:dev_bypass] in ["true", true]
    emails = parse_emails(raw[:allowed_emails])

    cond do
      bypass and (raw[:env] != :dev or raw[:ip] != {127, 0, 0, 1}) ->
        {:error, "ACCESS_DEV_BYPASS=true is only allowed with MIX_ENV=dev bound to 127.0.0.1"}

      bypass ->
        {:ok, %__MODULE__{dev_bypass: true, allowed_emails: emails}}

      blank?(raw[:team_domain]) ->
        {:error, "ACCESS_TEAM_DOMAIN is missing (https://<team>.cloudflareaccess.com)"}

      not String.starts_with?(raw[:team_domain], "https://") ->
        {:error, "ACCESS_TEAM_DOMAIN must start with https://"}

      blank?(raw[:aud]) ->
        {:error, "ACCESS_AUD is missing"}

      emails == [] ->
        {:error, "ACCESS_ALLOWED_EMAILS is empty"}

      true ->
        {:ok,
         %__MODULE__{
           team_domain: String.trim_trailing(String.trim(raw[:team_domain]), "/"),
           aud: String.trim(raw[:aud]),
           allowed_emails: emails
         }}
    end
  end

  defp parse_emails(value) when value in [nil, ""], do: parse_emails(@default_emails)

  defp parse_emails(value) do
    value
    |> String.split(",")
    |> Enum.map(&(&1 |> String.trim() |> String.downcase()))
    |> Enum.reject(&(&1 == ""))
  end

  defp blank?(value), do: not is_binary(value) or String.trim(value) == ""
end
