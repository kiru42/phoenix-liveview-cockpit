defmodule Cockpit.Ask do
  @moduledoc """
  Answers a question from the brain's passages through an LLM engine. The engine is configured or not
  (`:cockpit, :ask, engine:`): the Claude API when a key file is given (`ASK_CLAUDE_KEY_FILE`, read at call time,
  never logged), `{:fake, text}` in tests, none otherwise (the page then says it is not set up). Never writes the brain.
  The hourly limit and the month's spend live in SQLite (`ask_calls`).
  """

  import Ecto.Query
  alias Cockpit.Brain.{Ask, Library}
  alias Cockpit.Repo

  defp settings, do: Application.get_env(:cockpit, :ask, [])
  def engine, do: Keyword.get(settings(), :engine)
  def configured?, do: engine() != nil
  def per_hour, do: Keyword.get(settings(), :per_hour, 20)
  def cap_usd, do: Keyword.get(settings(), :cap_cents, 500) / 100

  @doc "Finds the passages, asks the engine, keeps only the citations of real passages."
  def ask(nil, _library, _question), do: {:error, :not_configured}

  def ask(engine, %Library{} = library, question) do
    case Ask.passages(library, Ask.question_words(question)) do
      [] ->
        {:ok, %{text: Ask.not_found(), sources: [], model: "", cost_usd: 0.0, found: false}}

      passages ->
        {system, user} = Ask.prompt(question, passages)

        with {:ok, reply} <- complete(engine, system, user) do
          sources = Ask.cited_sources(reply.text, passages)
          {:ok, Map.merge(reply, %{sources: sources, found: sources != []})}
        end
    end
  end

  @doc false
  def complete({:fake, text}, _system, user) do
    send(self(), {:fake_engine_prompt, user})
    {:ok, %{text: text, model: "fake", cost_usd: 0.001}}
  end

  def complete({:claude, key_file, model}, system, user) do
    key =
      case File.read(key_file || "") do
        {:ok, key} -> String.trim(key)
        _ -> ""
      end

    model = if model in [nil, ""], do: "claude-haiku-4-5", else: model

    if key == "" do
      {:error, :not_configured}
    else
      request =
        Req.new(
          [
            url: "https://api.anthropic.com/v1/messages",
            headers: [{"x-api-key", key}, {"anthropic-version", "2023-06-01"}],
            json: %{
              model: model,
              max_tokens: 700,
              system: system,
              messages: [%{role: "user", content: user}]
            },
            receive_timeout: 60_000,
            retry: false
          ] ++ Application.get_env(:cockpit, :ask_req_options, [])
        )

      case Req.post(request) do
        {:ok, %{status: 200, body: %{"content" => content, "usage" => usage}}} ->
          text = for(%{"type" => "text", "text" => t} <- content, into: "", do: t)

          if String.trim(text) == "",
            do: {:error, :empty_answer},
            else:
              {:ok,
               %{
                 text: text,
                 model: model,
                 cost_usd:
                   Ask.cost_usd(model, usage["input_tokens"] || 0, usage["output_tokens"] || 0)
               }}

        {:ok, %{status: status}} ->
          {:error, {:engine_status, status}}

        {:error, _} ->
          {:error, :unreachable}
      end
    end
  end

  # ---------- budget ----------

  @doc "The month's paid spend so far, in US dollars."
  def spent_usd(now \\ Cockpit.Clock.now()) do
    month_start = %{DateTime.truncate(now, :second) | day: 1, hour: 0, minute: 0, second: 0}

    micro =
      Repo.one(
        from c in "ask_calls",
          where: c.at >= type(^month_start, :utc_datetime),
          select: sum(c.cost_micro)
      ) || 0

    micro / 1.0e6
  end

  @doc """
  Takes one call from the hourly limit and checks the month's cap: `:ok` or `{:refused, plain reason}`. Every use of
  the engine goes through it.
  """
  def budget(now \\ Cockpit.Clock.now()) do
    hour_ago = DateTime.add(now, -3600) |> DateTime.truncate(:second)

    recent =
      Repo.one(
        from c in "ask_calls", where: c.at > type(^hour_ago, :utc_datetime), select: count()
      ) || 0

    cond do
      recent >= per_hour() ->
        {:refused,
         "Tu as déjà posé #{per_hour()} questions dans l'heure : réessaie un peu plus tard."}

      spent_usd(now) >= cap_usd() ->
        {:refused, "Plafond du mois atteint : plus de question payante avant le mois prochain."}

      true ->
        :ok
    end
  end

  @doc "Records one engine call and its cost."
  def spend(cost_usd, now \\ Cockpit.Clock.now()) do
    Repo.insert_all("ask_calls", [
      %{at: DateTime.truncate(now, :second), cost_micro: round(cost_usd * 1.0e6)}
    ])

    :ok
  end
end
