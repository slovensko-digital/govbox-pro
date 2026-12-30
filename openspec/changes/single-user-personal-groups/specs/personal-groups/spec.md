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

### Requirement: Admin cannot change personal memberships

A membership in a personal group SHALL NOT be added or removed through administration.

#### Scenario: Admin adds a member to a personal group
- **WHEN** an admin tries to add another user to a personal group
- **THEN** the request is denied

#### Scenario: Admin removes a personal membership
- **WHEN** an admin tries to remove a user from their personal group
- **THEN** the request is denied
