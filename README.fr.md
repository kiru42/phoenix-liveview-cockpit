# phoenix-liveview-cockpit

Portage **expérimental** d'un cockpit de productivité personnel (une interface web sur un « second brain » Markdown
versionné dans git) vers [Phoenix](https://www.phoenixframework.org) 1.8 + LiveView 1.2 (Elixir 1.20, Erlang/OTP 29),
SQLite via Ecto, Tailwind v4 et esbuild lancés par Mix (pas de Node).

Il a été écrit pour comparer des frameworks sur une vraie application, non triviale : la même application a été
portée, fonction pour fonction, vers Laravel for Go, Laravel for Rust, Phoenix LiveView et Loco. L'application
d'origine reste en TypeScript.

> ⚠️ **Non maintenu. Aucune garantie. Pas fait pour la production en l'état.** Publié comme référence pour la
> comparaison. Les issues et PR ne seront probablement pas traitées.

English version: [README.md](README.md).

## Fonctions

- **Todos** lues dans les `Roadmap.md` d'un « second brain » Markdown (arborescence PARA : `areas/`, `projects/`,
  `resources/`, `archives/`) : en retard / aujourd'hui / à venir, ajouter, modifier, cocher, reporter — chaque écriture
  est **un commit git** dans la copie du brain, avec **Annuler** (revert de ce commit). Les onglets ouverts se
  re-rendent en direct après chaque commit (PubSub).
- Planificateur **Aujourd'hui / Semaine** avec capacité par jour, **routines** (`[every:: …]`) avec journal et séries.
- Navigation dans le **brain** : arborescence, lecteur de notes Markdown (MDEx, HTML brut retiré), recherche, carte des liens.
- **Demander au brain** (optionnel : éteint sans fichier de clé d'API ; plafond mensuel et limite horaire).
- Objectifs, récompenses (points), favoris, listes, revue hebdomadaire.
- Web push (VAPID), FR/EN, palettes de couleurs, PWA installable avec vue hors ligne et file de coches hors ligne.
- Page WhatsApp derrière un behaviour `Cockpit.WhatsApp.Client` avec un **faux client seulement** (conversations
  fictives en dev, désactivé en prod). Aucun vrai client WhatsApp, aucun appairage.
- Auth : JWT Cloudflare Access vérifié **dans l'app** pour chaque requête **et l'upgrade du websocket LiveView**
  (fail closed) ; contournement de dev seulement avec `MIX_ENV=dev` sur `127.0.0.1`.
- Les clés de l'équipe Access factice des tests sont générées au lancement des tests (aucune clé privée dans le dépôt).

## Lancer en local avec le brain de démo

Prérequis : Elixir 1.20 / Erlang OTP 29 (des versions récentes un peu plus anciennes devraient passer), un compilateur
C (exqlite), git, Python 3 (générateur du brain de démo). Mix télécharge tailwind, esbuild et le NIF précompilé de MDEx.

```sh
ACCESS_DEV_BYPASS=true mix setup         # deps, SQLite database (the seed run starts the app), assets
mix test                                 # tests run on the tiny fixture brain in test/fixtures/brain
python3 demo/gen_brain.py demo-brain     # a FICTIONAL brain: 16 areas/projects, ~400 todos, ~300 notes (git repo)
ACCESS_DEV_BYPASS=true mix phx.server    # http://127.0.0.1:4000 (dev reads ./demo-brain unless BRAIN_PATH is set)
```

`BRAIN_PATH` doit pointer vers une **copie** de brain : l'application y commite (sans jamais pousser). Le brain de démo
est entièrement fictif. Les dossiers privés (`areas/family`, `areas/kids`, `areas/finance`, `projects/legal`,
`resources/identity`) sont masqués sauf avec `BRAIN_SHOW_PRIVATE=true`.

## Production

Cet export ne contient pas le script de déploiement ni l'unité systemd privés (ils décrivent un serveur précis).
Construire avec `MIX_ENV=prod mix assets.deploy && MIX_ENV=prod mix release`, lancer `bin/cockpit start` avec
`PHX_SERVER=true`, `PHX_HOST`, `SECRET_KEY_BASE`, `DATABASE_PATH`, `BRAIN_PATH`, `ACCESS_TEAM_DOMAIN`, `ACCESS_AUD`,
`ACCESS_ALLOWED_EMAILS` (voir `config/runtime.exs`).

La release refuse de démarrer sans `ACCESS_TEAM_DOMAIN` (https) + `ACCESS_AUD`. Derrière un reverse proxy, transmettre
`X-Forwarded-Proto: https` (sinon `force_ssl` redirige à l'infini) et le websocket sur `/live/websocket`.

## Benchmarks

La même application a été portée et mesurée quatre fois, dans la même session, avec le même protocole (dépôts frères : [Laravel Go](https://github.com/kiru42/laravel-go-cockpit), [Laravel Rust](https://github.com/kiru42/laravel-rust-cockpit), [Loco](https://github.com/kiru42/loco-cockpit)). `bench/` contient les scripts et les résultats bruts de **ce** portage ; le tableau ci-dessous reprend les médianes des quatre (VPS partagé de 6 vCPU, application limitée à 2 CPU, brain fictif identique ; méthode et min–max dans `bench/results/summary.json` de chaque dépôt).

| Mesure | [Laravel Go](https://github.com/kiru42/laravel-go-cockpit) | [Laravel Rust](https://github.com/kiru42/laravel-rust-cockpit) | [Phoenix](https://github.com/kiru42/phoenix-liveview-cockpit) | [Loco](https://github.com/kiru42/loco-cockpit) |
|---|---|---|---|---|
| Tâches (HTML), req/s à 16 connexions | 43 | 66 | 6 | 86 |
| Tâches (HTML), p95 à 16 connexions (ms) | 913 | 527 | 3 085 | 295 |
| Dossiers, req/s à 16 connexions | 51 | 95 | 15 | 226 |
| Mémoire au repos après démarrage, RSS (Mo) | 31,6 | 33,9 | 218,7 | 20,3 |
| Pic de mémoire sous charge, RSS (Mo) | 108,6 | 409,6 | 477,3 | 125,4 |
| Démarrage jusqu'au premier 200 (ms) | 88 | 37 | 3 948 | 51 |
| Build release à froid (s) | 191 | 748 | 130 | 518 |
| Build de dev après une modif (s) | 12,4 | 8,9 | 3,8 | 8,8 |
| Suite de tests (s) | 25,0 | 16,0 | 22,8 | 18,3 |
| Artefact livré (Mo) | 46,1 | 48,5 | 91,9 | 30,6 |
| CI GitHub Actions, médiane (s) | 59 | 102 | 30 | 59 |

## Licence

MIT © 2026 Kiruban Premkumar — voir [LICENSE](LICENSE). Le squelette de l'application vient du générateur Phoenix,
MIT © 2014 Chris McCord — voir [LICENSE-PHOENIX.md](LICENSE-PHOENIX.md).
