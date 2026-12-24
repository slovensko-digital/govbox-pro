# 01 Overview

## System map

```mermaid
flowchart TD
  user([User in a tenant])
  admin([Tenant admin])
  integrator([Integrator, API])

  subgraph GBP["govbox-pro (Rails 8.1)"]
    web[Web UI<br/>threads, filters, tags, drafts]
    api[API<br/>/api/*]
    bus{{EventBus}}
    jobs[[GoodJob jobs + cron]]
    search[(Searchable::MessageThread<br/>Postgres)]
  end

  sksk[slovensko-sk-api<br/>GB_API_URL]
  fsapi[fs-api<br/>FS_API_URL]
  arch[govbox-pro-archiver<br/>ARCHIVER_API_URL]
  pdf[PDF visualization<br/>PDF_DISPLAY_URL]
  hooks[Customer webhooks]
  autogram[Autogram<br/>signing on the user's device]

  user --> web
  admin --> web
  integrator --> api
  web --> bus
  api --> bus
  bus --> jobs
  jobs -- edesk folders, messages,<br/>delivery notifications, submit --> sksk
  jobs -- boxes, forms, validate, submit --> fsapi
  jobs -- validate, extend signatures --> arch
  jobs --> pdf
  jobs -- automation webhooks --> hooks
  jobs --> search
  web -. sign .-> autogram
```

## Main concepts

| Concept | Code | Notes |
|---|---|---|
| Tenant, users, groups | `Tenant`, `User`, `Group`, `GroupMembership` | Groups grant access to boxes and tags |
| Box | `Box`, `Upvs::Box`, `Fs::Box` | A slovensko.sk e-desk or a Finančná správa box, with an `ApiConnection` |
| Message thread, message | `MessageThread`, `Message`, `MessageObject` | Messages from all sources are shown as threads |
| Tags | `Tag` and its subclasses (`SimpleTag`, `SignatureRequestedTag`, ...) | Drive filters, workflow and permissions |
| Draft, submission | `MessageDraft`, `Upvs::MessageDraft`, `Fs::MessageDraft` | Validated and submitted by jobs |
| Automation | `Automation::Rule`, `Condition`, `Action`, `Webhook` | Rules run on bus events |
| Audit | `AuditLog::*` | Written by `EventBus` subscribers |

## Flows

### slovensko.sk sync (`Govbox::*`)

`Govbox::SyncAllBoxesJob` (cron every 2 hours when `AUTO_SYNC_BOXES=ON`) → `SyncBoxJob` per box → `SyncFolderJob`
per e-desk folder → `DownloadMessageJob` → `ProcessMessageJob`. Processing creates the thread and message,
links related messages, authorizes delivery notifications when allowed, and downloads form documents
(`Upvs::DownloadFormRelatedDocumentsJob`). All calls go through `Upvs::GovboxApi` to slovensko-sk-api.

### Finančná správa (`Fs::*`)

`Fs::SyncAllBoxesJob` (daily 00:30) syncs FS boxes; `Fs::BoxifyAllApiConnectionsJob` (daily 06:00) loads new
boxes for FS API connections. A new FS draft triggers `Fs::ValidateMessageDraftJob`; submission goes
`SubmitMessageDraftJob` → `SubmitMessageDraftStatusJob` → `SubmitMessageDraftResultJob`. All calls go to fs-api.

### Events and automation

Controllers, models and jobs publish named events on `EventBus`. Subscribers in `app/lib/event_bus.rb`
enqueue jobs (validation, reindexing, archiving), write `AuditLog` records, and pass events to
`Automation::ApplyRulesForEventJob`, which evaluates tenant rules and may fire webhooks
(`Automation::FireWebhookJob`).

### Search

`Searchable::MessageThread` keeps a denormalized row per thread (title, content, tags, note).
`Searchable::ReindexMessageThreadJob` refreshes it after changes.

### Archiving

`Archivation::ArchiveAllArchivedMessageThreadsJob` (daily 03:30) sends signed documents of threads marked for
archiving to govbox-pro-archiver, which validates and extends the signatures.

## Scheduled jobs

| Cron (server time) | Job | Condition |
|---|---|---|
| every 2 h at :01 | `Govbox::SyncAllBoxesJob` | `AUTO_SYNC_BOXES=ON` |
| 00:30 | `Fs::SyncAllBoxesJob` | `AUTO_SYNC_BOXES=ON` |
| 01:30 | `Upvs::FetchFormRelatedDocumentsJob` | `AUTO_SYNC_UPVS_FORMS=ON` |
| 02:30 | `Fs::FetchFormsJob` | `AUTO_SYNC_FS_FORMS=ON` |
| 03:30 | `Archivation::ArchiveAllArchivedMessageThreadsJob` | always |
| 04:30 | `DeleteExpiredExportsJob` | always |
| 06:00 | `Fs::BoxifyAllApiConnectionsJob` | always |
| 07:30 | `Govbox::CheckMessagesMappingJob` | always |

## Open questions

- Which deployment uses which slovensko-sk-api instance (public or premium) for `GB_API_URL`.
