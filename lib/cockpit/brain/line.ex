defmodule Cockpit.Brain.Line do
  @moduledoc """
  One checkbox line of a Roadmap as the TS cockpit reads and writes it (`apps/server/src/modules/tasks/line.ts`).
  Fields the cockpit does not know stay in `text`, as written.
  """

  defstruct indent: "",
            text: "",
            done: false,
            doing: false,
            goals: [],
            due: "",
            done_on: "",
            every: "",
            meta: false,
            est: "",
            short: "",
            repeat: "",
            spent: "",
            planned: "",
            plan: "",
            slot: "",
            when: "",
            prio: "",
            countdown: false,
            kept: "",
            link: ""

  @line ~r/^(\s*)[-*] \[( |x|X)\] (.*)$/
  @known ~r/\s*\[(goal|due|status|done|every|meta|est|short|repeat|spent|planned|plan|slot|when|prio|countdown|kept|link):: ([^\]]*)\]/
  @truthy ~r/^(true|yes|1)$/i
  @day ~r/^\d{4}-\d{2}-\d{2}$/
  @est_in ~r/^(\d{1,2}h(\d{1,2})?|\d{1,3}m|\d{1,2}h\d{1,2}m)$/
  @date_in ~r/\b\d{4}-\d{2}(?:-\d{2})?\b/
  @month ~r/^(\d{4})-(\d{2})$/
  @quarter ~r/^(\d{4})-Q([1-4])$/

  @doc "Reads a checkbox line (nil: not one)."
  def parse(raw) do
    case Regex.run(@line, String.trim_trailing(raw, "\r")) do
      [_, indent, mark, rest] ->
        fields =
          for [_, key, value] <- Regex.scan(@known, rest),
              into: %{},
              do: {key, String.trim(value)}

        f = &Map.get(fields, &1, "")
        done = mark != " "

        line = %__MODULE__{
          indent: indent,
          text: @known |> Regex.replace(rest, "") |> String.trim(),
          done: done,
          doing: not done and f.("status") == "doing",
          goals:
            f.("goal")
            |> String.split([",", " ", "\t"], trim: true)
            |> Enum.map(&String.upcase/1),
          due: f.("due"),
          done_on: f.("done"),
          every: f.("every"),
          meta: Regex.match?(@truthy, f.("meta")),
          est: f.("est"),
          short: f.("short"),
          repeat: f.("repeat"),
          spent: f.("spent"),
          planned: f.("planned"),
          plan: f.("plan"),
          slot: f.("slot"),
          when: f.("when"),
          prio: f.("prio"),
          countdown: Regex.match?(@truthy, f.("countdown")),
          kept: f.("kept"),
          link: f.("link")
        }

        if line.every != "",
          do: %{
            line
            | done: false,
              doing: false,
              done_on: "",
              repeat: "",
              plan: "",
              slot: "",
              kept: ""
          },
          else: line

      nil ->
        nil
    end
  end

  @doc """
  Writes the line back in the cockpit's field order (goal, due, prio, repeat, countdown, est, spent, planned, plan,
  slot, short, status, meta, link, kept, done); a done todo drops what only an open one needs.
  """
  def format(%__MODULE__{} = l) do
    text = l.text |> String.split() |> Enum.join(" ")
    goals = Enum.join(l.goals, ", ")

    if l.every != "" do
      fields([
        {"goal", goals},
        {"every", l.every},
        {"when", l.when},
        {"est", l.est},
        {"short", l.short},
        {"meta", if(l.meta, do: "true", else: "")},
        {"link", l.link}
      ])
      |> then(&"#{l.indent}- [ ] #{text}#{&1}")
    else
      open = fn value -> if l.done, do: "", else: value end

      fields([
        {"goal", goals},
        {"due", l.due},
        {"prio", l.prio},
        {"repeat", open.(l.repeat)},
        {"countdown", if(l.countdown, do: open.("true"), else: "")},
        {"est", l.est},
        {"spent", l.spent},
        {"planned", open.(l.planned)},
        {"plan", open.(l.plan)},
        {"slot", if(l.plan != "", do: open.(l.slot), else: "")},
        {"short", l.short},
        {"status", if(l.doing and not l.done, do: "doing", else: "")},
        {"meta", if(l.meta, do: "true", else: "")},
        {"link", l.link},
        {"kept", open.(l.kept)},
        {"done", if(l.done, do: l.done_on, else: "")}
      ])
      |> then(&"#{l.indent}- [#{if l.done, do: "x", else: " "}] #{text}#{&1}")
    end
  end

  defp fields(pairs),
    do: for({key, value} <- pairs, value != "", into: "", do: " [#{key}:: #{value}]")

  @doc "Identifies a line's exact text: a write names the line it saw, and is refused when it changed."
  def hash(raw), do: :crypto.hash(:sha, raw) |> Base.encode16(case: :lower) |> binary_part(0, 12)

  @doc "Reads a real YYYY-MM-DD (nil otherwise)."
  def valid_day(text) do
    with true <- is_binary(text) and Regex.match?(@day, text),
         {:ok, date} <- Date.from_iso8601(text) do
      date
    else
      _ -> nil
    end
  end

  @doc "Checks a due (YYYY-MM-DD, YYYY-MM, YYYY-Qn, YYYY); \"\" stays \"\"."
  def normalize_due(text) do
    case String.trim(text || "") do
      "" -> {:ok, ""}
      due -> if Cockpit.Brain.Todos.period(due), do: {:ok, due}, else: {:error, :bad_input}
    end
  end

  @doc "Checks an estimate (45m, 1h, 1h30, « 45 min »); \"\" stays \"\"."
  def normalize_est(text) do
    est = (text || "") |> String.split() |> Enum.join() |> String.downcase()
    est = if String.ends_with?(est, "min"), do: String.slice(est, 0..-3//1), else: est

    cond do
      est == "" -> {:ok, ""}
      Regex.match?(@est_in, est) -> {:ok, est}
      true -> {:error, :bad_input}
    end
  end

  @doc "Moves a due or a date in a repeating todo's text by one period (`line.ts` shiftDate)."
  def shift_date(text, repeat) do
    days =
      case repeat do
        "daily" ->
          1

        "weekly" ->
          7

        _ ->
          with [_, n] <- Regex.run(~r/^(\d+)d$/, repeat), do: String.to_integer(n), else: (_ -> 0)
      end

    months = %{"monthly" => 1, "quarterly" => 3, "yearly" => 12} |> Map.get(repeat, 0)

    cond do
      day = valid_day(text) ->
        if days > 0 do
          day |> Date.add(days) |> Date.to_iso8601()
        else
          {y, m, d} = add_months(day.year, day.month, day.day, months)
          "#{y}-#{pad(m)}-#{pad(d)}"
        end

      match = Regex.run(@month, text) ->
        [_, year, month] = match
        n = if months == 0, do: max(1, div(days + 15, 30)), else: months
        {y, m, _} = add_months(String.to_integer(year), String.to_integer(month), 0, n)
        "#{y}-#{pad(m)}"

      match = Regex.run(@quarter, text) ->
        [_, year, quarter] = match
        n = if months == 0, do: 3, else: months
        t = String.to_integer(year) * 4 + String.to_integer(quarter) - 1 + max(1, div(n + 1, 3))
        "#{div(t, 4)}-Q#{rem(t, 4) + 1}"

      Regex.match?(~r/^\d{4}$/, text) ->
        Integer.to_string(String.to_integer(text) + 1)

      true ->
        text
    end
  end

  defp pad(n), do: n |> Integer.to_string() |> String.pad_leading(2, "0")

  defp add_months(year, month, day, n) do
    t = year * 12 + month - 1 + n
    {ny, nm} = {div(t, 12), rem(t, 12) + 1}
    last = Calendar.ISO.days_in_month(ny, nm)

    cond do
      day == 0 -> {ny, nm, 0}
      day == Calendar.ISO.days_in_month(year, month) -> {ny, nm, last}
      true -> {ny, nm, min(day, last)}
    end
  end

  @doc "The todo a repeating one leaves behind when ticked: due and every date in its text shifted."
  def next_occurrence(%__MODULE__{} = line, %Date{} = today) do
    due = if line.due == "", do: Date.to_iso8601(today), else: line.due

    %{
      line
      | due: shift_date(due, line.repeat),
        text: Regex.replace(@date_in, line.text, fn date -> shift_date(date, line.repeat) end),
        done: false,
        doing: false,
        done_on: "",
        spent: "",
        planned: "",
        plan: "",
        slot: "",
        kept: ""
    }
  end
end
