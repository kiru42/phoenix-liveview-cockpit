defmodule CockpitWeb.I18n do
  @moduledoc """
  French first, English on demand: `t("texte")` gives the English of a screen word when the language of this
  page process is `en` (cookie `lang`, set from « Réglages »). Keys are the French words; `test/cockpit_web/i18n_test.exs`
  checks every `t("…")` of the code has its English. Sentences the brain composes (load phrase, recap) stay French.
  """

  @languages ~w(fr en)
  @en %{
    "Todos" => "Todos",
    "Aujourd'hui" => "Today",
    "Semaine" => "Week",
    "Routines" => "Routines",
    "Brain" => "Brain",
    "Revue" => "Review",
    "Objectifs" => "Goals",
    "Récompenses" => "Rewards",
    "Listes" => "Lists",
    "Favoris" => "Bookmarks",
    "Demander" => "Ask",
    "Réglages" => "Settings",
    "Todos à échéance" => "Todos with a due date",
    "En retard" => "Overdue",
    "À venir" => "Upcoming",
    "Rien ici." => "Nothing here.",
    "Nouvelle todo" => "New todo",
    "Ajouter" => "Add",
    "Fait" => "Done",
    "Reporter à…" => "Move to…",
    "Modifier" => "Edit",
    "Enregistrer" => "Save",
    "Fermer" => "Close",
    "Où" => "Where",
    "Texte" => "Text",
    "Échéance" => "Due",
    "Durée" => "Duration",
    "Choisir…" => "Choose…",
    "Demain" => "Tomorrow",
    "Lundi prochain" => "Next Monday",
    "Fin de semaine" => "End of the week",
    "Prochaine tâche" => "Next task",
    "En focus" => "In focus",
    "À faire maintenant" => "Due now",
    "Les 7 prochains jours" => "The next 7 days",
    "Planner" => "Planner",
    "Jour" => "Day",
    "3 jours" => "3 days",
    "Mois" => "Month",
    "← Avant" => "← Before",
    "Après →" => "After →",
    "Matin" => "Morning",
    "Après-midi" => "Afternoon",
    "Soir" => "Evening",
    "N'importe quand" => "Anytime",
    "Pas aujourd'hui" => "Not today",
    "Valider" => "Check in",
    "Validée · retirer" => "Checked · undo",
    "Accueil" => "Home",
    "Arborescence" => "Tree",
    "Recherche" => "Search",
    "Carte" => "Map",
    "Domaines et projets" => "Areas and projects",
    "Par où commencer" => "Where to start",
    "Livres lus" => "Books read",
    "Dernières sources" => "Latest sources",
    "Les grands dossiers" => "Top folders",
    "Santé du brain" => "Brain health",
    "Liens cassés" => "Broken links",
    "Pages jamais distillées" => "Pages never distilled",
    "Tout" => "All",
    "Livres" => "Books",
    "Sources" => "Sources",
    "Projets" => "Projects",
    "Domaines" => "Areas",
    "Rien trouvé." => "Nothing found.",
    "Carte du brain" => "Brain map",
    "Cacher le privé" => "Hide private",
    "Montrer le privé" => "Show private",
    "Demander au brain" => "Ask the brain",
    "Ta question" => "Your question",
    "Réponse" => "Answer",
    "Je cherche…" => "Searching…",
    "À trier" => "To sort out",
    "Lignes à corriger" => "Lines to fix",
    "Rien à trier." => "Nothing to sort out.",
    "Tout se lit bien." => "Everything reads fine.",
    "Solde" => "Balance",
    "Karma" => "Karma",
    "30 jours" => "30 days",
    "Paliers de Karma" => "Karma tiers",
    "Cette semaine" => "This week",
    "Échanger" => "Redeem",
    "Cocher" => "Tick",
    "Décocher" => "Untick",
    "En haut" => "To the top",
    "Épinglés" => "Pinned",
    "Épingler" => "Pin",
    "Désépingler" => "Unpin",
    "Déplacer" => "Move",
    "Archiver" => "Archive",
    "Supprimer" => "Delete",
    "Lien" => "Link",
    "Titre" => "Title",
    "Dossier" => "Folder",
    "Notifications" => "Notifications",
    "Activer sur cet appareil" => "Turn on on this device",
    "Désactiver sur cet appareil" => "Turn off on this device",
    "Envoyer un test" => "Send a test",
    "Agenda" => "Calendar",
    "Langue" => "Language",
    "Palette" => "Palette",
    "Palette de nuit" => "Night palette",
    "Suivre le système" => "Follow the system",
    "Changer" => "Change",
    "Sans dossier" => "No folder",
    "Boîte de réception" => "Inbox"
  }

  def languages, do: @languages
  def english, do: @en

  @doc "The language of this process (`fr` unless set)."
  def lang, do: Process.get(:cockpit_lang, "fr")

  @doc "Sets the language of this process (a page's render)."
  def put_lang(lang) when lang in @languages, do: Process.put(:cockpit_lang, lang)
  def put_lang(_), do: Process.put(:cockpit_lang, "fr")

  @doc "A known language, else French."
  def known(lang) when lang in @languages, do: lang
  def known(_), do: "fr"

  def t(text) do
    case lang() do
      "en" -> Map.get(@en, text, text)
      _ -> text
    end
  end
end
