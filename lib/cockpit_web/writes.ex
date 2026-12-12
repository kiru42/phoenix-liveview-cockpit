defmodule CockpitWeb.Writes do
  @moduledoc """
  Brain writes seen from a page: the toast after a write (with « Annuler »), the reason of a refused write in plain
  French, the `undo` event on every LiveView, and live reloads when the brain changes (a page that defines `load/1`
  reloads its assigns on every commit, from any tab).
  """
  import Phoenix.LiveView
  import Phoenix.Component, only: [assign: 3]

  alias Cockpit.Brain
  alias Cockpit.Brain.Write

  def on_mount(:default, _params, _session, socket) do
    if connected?(socket), do: Cockpit.Events.subscribe()

    {:cont,
     socket
     |> assign(:undo, nil)
     |> attach_hook(:writes_undo, :handle_event, &undo_event/3)
     |> attach_hook(:writes_reload, :handle_info, &brain_changed/2)}
  end

  defp undo_event("undo", %{"sha" => sha}, socket) do
    {:halt, done(socket, Write.undo(Brain.configured(), sha), "Annulé.", undo: false)}
  end

  # « Fait » clicked offline, replayed in order once the page is back online: each tick is its own commit; a
  # line that changed meanwhile is refused and dropped, the others still go.
  defp undo_event("outbox-replay", %{"items" => items}, socket) when is_list(items) do
    brain = Brain.configured()
    today = Cockpit.Clock.today()

    results =
      for item <- Enum.take(items, 50), is_map(item) do
        ref = %{id: to_string(item["id"]), hash: to_string(item["hash"])}

        case Cockpit.Brain.TodoWrite.tick(brain, ref, today) do
          {:ok, %{sha: sha}} when sha != "" -> "done"
          {:ok, _} -> "unchanged"
          {:error, reason} -> to_string(reason)
        end
      end

    done = Enum.count(results, &(&1 == "done"))

    socket =
      cond do
        results == [] ->
          socket

        done == length(results) ->
          put_flash(socket, :info, "Coches faites hors ligne enregistrées : #{done}.")

        true ->
          put_flash(
            socket,
            :error,
            "#{done} coche(s) enregistrée(s), #{length(results) - done} refusée(s) : la page avait changé."
          )
      end

    socket =
      if function_exported?(socket.view, :load, 1), do: socket.view.load(socket), else: socket

    {:halt, %{results: results}, socket}
  end

  defp undo_event(_event, _params, socket), do: {:cont, socket}

  defp brain_changed({:brain_changed, _commit}, socket) do
    if function_exported?(socket.view, :load, 1),
      do: {:halt, socket.view.load(socket)},
      else: {:halt, socket}
  end

  defp brain_changed(_message, socket), do: {:cont, socket}

  @doc """
  Shows the outcome of a write: `message` with « Annuler », « Rien n'a changé. » when nothing changed, or the reason
  of a refusal. An unexpected failure raises.
  """
  def done(socket, outcome, message, opts \\ []) do
    socket = socket |> clear_flash() |> assign(:undo, nil)

    case outcome do
      {:ok, %{sha: ""}} ->
        put_flash(socket, :info, "Rien n'a changé.")

      {:ok, %{sha: sha}} ->
        socket = put_flash(socket, :info, message)
        if Keyword.get(opts, :undo, true), do: assign(socket, :undo, sha), else: socket

      {:error, reason} ->
        case reason(reason) do
          nil -> raise "brain write failed: #{inspect(reason)}"
          text -> put_flash(socket, :error, text)
        end
    end
  end

  @doc "The plain French reason of a refused write (nil: an unexpected failure)."
  def reason(:edited_outside),
    do: "Ce fichier est en cours de modification ailleurs : réessaie dans un instant."

  def reason(:stale), do: "La page n'était plus à jour : recharge et réessaie."
  def reason(:not_cockpit), do: "Ce changement ne vient pas du cockpit : rien n'a été annulé."
  def reason(:cannot_undo), do: "Impossible d'annuler : le fichier a changé depuis."
  def reason(:not_enough_points), do: "Pas assez de points pour cet échange."

  def reason(reason) when reason in [:invalid, :bad_input, :not_found],
    do: "Cette demande n'est pas valide."

  def reason(_), do: nil
end
