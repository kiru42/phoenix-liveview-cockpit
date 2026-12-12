defmodule Cockpit.Access.ConfigTest do
  use ExUnit.Case, async: true

  alias Cockpit.Access.Config

  @ok %{
    env: :prod,
    ip: {127, 0, 0, 1},
    team_domain: "https://team.cloudflareaccess.com",
    aud: "abc",
    allowed_emails: "owner@example.com",
    dev_bypass: "false"
  }

  test "production needs the team domain (https) and the aud" do
    assert {:ok, %Config{dev_bypass: false, team_domain: "https://team.cloudflareaccess.com"}} =
             Config.validate(@ok)

    assert {:ok, %Config{team_domain: "https://team.cloudflareaccess.com"}} =
             Config.validate(%{@ok | team_domain: "https://team.cloudflareaccess.com/"})

    assert {:error, msg} = Config.validate(%{@ok | team_domain: nil})
    assert msg =~ "ACCESS_TEAM_DOMAIN"
    assert {:error, msg} = Config.validate(%{@ok | aud: ""})
    assert msg =~ "ACCESS_AUD"
    assert {:error, _} = Config.validate(%{@ok | team_domain: "http://team.cloudflareaccess.com"})
  end

  test "the error never shows the aud" do
    {:error, msg} = Config.validate(%{@ok | team_domain: nil, aud: "secret-aud-value"})
    refute msg =~ "secret-aud-value"
  end

  test "emails default to the owner's and are lower-cased" do
    {:ok, config} = Config.validate(%{@ok | allowed_emails: nil})
    assert config.allowed_emails == ["owner@example.com"]
    {:ok, config} = Config.validate(%{@ok | allowed_emails: " A@B.fr, c@d.fr "})
    assert config.allowed_emails == ["a@b.fr", "c@d.fr"]
  end

  test "the dev bypass is allowed only in dev on 127.0.0.1" do
    dev = %{@ok | env: :dev, team_domain: nil, aud: nil, dev_bypass: "true"}
    assert {:ok, %Config{dev_bypass: true}} = Config.validate(dev)
    assert {:error, msg} = Config.validate(%{dev | ip: {0, 0, 0, 0}})
    assert msg =~ "ACCESS_DEV_BYPASS"
    assert {:error, _} = Config.validate(%{dev | env: :prod})
    assert {:error, _} = Config.validate(%{dev | env: :test})
    # without the bypass, dev needs the team too
    assert {:error, _} = Config.validate(%{dev | dev_bypass: nil})
  end
end
