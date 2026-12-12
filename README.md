# phoenix-liveview-cockpit

An **experimental** port of a personal productivity cockpit (a web UI over a Markdown "second brain" kept in git) to
[Phoenix](https://www.phoenixframework.org) 1.8 + LiveView 1.2 (Elixir 1.20, Erlang/OTP 29), SQLite through Ecto,
Tailwind v4 and esbuild run by Mix (no Node).

It was written to compare frameworks on a real, non-trivial app: the same app was ported, feature for feature, to
Laravel for Go, Laravel for Rust, Phoenix LiveView and Loco. The original app stays in TypeScript.

> ⚠️ **Not maintained. No warranty. Not for production use as is.** Published as a reference for the comparison.
> Issues and PRs will most likely not be answered.

Version française : [README.fr.md](README.fr.md).

## Features

- **Todos** read from `Roadmap.md` files of a Markdown "second brain" (PARA layout: `areas/`, `projects/`, `resources/`,
  `archives/`): overdue / today / upcoming, add, edit, tick, postpone — every write is **one git commit** in the brain
  copy, with **Undo** (reverts that commit). Open tabs re-render live after every commit (PubSub).
- **Today / Week** planner with capacity per weekday, **routines** (`[every:: …]`) with a routine log and streaks.
- **Brain** browser: folder tree, Markdown note reader (MDEx, raw HTML dropped), full-text search, link map.
- **Ask the brain** (optional: off unless an API key file is given; monthly spend cap and hourly rate limit).
- Goals, rewards (points), bookmarks, lists, weekly review.
- Web push (VAPID), FR/EN, colour palettes, installable PWA with an offline view and an offline tick queue.
- WhatsApp page behind a `Cockpit.WhatsApp.Client` behaviour with a **fake client only** (fictional chats in dev,
  disabled in prod). No real WhatsApp client, no pairing.
- Auth: Cloudflare Access JWT verified **in the app** for every request **and the LiveView websocket upgrade** (fail
  closed); a dev bypass only with `MIX_ENV=dev` bound to `127.0.0.1`.
- Test keys of the fake Access team are generated when the tests run (no private key in the repo).

## Run it locally with the demo brain

Requirements: Elixir 1.20 / Erlang OTP 29 (older recent versions likely work), a C compiler (exqlite), git,
Python 3 (demo brain generator). Mix downloads tailwind, esbuild and the precompiled MDEx NIF.

```sh
ACCESS_DEV_BYPASS=true mix setup         # deps, SQLite database (the seed run starts the app), assets
mix test                                 # tests run on the tiny fixture brain in test/fixtures/brain
python3 demo/gen_brain.py demo-brain     # a FICTIONAL brain: 16 areas/projects, ~400 todos, ~300 notes (git repo)
ACCESS_DEV_BYPASS=true mix phx.server    # http://127.0.0.1:4000 (dev reads ./demo-brain unless BRAIN_PATH is set)
```

`BRAIN_PATH` must point to a **copy** of a brain: the app commits into it (never pushes). The demo brain is fully
fictional. Private folders (`areas/family`, `areas/kids`, `areas/finance`, `projects/legal`, `resources/identity`) are
hidden unless `BRAIN_SHOW_PRIVATE=true`.

## Production notes

This export leaves out the private deploy script and systemd unit (they describe one particular server). Build with
`MIX_ENV=prod mix assets.deploy && MIX_ENV=prod mix release`, run `bin/cockpit start` with `PHX_SERVER=true`,
`PHX_HOST`, `SECRET_KEY_BASE`, `DATABASE_PATH`, `BRAIN_PATH`, `ACCESS_TEAM_DOMAIN`, `ACCESS_AUD`,
`ACCESS_ALLOWED_EMAILS` (see `config/runtime.exs`).

The release refuses to start without `ACCESS_TEAM_DOMAIN` (https) + `ACCESS_AUD`. Behind a reverse proxy, forward
`X-Forwarded-Proto: https` (otherwise `force_ssl` redirects forever) and the websocket on `/live/websocket`.

## Benchmarks

The same app was ported and measured four times, in the same session, with the same protocol (sister repos: [Laravel Go](https://github.com/kiru42/laravel-go-cockpit), [Laravel Rust](https://github.com/kiru42/laravel-rust-cockpit), [Loco](https://github.com/kiru42/loco-cockpit)). `bench/` holds the scripts and raw results of **this** port; the table below gives the medians of the four (shared 6-vCPU VPS, app limited to 2 CPUs, same fictional brain; method and min–max in each repo's `bench/results/summary.json`).

| Metric | [Laravel Go](https://github.com/kiru42/laravel-go-cockpit) | [Laravel Rust](https://github.com/kiru42/laravel-rust-cockpit) | [Phoenix](https://github.com/kiru42/phoenix-liveview-cockpit) | [Loco](https://github.com/kiru42/loco-cockpit) |
|---|---|---|---|---|
| Todos page (HTML), req/s at 16 connections | 43 | 66 | 6 | 86 |
| Todos page (HTML), p95 at 16 connections (ms) | 913 | 527 | 3,085 | 295 |
| Folders page, req/s at 16 connections | 51 | 95 | 15 | 226 |
| Idle memory after start, RSS (MB) | 31.6 | 33.9 | 218.7 | 20.3 |
| Peak memory under load, RSS (MB) | 108.6 | 409.6 | 477.3 | 125.4 |
| Startup to first 200 (ms) | 88 | 37 | 3,948 | 51 |
| Cold release build (s) | 191 | 748 | 130 | 518 |
| Dev rebuild after one edit (s) | 12.4 | 8.9 | 3.8 | 8.8 |
| Test suite run (s) | 25.0 | 16.0 | 22.8 | 18.3 |
| Shipped artefact (MB) | 46.1 | 48.5 | 91.9 | 30.6 |
| GitHub Actions CI, median (s) | 59 | 102 | 30 | 59 |

## License

MIT © 2026 Kiruban Premkumar — see [LICENSE](LICENSE). The application skeleton comes from the Phoenix generator,
MIT © 2014 Chris McCord — see [LICENSE-PHOENIX.md](LICENSE-PHOENIX.md).
