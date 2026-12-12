defmodule CockpitWeb.TodosLive do
  @moduledoc """
  Home: open todos with a due date, grouped En retard / Aujourd'hui / À venir, with Fait, Reporter à…, Modifier and
  Nouvelle todo (each write is one brain commit with « Annuler »).
  """
  use CockpitWeb, :live_view

  alias Cockpit.{Brain, Clock}
  alias Cockpit.Brain.{TodoWrite, Todos}
  alias CockpitWeb.Writes

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(page_title: "Todos", nav: :todos, editing: nil)
     |> assign(
       new_form: to_form(%{"folder" => "", "text" => "", "due" => "", "est" => ""}, as: :todo)
     )
     |> load()}
  end

  @doc "Reads the agenda (again on every brain change)."
  def load(socket) do
    today = Clock.today()
    brain = Brain.configured()
    agenda = Todos.plan(Brain.todos(brain), today)

    assign(socket,
      today: today,
      groups: [
        {"overdue", "En retard", agenda.overdue},
        {"today", "Aujourd'hui", agenda.today},
        {"upcoming", "À venir", agenda.upcoming}
      ],
      undated: agenda.undated,
      folders: Brain.folders(brain),
      moves: TodoWrite.moves(today)
    )
  end

  @impl true
  def handle_event("tick", %{"id" => id, "hash" => hash}, socket) do
    ref = %{id: id, hash: hash}
    text = todo_text(socket, ref)
    outcome = TodoWrite.tick(Brain.configured(), ref, socket.assigns.today)
    {:noreply, socket |> Writes.done(outcome, "Fait : " <> text) |> load()}
  end

  def handle_event("postpone", %{"id" => id, "hash" => hash, "day" => day}, socket) do
    ref = %{id: id, hash: hash}
    text = todo_text(socket, ref)
    today = socket.assigns.today
    outcome = TodoWrite.postpone(Brain.configured(), ref, day, today)
    message = "Reportée au #{Todos.due_label(day, today)} : #{text}"
    {:noreply, socket |> Writes.done(outcome, message) |> load()}
  end

  def handle_event("edit", %{"id" => id}, socket) do
    todo = Enum.find(all_todos(socket), &(&1.id == id))

    form =
      todo &&
        to_form(
          %{
            "id" => todo.id,
            "hash" => todo.hash,
            "text" => todo.text,
            "due" => todo.due,
            "est" => todo.est
          },
          as: :edit
        )

    {:noreply, assign(socket, editing: form)}
  end

  def handle_event("cancel-edit", _params, socket), do: {:noreply, assign(socket, editing: nil)}

  def handle_event("save-edit", %{"edit" => params}, socket) do
    edit = %{text: params["text"] || "", due: params["due"] || "", est: params["est"] || ""}
    ref = %{id: params["id"] || "", hash: params["hash"] || ""}
    outcome = TodoWrite.edit(Brain.configured(), ref, edit)

    socket = Writes.done(socket, outcome, "Modifiée : " <> String.trim(edit.text))
    socket = if match?({:ok, _}, outcome), do: assign(socket, editing: nil), else: socket
    {:noreply, load(socket)}
  end

  def handle_event("add", %{"todo" => params}, socket) do
    new = %{
      folder: params["folder"] || "",
      text: params["text"] || "",
      due: params["due"] || "",
      est: params["est"] || ""
    }

    outcome = TodoWrite.add(Brain.configured(), new)
    socket = Writes.done(socket, outcome, "Ajoutée : " <> String.trim(new.text))

    socket =
      if match?({:ok, _}, outcome),
        do: assign(socket, new_form: to_form(%{"folder" => new.folder}, as: :todo)),
        else: socket

    {:noreply, load(socket)}
  end

  defp all_todos(socket), do: Enum.flat_map(socket.assigns.groups, &elem(&1, 2))

  defp todo_text(socket, ref) do
    case Enum.find(all_todos(socket), &(&1.id == ref.id)) do
      nil -> ""
      todo -> todo.text
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} nav={@nav} undo={@undo}>
      <p class="eyebrow">{CockpitWeb.Format.long_date(@today)}</p>
      <h1 class="page-title">{t("Todos à échéance")}</h1>

      <section :for={{id, label, todos} <- @groups} class="mt-8" aria-labelledby={id <> "-title"}>
        <h2 id={id <> "-title"} class="section-title">
          {t(label)} <span class="count">{length(todos)}</span>
        </h2>
        <p :if={todos == []} class="muted mt-2">{t("Rien ici.")}</p>
        <ul :if={todos != []} id={id} class="mt-3 space-y-2">
          <li
            :for={todo <- todos}
            class={["todo-card", id == "overdue" && "is-late"]}
            data-todo={todo.id}
          >
            <span class="todo-text">{todo.text}</span>
            <span class="todo-meta">
              <span class="pill">{todo.due_label}</span>
              <span :if={todo.est_label != ""} class="pill">{todo.est_label}</span>
              <.link navigate={note_path(todo.folder)} class="folder-link">{todo.folder_title}</.link>
            </span>
            <.todo_actions todo={todo} moves={@moves} />
            <.edit_form :if={@editing && @editing[:id].value == todo.id} form={@editing} />
          </li>
        </ul>
      </section>

      <p id="undated" class="muted mt-8">
        {CockpitWeb.Format.count(@undated, "todo sans échéance", "todos sans échéance")}
      </p>

      <section class="mt-8" aria-labelledby="new-todo-title">
        <h2 id="new-todo-title" class="section-title">{t("Nouvelle todo")}</h2>
        <.form for={@new_form} id="new-todo" phx-submit="add" class="todo-form mt-3">
          <label>
            {t("Où")}
            <select class="field" name={@new_form[:folder].name} required>
              <option value="">{t("Choisir…")}</option>
              <option
                :for={folder <- @folders}
                value={folder.path}
                selected={folder.path == @new_form[:folder].value}
              >
                {folder.title}
              </option>
            </select>
          </label>
          <.text_field field={@new_form[:text]} label="Texte" required maxlength="500" />
          <.text_field field={@new_form[:due]} label="Échéance" placeholder="2026-12-31" />
          <.text_field field={@new_form[:est]} label="Durée" placeholder="45m" />
          <button type="submit" class="btn btn-primary">{t("Ajouter")}</button>
        </.form>
      </section>
    </Layouts.app>
    """
  end

  attr :todo, :map, required: true
  attr :moves, :list, required: true
  attr :edit, :boolean, default: true

  @doc "Fait, Reporter à… (quick days) and Modifier for one todo."
  def todo_actions(assigns) do
    ~H"""
    <div class="todo-actions">
      <button
        type="button"
        class="btn btn-primary"
        phx-click="tick"
        phx-value-id={@todo.id}
        phx-value-hash={@todo.hash}
        aria-label={"Fait : " <> @todo.text}
      >
        <.icon name="hero-check" class="size-4" /> {t("Fait")}
      </button>
      <details class="move">
        <summary class="btn">{t("Reporter à…")}</summary>
        <div class="move-choices">
          <button
            :for={move <- @moves}
            type="button"
            class="btn"
            phx-click="postpone"
            phx-value-id={@todo.id}
            phx-value-hash={@todo.hash}
            phx-value-day={move.day}
          >
            {t(move.label)} <span class="muted">{move.short}</span>
          </button>
        </div>
      </details>
      <button
        :if={@edit}
        type="button"
        class="btn"
        phx-click="edit"
        phx-value-id={@todo.id}
        aria-label={"Modifier : " <> @todo.text}
      >
        {t("Modifier")}
      </button>
    </div>
    """
  end

  attr :form, :any, required: true

  defp edit_form(assigns) do
    ~H"""
    <.form for={@form} id="edit-todo" phx-submit="save-edit" class="todo-form">
      <input type="hidden" name={@form[:id].name} value={@form[:id].value} />
      <input type="hidden" name={@form[:hash].name} value={@form[:hash].value} />
      <.text_field field={@form[:text]} label="Texte" required maxlength="500" />
      <.text_field field={@form[:due]} label="Échéance" placeholder="2026-12-31" />
      <.text_field field={@form[:est]} label="Durée" placeholder="45m" />
      <button type="submit" class="btn btn-primary">{t("Enregistrer")}</button>
      <button type="button" class="btn" phx-click="cancel-edit">{t("Fermer")}</button>
    </.form>
    """
  end

  attr :field, Phoenix.HTML.FormField, required: true
  attr :label, :string, required: true
  attr :rest, :global, include: ~w(required maxlength placeholder)

  @doc "A labelled plain text input."
  def text_field(assigns) do
    ~H"""
    <label>
      {@label}
      <input type="text" class="field" name={@field.name} value={@field.value} {@rest} />
    </label>
    """
  end

  defp note_path(folder), do: "/notes?" <> URI.encode_query(%{"path" => folder <> "/About.md"})
end
