# GovBox Pro

Rails 8.1 app for working with messages from slovensko.sk and Finančná správa boxes: threads, tags,
automation rules, signing, drafts and submissions, archiving. How it works: [`docs/how-it-works/`](docs/how-it-works/).
User docs (Slovak) live in `docs/docs/`; specs and change proposals in `openspec/`.

## Commands

```bash
docker compose up -d                 # Postgres
bin/rails db:setup
bin/rails test                       # unit and integration (Minitest, fixtures)
bin/rails test:system                # system tests
bundle exec brakeman                 # must stay clean
```

## Rules

- Features and behaviour changes start as an OpenSpec change in `openspec/changes/`; read `openspec/specs/` first.
- Side effects go through `EventBus` (`app/lib/event_bus.rb`): publish an event, subscribe a job. Every
  user-visible change that matters for audit gets an `AuditLog::*` subscriber there.
- Background work runs on GoodJob; recurring jobs are in `config/application.rb` (`good_job.cron`).
- Never change: `.github/`, `config/credentials*`, `security/`, `AGENTS.md`, `CODEOWNERS`.
- This repo is public. No real box data, message content or certificates in code, fixtures or PRs.

## Docs to update with the code

| When you change | Update |
|---|---|
| `app/jobs/govbox/*`, `app/lib/upvs/*`, `app/models/govbox/*`, `app/models/upvs/*` | `docs/how-it-works/01-overview.md` (slovensko.sk sync) |
| `app/jobs/fs/*`, `app/lib/fs/*`, `app/models/fs/*` | `01-overview.md` (Finančná správa) |
| `app/lib/event_bus.rb`, `app/models/automation/*`, `app/jobs/automation/*` | `01-overview.md` (events and automation) |
| `good_job.cron` in `config/application.rb` | `01-overview.md` (scheduled jobs) |
| `app/jobs/archivation/*`, `app/lib/archiver/*` | `01-overview.md` (archiving) |
