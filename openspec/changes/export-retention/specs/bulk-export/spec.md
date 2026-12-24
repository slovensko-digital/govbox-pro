# Spec Delta

## Purpose

Defines how long a finished bulk export is available for download and what the user sees afterwards.

## ADDED Requirements

### Requirement: Retention of finished exports

The file of a finished export SHALL be available for download until the end of the 30th day after the export was finished and SHALL be deleted afterwards. This SHALL also apply to exports of users who no longer exist. The export record and its notifications SHALL be kept.

#### Scenario: Last day
- **WHEN** 30 days have passed since the day the export was finished
- **THEN** the export can still be downloaded that day

#### Scenario: After the last day
- **WHEN** the last day is over
- **THEN** the daily job deletes the file

#### Scenario: User was deleted
- **WHEN** the user who made the export no longer exists
- **THEN** the file is still deleted after its last day

### Requirement: Availability in the notification

The notification about a finished export SHALL show the last day the export can be downloaded. After that day it SHALL say that the export was deleted and SHALL offer a new export with the same settings instead of the download link.

#### Scenario: Export is available
- **WHEN** the user opens the notifications by the last day
- **THEN** the notification links to the download and shows the last day

#### Scenario: Export was deleted
- **WHEN** the user opens the notifications after the last day
- **THEN** the notification says the export was deleted, has no download link and offers a new export
