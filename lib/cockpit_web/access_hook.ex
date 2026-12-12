defmodule CockpitWeb.AccessHook do
  @moduledoc """
  Second lock for LiveViews: a LiveView mounts only with the Access email the gate verified on the HTTP request,
  signed into its session (`session/1`). The websocket itself went through the gate on upgrade.
  """
  import Phoenix.Component, only: [assign: 3]

  @doc "Extra LiveView session from the verified request (`live_session ..., session: {__MODULE__, :session, []}`)."
  def session(conn),
    do: %{"access_email" => conn.assigns[:access_email], "lang" => conn.assigns[:lang] || "fr"}

  def on_mount(:default, _params, %{"access_email" => email} = session, socket)
      when is_binary(email) do
    lang = CockpitWeb.I18n.known(session["lang"])
    CockpitWeb.I18n.put_lang(lang)
    {:cont, socket |> assign(:access_email, email) |> assign(:lang, lang)}
  end

  # back to an HTTP load, where the gate answers 403 without a token
  def on_mount(:default, _params, _session, socket),
    do: {:halt, Phoenix.LiveView.redirect(socket, to: "/")}
end
