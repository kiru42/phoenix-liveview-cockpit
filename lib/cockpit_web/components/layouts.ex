defmodule CockpitWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use CockpitWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  The cockpit shell: navigation (Todos, Domaines et projets) and the page.

      <Layouts.app flash={@flash} nav={:todos}>...</Layouts.app>
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :nav, :atom, default: nil, doc: "the active navigation item"
  attr :undo, :string, default: nil, doc: "the commit « Annuler » reverts after a write"
  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <header class="shell-header">
      <a href="/" class="brand">Cockpit <span class="muted">Phoenix</span></a>
      <nav aria-label="Navigation" class="shell-nav">
        <.link navigate={~p"/"} aria-current={@nav == :todos && "page"}>{t("Todos")}</.link>
        <.link navigate={~p"/today"} aria-current={@nav == :today && "page"}>{t("Aujourd'hui")}</.link>
        <.link navigate={~p"/week"} aria-current={@nav == :week && "page"}>{t("Semaine")}</.link>
        <.link navigate={~p"/routines"} aria-current={@nav == :routines && "page"}>{t("Routines")}</.link>
        <.link navigate={~p"/brain"} aria-current={@nav in [:brain, :folders] && "page"}>{t("Brain")}</.link>
        <.link navigate={~p"/review"} aria-current={@nav == :review && "page"}>{t("Revue")}</.link>
        <.link navigate={~p"/goals"} aria-current={@nav == :goals && "page"}>{t("Objectifs")}</.link>
        <.link navigate={~p"/rewards"} aria-current={@nav == :rewards && "page"}>{t("Récompenses")}</.link>
        <.link navigate={~p"/lists"} aria-current={@nav == :lists && "page"}>{t("Listes")}</.link>
        <.link navigate={~p"/bookmarks"} aria-current={@nav == :bookmarks && "page"}>{t("Favoris")}</.link>
        <.link navigate={~p"/ask"} aria-current={@nav == :ask && "page"}>{t("Demander")}</.link>
        <.link navigate={~p"/whatsapp"} aria-current={@nav == :whatsapp && "page"}>WhatsApp</.link>
        <.link navigate={~p"/settings"} aria-current={@nav == :settings && "page"}>{t("Réglages")}</.link>
      </nav>
    </header>

    <main class="px-4 py-8 sm:px-6 lg:px-8">
      <div class="mx-auto max-w-3xl">
        {render_slot(@inner_block)}
      </div>
    </main>

    <.flash_group flash={@flash} />
    <div id="outbox" phx-hook="Outbox" hidden></div>
    <div :if={@undo} id="undo-bar" class="undo-bar" role="status">
      <button type="button" id="undo" phx-click="undo" phx-value-sha={@undo} class="btn-undo">
        Annuler
      </button>
    </div>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title="Connexion perdue"
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {"Reconnexion…"}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title="Le serveur ne répond pas"
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {"Reconnexion…"}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end
end
