defmodule CockpitWeb.Router do
  use CockpitWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {CockpitWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers, %{"x-frame-options" => "DENY"}
    plug CockpitWeb.Plugs.Preferences
  end

  scope "/", CockpitWeb do
    pipe_through :browser

    post "/settings/language", PreferencesController, :language
    post "/settings/theme", PreferencesController, :theme

    live_session :default,
      session: {CockpitWeb.AccessHook, :session, []},
      on_mount: [{CockpitWeb.AccessHook, :default}, CockpitWeb.Writes] do
      live "/", TodosLive
      live "/today", TodayLive
      live "/week", WeekLive
      live "/routines", RoutinesLive
      live "/goals", GoalsLive
      live "/rewards", RewardsLive
      live "/lists", ListsLive
      live "/bookmarks", BookmarksLive
      live "/review", ReviewLive
      live "/ask", AskLive
      live "/settings", SettingsLive
      live "/whatsapp", WhatsAppLive
      live "/brain", BrainHomeLive
      live "/brain/tree", BrainTreeLive
      live "/brain/search", BrainSearchLive
      live "/brain/map", BrainMapLive
      live "/folders", FoldersLive
      live "/notes", NoteLive
    end
  end
end
