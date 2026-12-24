# Proposal

## Why

Finished bulk exports stay in the storage forever, also after the user who made them is deleted. They take up space and keep copies of messages nobody needs anymore. The messages stay in GovBox Pro, so the export can be made again.

## What Changes

- Delete the ZIP file of an export 30 days after the export was finished, with a daily job.
- Show in the notification until when the export can be downloaded.
- Once the export is deleted, say so in the notification and offer a new export with the same settings instead of the download link.

The export records and their notifications are kept.

## Capabilities

### New Capabilities
- `bulk-export`: how long a finished bulk export is available and what the user sees afterwards.

### Modified Capabilities
<!-- None -->

## Impact

- `DeleteExpiredExportsJob` and its cron entry, `Export`, the "export finished" notification.
- The first run after the deploy deletes all existing exports older than 30 days.
