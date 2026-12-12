defmodule CockpitWeb.SettingsLive do
  @moduledoc """
  « Réglages »: notifications on this device (Web Push, own VAPID keys; a test only on a click), the agenda's state.
  """
  use CockpitWeb, :live_view

  alias Cockpit.Push

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket |> assign(page_title: "Réglages", nav: :settings, vapid: Push.keys().public) |> load()}
  end

  def load(socket) do
    calendar = Cockpit.Calendar.source()
    socket = assign(socket, palettes: CockpitWeb.Palettes.all())
    assign(socket, subscriptions: Push.count(), calendar: calendar && calendar.name())
  end

  @impl true
  def handle_event("push-subscribe", params, socket) do
    case Push.subscribe(params) do
      {:ok, _} ->
        {:noreply,
         socket |> put_flash(:info, "Notifications activées sur cet appareil.") |> load()}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Cet abonnement n'est pas valide.")}
    end
  end

  def handle_event("push-unsubscribe", %{"endpoint" => endpoint}, socket) do
    Push.unsubscribe(endpoint)

    {:noreply,
     socket |> put_flash(:info, "Notifications désactivées sur cet appareil.") |> load()}
  end

  def handle_event("push-unsupported", _params, socket),
    do:
      {:noreply,
       put_flash(socket, :error, "Ce navigateur ne sait pas recevoir de notifications.")}

  def handle_event("push-test", _params, socket) do
    push = %{
      title: "Cockpit Phoenix",
      body: "Notification de test.",
      url: "/settings",
      tag: "test"
    }

    socket =
      case Push.send_all(push) do
        {sent, _} when sent > 0 -> put_flash(socket, :info, "Notification de test envoyée.")
        _ -> put_flash(socket, :error, "La notification de test n'est pas partie.")
      end

    {:noreply, load(socket)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <h1 class="page-title">{t("Réglages")}</h1>

      <section class="mt-6" aria-labelledby="push-title">
        <h2 id="push-title" class="section-title">{t("Notifications")}</h2>
        <p class="muted mt-1">
          Le récap du soir part à 21 h vers les appareils abonnés à cette instance.
        </p>
        <p id="subscriptions" class="mt-2">
          {CockpitWeb.Format.count(@subscriptions, "appareil abonné", "appareils abonnés")}
        </p>
        <div id="push" phx-hook="Push" data-key={@vapid} class="todo-actions mt-3">
          <button type="button" class="btn btn-primary" data-push="on">{t("Activer sur cet appareil")}</button>
          <button type="button" class="btn" data-push="off">{t("Désactiver sur cet appareil")}</button>
          <button :if={@subscriptions > 0} type="button" class="btn" phx-click="push-test">{t(
            "Envoyer un test"
          )}</button>
        </div>
      </section>

      <section class="mt-8" aria-labelledby="lang-title">
        <h2 id="lang-title" class="section-title">{t("Langue")}</h2>
        <.form
          for={%{}}
          as={:lang}
          id="language"
          action={~p"/settings/language"}
          method="post"
          class="todo-form mt-3"
        >
          <select name="lang" class="field" aria-label={t("Langue")}>
            <option value="fr" selected={@lang == "fr"}>Français</option>
            <option value="en" selected={@lang == "en"}>English</option>
          </select>
          <button type="submit" class="btn">{t("Changer")}</button>
        </.form>
      </section>

      <section class="mt-8" aria-labelledby="theme-title">
        <h2 id="theme-title" class="section-title">{t("Palette")}</h2>
        <.form
          for={%{}}
          as={:theme}
          id="theme"
          action={~p"/settings/theme"}
          method="post"
          class="todo-form mt-3"
        >
          <label>
            {t("Palette")}
            <select name="palette" class="field">
              <option :for={p <- @palettes} value={p.id}>{p.name} — {p.line}</option>
            </select>
          </label>
          <label>
            {t("Palette de nuit")}
            <select name="night" class="field">
              <option :for={p <- Enum.filter(@palettes, & &1.dark)} value={p.id}>{p.name}</option>
            </select>
          </label>
          <label class="flex-row items-center gap-2">
            <input type="checkbox" name="follow" value="1" checked /> {t("Suivre le système")}
          </label>
          <button type="submit" class="btn">{t("Changer")}</button>
        </.form>
      </section>

      <section class="mt-8" aria-labelledby="calendar-title">
        <h2 id="calendar-title" class="section-title">{t("Agenda")}</h2>
        <p :if={!@calendar} id="calendar" class="mt-2">
          Agenda Google non branché : cette instance n'a pas d'accès à ton agenda, la charge ne compte donc pas de temps
          d'agenda. Rien n'est jamais écrit dans un agenda.
        </p>
        <p :if={@calendar} id="calendar" class="mt-2">
          Agenda branché ({@calendar}), en lecture seule.
        </p>
      </section>
    </Layouts.app>
    """
  end
end
