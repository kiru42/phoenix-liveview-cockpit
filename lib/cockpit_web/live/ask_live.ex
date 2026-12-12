defmodule CockpitWeb.AskLive do
  @moduledoc """
  « Demander au brain »: a question, an answer from the brain's notes with each source cited (asked off the page
  process, shown when it arrives). Read only: never writes the brain.
  """
  use CockpitWeb, :live_view

  alias Cockpit.Ask

  @not_set_up "Demander au brain n'est pas branché sur cette instance."

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       page_title: "Demander au brain",
       nav: :ask,
       question: "",
       answer: nil,
       asking: false
     )
     |> assign(form: to_form(%{"question" => ""}, as: :ask))
     |> load()}
  end

  def load(socket) do
    assign(socket,
      configured: Ask.configured?(),
      spent: Ask.spent_usd(),
      cap: Ask.cap_usd(),
      per_hour: Ask.per_hour()
    )
  end

  @impl true
  def handle_event("ask", %{"ask" => %{"question" => question}}, socket) do
    question = String.trim(question)

    cond do
      String.length(question) < 3 or String.length(question) > 500 ->
        {:noreply, put_flash(socket, :error, "Pose une question de 3 à 500 caractères.")}

      not Ask.configured?() ->
        {:noreply, put_flash(socket, :error, @not_set_up)}

      socket.assigns.asking ->
        {:noreply, socket}

      true ->
        case Ask.budget() do
          {:refused, reason} ->
            {:noreply, put_flash(socket, :error, reason)}

          :ok ->
            engine = Ask.engine()
            brain = Cockpit.Brain.configured()

            {:noreply,
             socket
             |> clear_flash()
             |> assign(asking: true, question: question, answer: nil)
             |> start_async(:answer, fn ->
               Ask.ask(engine, Cockpit.Brain.Library.get(brain), question)
             end)}
        end
    end
  end

  @impl true
  def handle_async(:answer, {:ok, {:ok, answer}}, socket) do
    # every engine call counts against the hour's limit, even a « not found » (no paid call then: cost 0)
    Ask.spend(answer.cost_usd)
    {:noreply, socket |> assign(asking: false, answer: answer) |> load()}
  end

  def handle_async(:answer, {:ok, {:error, :not_configured}}, socket),
    do: {:noreply, socket |> assign(asking: false) |> put_flash(:error, @not_set_up)}

  def handle_async(:answer, result, socket) do
    require Logger
    Logger.warning("ask failed: #{inspect(elem(result, 1)) |> String.slice(0, 120)}")

    {:noreply,
     socket
     |> assign(asking: false)
     |> put_flash(:error, "Aucun moteur n'a pu répondre. Réessaie dans un moment.")}
  end

  defp money(usd), do: :erlang.float_to_binary(usd * 1.0, decimals: 2) <> " $"

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <h1 class="page-title">{t("Demander au brain")}</h1>
      <p :if={!@configured} id="not-set-up" class="load-bar level-high mt-4">
        Demander au brain n'est pas branché sur cette instance : aucune clé de moteur n'est donnée au service.
        Le reste du cockpit marche sans.
      </p>
      <p :if={@configured} class="muted mt-2">
        Réponses tirées de tes notes seulement, chaque source citée. {@per_hour} questions par heure au plus ;
        ce mois : {money(@spent)} sur {money(@cap)}.
      </p>

      <.form for={@form} id="ask-form" phx-submit="ask" class="todo-form mt-4">
        <label class="w-full">
          {t("Ta question")} <textarea
            name={@form[:question].name}
            class="field w-full"
            rows="3"
            maxlength="500"
            required
          >{@question}</textarea>
        </label>
        <button type="submit" class="btn btn-primary" disabled={@asking}>
          {if @asking, do: "Je cherche…", else: "Demander"}
        </button>
      </.form>

      <section :if={@answer} id="answer" class="mt-6" aria-labelledby="answer-title">
        <h2 id="answer-title" class="section-title">{t("Réponse")}</h2>
        <p class="answer-text mt-2">{@answer.text}</p>
        <h3 :if={@answer.sources != []} class="mt-4 font-semibold">{t("Sources")}</h3>
        <ol id="sources" class="mt-2 space-y-1">
          <li :for={source <- @answer.sources}>
            [{source.n}]
            <.link navigate={CockpitWeb.BrainLive.note_path(source.path)} class="folder-link">{source.title}</.link>
            <span :if={source.heading != ""} class="muted">— {source.heading}</span>
          </li>
        </ol>
      </section>
    </Layouts.app>
    """
  end
end
