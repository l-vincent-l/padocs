# An administrator role

Prerequisite for all other [Administration](README.md) features. See
[ADR 0017](../../../docs/adr/0017-administrator-role.md).

## Design

- Defined by an environment variable `ADMIN_EMAILS` (comma-separated email
  addresses), checked on each request.
- An account is an administrator only while its address is listed in
  `ADMIN_EMAILS` **and confirmed** (preventing someone from registering that
  address first without controlling its inbox).
- Do **not** grant admin to the first registered account (on a new instance,
  whoever arrives first would own it).
- Removing an address from `ADMIN_EMAILS` revokes the role at the next
  restart.
- Later: optionally add a page to appoint additional administrators stored in
  the database, with `ADMIN_EMAILS` still bootstrapping the initial ones.

## UI & access

- Administrators get an "Administration" entry in the menu.
- Administrators can access LiveDashboard without separate HTTP Basic
  credentials.
