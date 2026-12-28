# Spec Delta

## Purpose

Defines the relation between a user and their personal group.

## ADDED Requirements

### Requirement: One user per personal group

Every user SHALL have exactly one personal group and every personal group SHALL have exactly one member. The personal group SHALL be created with the user and deleted with the user. Membership in other group types SHALL NOT be affected.

#### Scenario: Account is created
- **WHEN** a user is created
- **THEN** they are the only member of one new personal group

#### Scenario: Second member
- **WHEN** another user is added to a personal group
- **THEN** the change is rejected

#### Scenario: Second personal group
- **WHEN** a user who has a personal group is added to another one
- **THEN** the change is rejected

#### Scenario: Account is deleted
- **WHEN** a user is deleted
- **THEN** their personal group is deleted and their other groups are kept

### Requirement: Personal membership cannot be removed

A personal membership SHALL NOT be removed or moved to another group or user while its user exists. A change of several groups at once that would remove the personal membership SHALL be rejected as a whole.

#### Scenario: Admin removes a personal membership
- **WHEN** an admin tries to remove a user from their personal group
- **THEN** the request is denied

#### Scenario: Groups are replaced at once
- **WHEN** the groups of a user are replaced with a list without their personal group
- **THEN** none of their groups change

### Requirement: Ambiguous personal groups are not resolved silently

When existing data links a user to several personal groups, or a personal group to several users, the system SHALL raise an error instead of choosing one of them.

#### Scenario: User has two personal groups
- **WHEN** the personal group of such a user is needed, for example for a signature request
- **THEN** an error is raised and no recipient is chosen
