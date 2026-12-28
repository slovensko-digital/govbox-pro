# Proposal

## Why

A personal group stands for one user, but nothing prevents it from having more members, or a user from having more personal groups. The app then picks one of the groups, so a signature request can reach the wrong person.

## What Changes

- Validate that a personal group has exactly one member and a user exactly one personal group, when the account is created and when memberships change later.
- Refuse to remove or move a personal membership. The personal group is deleted only together with its user.
- Raise an error instead of picking a group when existing data is ambiguous.

Other group types work as before. The rule is enforced in the application, without a database constraint.

## Capabilities

### New Capabilities
- `personal-groups`: the relation between a user and their personal group.

### Modified Capabilities
<!-- None -->

## Impact

- `GroupMembership`, `Group`, `UserGroup`, `User` and the admin policy for group memberships.
- Existing memberships have to be checked, and ambiguous ones resolved by hand, before the deploy.
