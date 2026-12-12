defmodule Cockpit.WhatsApp do
  @moduledoc """
  cockpit-phoenix's WhatsApp connector: a `Cockpit.WhatsApp.Client` behaviour, an inbox kept in its own SQLite
  file (never the brain, never git), drafts, and sending only on the owner's click. No auto-reply. No real client exists:
  no Elixir library is mature for WhatsApp Web and the owner is at the 4-linked-devices limit, so nothing links, pairs or shows
  a QR. Only `Cockpit.WhatsApp.Fake` (fictional chats) runs, in tests and in dev; production stays disabled. Logs
  carry ids and counts only, never a message text.

  Settings: `:cockpit, :whatsapp, client: nil | :fake, dir: path`. `:fake` is refused in production.
  """

  alias Cockpit.WhatsApp.Inbox

  def settings, do: Application.get_env(:cockpit, :whatsapp, [])

  @doc "Whether this instance runs a connector (only the fake one, outside production)."
  def enabled?,
    do: Keyword.get(settings(), :client) == :fake and Application.get_env(:cockpit, :env) != :prod

  @doc "The inbox's child spec when enabled (started by the application), else none."
  def children do
    if enabled?(),
      do: [
        {Inbox, dir: Keyword.fetch!(settings(), :dir), client: Cockpit.WhatsApp.Fake, demo: true}
      ],
      else: []
  end

  @doc "`%{state, label}` for the page."
  def status do
    cond do
      not enabled?() or Process.whereis(Inbox) == nil ->
        %{
          state: "disabled",
          label:
            "Non lié — aucune liaison WhatsApp sur cette instance (décision à prendre par le propriétaire)"
        }

      not Inbox.connected?() ->
        %{state: "offline", label: "Non connecté : aucun appareil lié ou WhatsApp injoignable"}

      true ->
        %{state: "connected", label: "Connecté (client factice, conversations fictives)"}
    end
  end

  def topic, do: "whatsapp"
end

defmodule Cockpit.WhatsApp.Client do
  @moduledoc """
  A WhatsApp session. `connect/1` never links a new device (no QR, no pairing); incoming messages are sent to the
  inbox process as `{:whatsapp, {:message, map}}` or `{:whatsapp, :logged_out}`; `send_message/3` is called only from
  a click.
  """
  @callback start_link(inbox :: pid()) :: {:ok, pid()} | {:error, term()}
  @callback connect(client :: pid()) :: :ok | {:error, :not_linked | :not_connected}
  @callback send_message(client :: pid(), chat :: String.t(), text :: String.t()) ::
              {:ok, String.t()} | {:error, term()}
  @callback logout(client :: pid()) :: :ok
end

defmodule Cockpit.WhatsApp.Fake do
  @moduledoc "A client for tests and the dev demo: fictional messages pushed by `receive_message/2`, sends recorded, no network."
  @behaviour Cockpit.WhatsApp.Client
  use Agent

  @impl true
  def start_link(inbox),
    do: Agent.start_link(fn -> %{inbox: inbox, connected: false, sent: []} end)

  @impl true
  def connect(client), do: Agent.update(client, &%{&1 | connected: true})

  @impl true
  def send_message(client, chat, text) do
    Agent.get_and_update(client, fn
      %{connected: false} = state ->
        {{:error, :not_connected}, state}

      state ->
        id = "fake-#{length(state.sent) + 1}"
        {{:ok, id}, %{state | sent: state.sent ++ [%{id: id, chat: chat, text: text}]}}
    end)
  end

  @impl true
  def logout(client) do
    Agent.update(client, &%{&1 | connected: false})
    send(Agent.get(client, & &1.inbox), {:whatsapp, :logged_out})
    :ok
  end

  def sent(client), do: Agent.get(client, & &1.sent)

  @doc "Delivers a fictional incoming message to the inbox."
  def receive_message(client, message),
    do: send(Agent.get(client, & &1.inbox), {:whatsapp, {:message, message}})

  @doc "Fills the inbox with fictional conversations (tests and the dev demo only); how many messages."
  def demo(client) do
    at = ~U[2026-12-07 08:00:00Z]

    messages = [
      {"demo-1", "10000000002@s.whatsapp.net", "Bob Fictif", "Tu as reçu le document ?", 0},
      {"demo-2", "10000000001@s.whatsapp.net", "Alice Exemple", "Salut ! On se voit demain ?",
       3600}
    ]

    for {id, chat, name, text, later} <- messages do
      receive_message(client, %{
        id: id,
        chat: chat,
        chat_name: name,
        sender: chat,
        from_me: false,
        text: text,
        at: DateTime.add(at, later)
      })
    end

    length(messages)
  end
end

defmodule Cockpit.WhatsApp.Inbox do
  @moduledoc """
  Keeps the messages of a client in its own SQLite file (`dir/messages.db`, dir 0700, file 0600) and sends only when
  asked. One process: the file is opened once; every new message is broadcast on PubSub `whatsapp` (the page updates
  live).
  """
  use GenServer
  require Logger

  alias Exqlite.Sqlite3

  @schema [
    "CREATE TABLE IF NOT EXISTS chats (jid TEXT PRIMARY KEY, name TEXT NOT NULL DEFAULT '', last_at INTEGER NOT NULL DEFAULT 0)",
    "CREATE TABLE IF NOT EXISTS messages (chat TEXT NOT NULL, id TEXT NOT NULL, sender TEXT NOT NULL DEFAULT '', from_me INTEGER NOT NULL DEFAULT 0, text TEXT NOT NULL DEFAULT '', at INTEGER NOT NULL, PRIMARY KEY (chat, id))",
    "CREATE INDEX IF NOT EXISTS messages_chat_at ON messages (chat, at)",
    "CREATE TABLE IF NOT EXISTS drafts (chat TEXT PRIMARY KEY, text TEXT NOT NULL, updated_at INTEGER NOT NULL)"
  ]

  def start_link(opts),
    do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))

  def connected?(inbox \\ __MODULE__), do: GenServer.call(inbox, :connected?)
  def chats(inbox \\ __MODULE__), do: GenServer.call(inbox, :chats)
  def messages(inbox \\ __MODULE__, chat), do: GenServer.call(inbox, {:messages, chat})
  def draft(inbox \\ __MODULE__, chat), do: GenServer.call(inbox, {:draft, chat})

  def save_draft(inbox \\ __MODULE__, chat, text),
    do: GenServer.call(inbox, {:save_draft, chat, text})

  def client(inbox \\ __MODULE__), do: GenServer.call(inbox, :client)

  @doc "Sends `text` to `chat` (only from the owner's click), stores it and clears the chat's draft."
  def send_message(inbox \\ __MODULE__, chat, text),
    do: GenServer.call(inbox, {:send, chat, text})

  @impl true
  def init(opts) do
    dir = Keyword.fetch!(opts, :dir)
    File.mkdir_p!(dir)
    File.chmod!(dir, 0o700)
    file = Path.join(dir, "messages.db")
    unless File.exists?(file), do: File.touch!(file)
    File.chmod!(file, 0o600)
    {:ok, db} = Sqlite3.open(file)
    :ok = Sqlite3.execute(db, "PRAGMA journal_mode=WAL")
    Enum.each(@schema, &(:ok = Sqlite3.execute(db, &1)))

    module = Keyword.fetch!(opts, :client)
    {:ok, client} = module.start_link(self())

    connected =
      case module.connect(client) do
        :ok ->
          Logger.info("whatsapp: connected")
          true

        {:error, reason} ->
          Logger.warning("whatsapp: not connected (#{reason})")
          false
      end

    if Keyword.get(opts, :demo, false) and function_exported?(module, :demo, 1),
      do: module.demo(client)

    {:ok, %{db: db, module: module, client: client, connected: connected}}
  end

  @impl true
  def handle_call(:connected?, _from, state), do: {:reply, state.connected, state}
  def handle_call(:client, _from, state), do: {:reply, state.client, state}

  def handle_call(:chats, _from, state) do
    rows =
      all(state.db, """
      SELECT c.jid, c.name, c.last_at,
        COALESCE((SELECT text FROM messages m WHERE m.chat = c.jid ORDER BY at DESC LIMIT 1), '')
      FROM chats c ORDER BY c.last_at DESC LIMIT 100
      """)

    chats =
      for [jid, name, at, last] <- rows,
          do: %{jid: jid, name: if(name == "", do: jid, else: name), last: last, at: instant(at)}

    {:reply, chats, state}
  end

  def handle_call({:messages, chat}, _from, state) do
    rows =
      all(
        state.db,
        "SELECT id, chat, sender, from_me, text, at FROM (SELECT * FROM messages WHERE chat = ?1 ORDER BY at DESC LIMIT 200) ORDER BY at",
        [chat]
      )

    messages =
      for [id, chat, sender, from_me, text, at] <- rows,
          do: %{
            id: id,
            chat: chat,
            sender: sender,
            from_me: from_me == 1,
            text: text,
            at: instant(at)
          }

    {:reply, messages, state}
  end

  def handle_call({:draft, chat}, _from, state) do
    text =
      case all(state.db, "SELECT text FROM drafts WHERE chat = ?1", [chat]) do
        [[text]] -> text
        _ -> ""
      end

    {:reply, text, state}
  end

  def handle_call({:save_draft, chat, text}, _from, state) do
    do_save_draft(state.db, chat, text)
    {:reply, :ok, state}
  end

  def handle_call({:send, chat, text}, _from, state) do
    cond do
      not state.connected ->
        {:reply, {:error, :not_connected}, state}

      String.trim(text) == "" ->
        {:reply, {:error, :empty}, state}

      true ->
        case state.module.send_message(state.client, chat, text) do
          {:ok, id} ->
            Logger.info("whatsapp: sent #{id}")

            store(state.db, %{
              id: id,
              chat: chat,
              chat_name: "",
              sender: "",
              from_me: true,
              text: text,
              at: nil
            })

            do_save_draft(state.db, chat, "")
            {:reply, {:ok, id}, state}

          {:error, reason} ->
            Logger.warning("whatsapp: send failed")
            {:reply, {:error, reason}, state}
        end
    end
  end

  @impl true
  def handle_info({:whatsapp, {:message, message}}, state) do
    store(state.db, message)
    {:noreply, state}
  end

  def handle_info({:whatsapp, :logged_out}, state) do
    Logger.warning("whatsapp: logged out")
    {:noreply, %{state | connected: false}}
  end

  @impl true
  def terminate(_reason, state), do: Sqlite3.close(state.db)

  defp do_save_draft(db, chat, "") do
    run(db, "DELETE FROM drafts WHERE chat = ?1", [chat])
  end

  defp do_save_draft(db, chat, text) do
    run(
      db,
      "INSERT INTO drafts (chat, text, updated_at) VALUES (?1, ?2, ?3) ON CONFLICT (chat) DO UPDATE SET text = excluded.text, updated_at = excluded.updated_at",
      [chat, text, System.os_time(:millisecond)]
    )

    Logger.info("whatsapp: draft saved (#{String.length(text)} chars)")
  end

  defp store(db, message) do
    at =
      if message.at,
        do: DateTime.to_unix(message.at, :millisecond),
        else: System.os_time(:millisecond)

    run(
      db,
      "INSERT OR IGNORE INTO messages (chat, id, sender, from_me, text, at) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
      [
        message.chat,
        message.id,
        message.sender || "",
        if(message.from_me, do: 1, else: 0),
        message.text,
        at
      ]
    )

    run(
      db,
      "INSERT INTO chats (jid, name, last_at) VALUES (?1, ?2, ?3) ON CONFLICT (jid) DO UPDATE SET name = CASE WHEN excluded.name <> '' THEN excluded.name ELSE chats.name END, last_at = MAX(chats.last_at, excluded.last_at)",
      [message.chat, message[:chat_name] || "", at]
    )

    Logger.info("whatsapp: message #{message.id} stored")

    Phoenix.PubSub.broadcast(
      Cockpit.PubSub,
      Cockpit.WhatsApp.topic(),
      {:whatsapp_message, message.chat}
    )
  end

  defp run(db, sql, args), do: all(db, sql, args) && :ok

  defp all(db, sql, args \\ []) do
    {:ok, statement} = Sqlite3.prepare(db, sql)

    try do
      :ok = Sqlite3.bind(statement, args)
      {:ok, rows} = Sqlite3.fetch_all(db, statement)
      rows
    after
      Sqlite3.release(db, statement)
    end
  end

  defp instant(ms) when is_integer(ms), do: DateTime.from_unix!(ms, :millisecond)
  defp instant(_), do: nil
end
