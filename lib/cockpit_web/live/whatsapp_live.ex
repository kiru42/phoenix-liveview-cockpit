defmodule CockpitWeb.WhatsAppLive do
  @moduledoc """
  WhatsApp: the inbox (read only), drafts, a draft proposed by « Demander au brain », sending on click only.
  Only the fake client exists: in production the page says « Non lié » and nothing can be sent. New messages show up
  live (PubSub). Message texts stay in the connector's own SQLite file: never the brain, git or logs.
  """
  use CockpitWeb, :live_view

  alias Cockpit.{Ask, WhatsApp}
  alias Cockpit.WhatsApp.Inbox

  @draft_system "Tu rédiges un brouillon de réponse WhatsApp pour le propriétaire : en français, court, naturel, au ton de la conversation. Réponds seulement par le texte du message, sans guillemets."

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Phoenix.PubSub.subscribe(Cockpit.PubSub, WhatsApp.topic())
    {:ok, assign(socket, page_title: "WhatsApp", nav: :whatsapp, chat: nil, auto_reply: false)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply, socket |> assign(chat: params["chat"]) |> load()}
  end

  def load(socket) do
    status = WhatsApp.status()
    on = status.state != "disabled"
    chat = socket.assigns.chat

    assign(socket,
      status: status,
      chats: if(on, do: Inbox.chats(), else: []),
      messages: if(on and chat, do: Inbox.messages(chat), else: []),
      draft: if(on and chat, do: Inbox.draft(chat), else: "")
    )
  end

  @impl true
  def handle_info({:whatsapp_message, _chat}, socket), do: {:noreply, load(socket)}
  def handle_info(_other, socket), do: {:noreply, socket}

  @impl true
  def handle_event("save-draft", %{"chat" => chat, "text" => text}, socket) do
    if WhatsApp.status().state == "disabled" do
      {:noreply, put_flash(socket, :error, "WhatsApp n'est pas lié sur cette instance.")}
    else
      Inbox.save_draft(chat, String.slice(text, 0, 4000))
      {:noreply, socket |> put_flash(:info, "Brouillon gardé.") |> load()}
    end
  end

  def handle_event("typing", %{"text" => text}, socket),
    do: {:noreply, assign(socket, typed: text)}

  def handle_event("keep", _params, socket) do
    handle_event(
      "save-draft",
      %{"chat" => socket.assigns.chat, "text" => socket.assigns[:typed] || socket.assigns.draft},
      socket
    )
  end

  def handle_event("suggest", %{"chat" => chat}, socket) do
    messages = if WhatsApp.status().state == "disabled", do: [], else: Inbox.messages(chat)

    cond do
      WhatsApp.status().state == "disabled" ->
        {:noreply, put_flash(socket, :error, "WhatsApp n'est pas lié sur cette instance.")}

      not Ask.configured?() ->
        {:noreply,
         put_flash(socket, :error, "Demander au brain n'est pas branché sur cette instance.")}

      messages == [] ->
        {:noreply, put_flash(socket, :error, "Cette conversation est vide.")}

      true ->
        suggest(socket, chat, messages)
    end
  end

  # Sends a message: only from the owner's click on « Envoyer ».
  def handle_event("send", %{"chat" => chat, "text" => text}, socket) do
    socket =
      cond do
        WhatsApp.status().state == "disabled" ->
          put_flash(
            socket,
            :error,
            "WhatsApp n'est pas lié sur cette instance : rien n'est parti."
          )

        match?({:ok, _}, Inbox.send_message(chat, String.slice(text, 0, 4000))) ->
          put_flash(socket, :info, "Message envoyé.")

        true ->
          put_flash(socket, :error, "Le message n'est pas parti : WhatsApp n'est pas connecté.")
      end

    {:noreply, load(socket)}
  end

  # Proposes a draft through « Demander au brain », under the same hourly limit and monthly cap; only kept, never sent.
  defp suggest(socket, chat, messages) do
    case Ask.budget() do
      {:refused, reason} ->
        {:noreply, put_flash(socket, :error, reason)}

      :ok ->
        conversation =
          messages
          |> Enum.take(-20)
          |> Enum.map_join(&"#{if &1.from_me, do: "Moi", else: "Eux"} : #{&1.text}\n")

        case Ask.complete(Ask.engine(), @draft_system, conversation) do
          {:ok, reply} ->
            Ask.spend(reply.cost_usd)
            Inbox.save_draft(chat, String.trim(reply.text))

            {:noreply,
             socket |> put_flash(:info, "Brouillon proposé : relis-le avant d'envoyer.") |> load()}

          _ ->
            {:noreply,
             put_flash(socket, :error, "Aucun moteur n'a pu répondre. Réessaie dans un moment.")}
        end
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <h1 class="page-title">WhatsApp</h1>
      <p
        id="status"
        class={["load-bar mt-4", @status.state != "connected" && "level-high"]}
        data-state={@status.state}
      >
        {@status.label}
      </p>
      <p class="muted mt-2">
        Aucune réponse automatique : un message ne part que sur ton clic « Envoyer ».
      </p>

      <div :if={@status.state != "disabled"} class="wa mt-6">
        <ul id="chats" class="space-y-2">
          <li :for={chat <- @chats} class={["todo-card", chat.jid == @chat && "is-today"]}>
            <.link
              patch={"/whatsapp?" <> URI.encode_query(chat: chat.jid)}
              class="todo-text font-semibold"
            >{chat.name}</.link>
            <span class="muted text-sm">{chat.last}</span>
          </li>
        </ul>

        <section :if={@chat} id="conversation" class="mt-6">
          <ol id="messages" class="space-y-2">
            <li
              :for={m <- @messages}
              class={["bubble", m.from_me && "from-me"]}
              data-from-me={to_string(m.from_me)}
            >
              {m.text}
            </li>
          </ol>
          <form id="draft" phx-submit="send" phx-change="typing" class="todo-form mt-4">
            <input type="hidden" name="chat" value={@chat} />
            <label class="w-full">
              Brouillon <textarea name="text" class="field w-full" rows="3" maxlength="4000">{@draft}</textarea>
            </label>
            <button type="submit" class="btn btn-primary">Envoyer</button>
            <button type="button" class="btn" phx-click="keep">Garder le brouillon</button>
          </form>
          <div class="todo-actions mt-2">
            <button id="suggest" type="button" class="btn" phx-click="suggest" phx-value-chat={@chat}>Proposer un brouillon</button>
          </div>
        </section>
      </div>
    </Layouts.app>
    """
  end
end
