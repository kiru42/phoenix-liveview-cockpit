defmodule CockpitWeb.RewardsLive do
  @moduledoc "« Récompenses »: the balance, Karma, the reward lists' items with their price, the Karma tiers."
  use CockpitWeb, :live_view

  alias Cockpit.{Brain, Clock}
  alias Cockpit.Brain.Rewards

  @impl true
  def mount(_params, _session, socket),
    do: {:ok, socket |> assign(page_title: "Récompenses", nav: :rewards) |> load()}

  def load(socket) do
    brain = Brain.configured()
    today = Clock.today()
    wallet = Rewards.wallet(brain, today)
    reward_lists = brain |> Rewards.lists() |> Enum.filter(& &1.rewards)

    tiers =
      for list <- reward_lists,
          item <- list.items,
          item.karma != nil,
          do: Map.merge(item, %{list: list.name, file: list.file})

    lists =
      for list <- reward_lists,
          items = Enum.filter(list.items, &(&1.karma == nil and not &1.done)),
          items != [],
          do: %{list | items: items}

    assign(socket, today: today, wallet: wallet, lists: lists, tiers: tiers)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <h1 class="page-title">{t("Récompenses")}</h1>
      <div id="wallet" class="week-strip mt-4">
        <div class="day-chip">
          <span class="muted">{t("Solde")}</span><span id="balance" class="load-figure">{@wallet.balance}</span>
        </div>
        <div class="day-chip">
          <span class="muted">{t("Karma")}</span><span id="karma" class="load-figure">{@wallet.karma}</span>
        </div>
        <div class="day-chip">
          <span class="muted">{t("Aujourd'hui")}</span><span class="load-figure">+{@wallet.today}</span>
        </div>
        <div class="day-chip">
          <span class="muted">{t("30 jours")}</span><span class="load-figure">+{@wallet.last30}</span>
        </div>
      </div>

      <section :for={{list, i} <- Enum.with_index(@lists)} id={"rewards-#{i}"} class="mt-8">
        <h2 class="section-title">{list.name}</h2>
        <ul class="mt-3 space-y-2">
          <li :for={item <- list.items} class="todo-card">
            <span class="todo-text">{item.text}</span>
            <span class="todo-meta">
              <span :if={item.price} class="pill">{item.price} pts</span>
              <span :if={item.horizon != ""} class="muted">{item.horizon}</span>
            </span>
            <.exchange
              :if={item.price && item.price > 0}
              list={list}
              item={item}
              balance={@wallet.balance}
            />
          </li>
        </ul>
      </section>

      <section class="mt-8" aria-labelledby="tiers-title">
        <h2 id="tiers-title" class="section-title">{t("Paliers de Karma")}</h2>
        <ul id="tiers" class="mt-3 space-y-2">
          <li :for={tier <- @tiers} class={["todo-card", tier.done && "is-done"]}>
            <span class="todo-text">{tier.text}</span>
            <span class="todo-meta"><span class="pill">{tier.karma} Karma</span><span class="muted">{tier.list}</span></span>
          </li>
        </ul>
      </section>

      <section class="mt-8" aria-labelledby="recent-title">
        <h2 id="recent-title" class="section-title">{t("Cette semaine")}</h2>
        <ul id="recent" class="mt-3 space-y-1">
          <li :for={e <- @wallet.recent}>+{e.pts} · {e.text} <span class="muted">{e.date}</span></li>
        </ul>
      </section>
    </Layouts.app>
    """
  end

  attr :list, :map, required: true
  attr :item, :map, required: true
  attr :balance, :integer, required: true

  defp exchange(assigns) do
    ~H"""
    <div class="todo-actions">
      <button
        type="button"
        class="btn btn-primary"
        phx-click="redeem"
        phx-value-file={@list.file}
        phx-value-n={@item.n}
        phx-value-item={@item.text}
        disabled={@balance < @item.price}
        data-confirm={"Échanger #{@item.price} points contre « #{@item.text} » ?"}
      >
        {t("Échanger")}
      </button>
    </div>
    """
  end

  @impl true
  def handle_event("redeem", %{"file" => file, "n" => n, "item" => item}, socket) do
    n =
      case Integer.parse(n) do
        {n, ""} when n >= 0 -> n
        _ -> -1
      end

    {outcome, message} =
      case n >= 0 && Rewards.redeem(Brain.configured(), file, n, item, socket.assigns.today) do
        {:ok, r} -> {{:ok, r.commit}, "Échangé : #{r.text} (-#{r.price} pts)"}
        {:error, reason} -> {{:error, reason}, ""}
        false -> {{:error, :stale}, ""}
      end

    {:noreply, socket |> CockpitWeb.Writes.done(outcome, message) |> load()}
  end
end
