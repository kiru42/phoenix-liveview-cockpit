defmodule CockpitWeb.Format do
  @moduledoc "Plain French words for the screen."

  @days ~w(lundi mardi mercredi jeudi vendredi samedi dimanche)
  @months ~w(janvier février mars avril mai juin juillet août septembre octobre novembre décembre)

  def long_date(%Date{} = date) do
    "#{Enum.at(@days, Date.day_of_week(date) - 1)} #{date.day} #{Enum.at(@months, date.month - 1)} #{date.year}"
  end

  @short ~w(lun. mar. mer. jeu. ven. sam. dim.)

  @doc "« mar. 8 »"
  def short_day(%Date{} = date), do: "#{Enum.at(@short, Date.day_of_week(date) - 1)} #{date.day}"

  @doc "« décembre 2026 »"
  def month(%Date{} = date), do: "#{Enum.at(@months, date.month - 1)} #{date.year}"

  def count(1, one, _many), do: "1 #{one}"
  def count(n, _one, many), do: "#{n} #{many}"
end
