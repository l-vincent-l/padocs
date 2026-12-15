# Registrations, invitations, approvals, and allowed domains

Depends on [An administrator role](admin-role.md). Every registration path
(password, magic link, GitHub/GitLab OAuth) must enforce these rules.

## Control the opening of registrations

- Modes: **open**, **by invitation only**, or **closed**.
- Configured by the administrator on a dedicated settings page (stored in the
  database, with a default from an environment variable).
- When closed, the registration page states it clearly and sign-in by magic
  link or OAuth creates no new account.

## Invitations

- An administrator (optionally any member) invites an email address:
  - sends an email with a single-use, expiring link;
  - allows registering even when registrations are closed;
  - listed on the admin page with actions to resend or revoke.
- Consider turning "share a document with an email address without an account"
  into an invitation as well.

## Approval of registrations

- Separate from email confirmation (already implemented, 7-day expiry):
  - a new account waits for administrator approval before using Padocs;
  - an admin page lists pending accounts;
  - approved users receive an email; administrators are notified of each new
    registration.

## Allowed email domains

- Restrict registration to specific domains (e.g. `example.org`, optionally
  its subdomains).
- Other addresses are either rejected immediately or routed to the approval
  queue above.
- Enforced on registration, email change, and OAuth sign-in (using the
  verified email address).
