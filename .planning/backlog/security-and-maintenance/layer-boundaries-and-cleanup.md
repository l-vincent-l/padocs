# Layer boundaries and API cleanup

Collection of architectural hygiene items:

- Decouple `Padocs` from `PadocsWeb.Gettext`.
- Break the light `Document` ↔ `Files` dependency cycle.
- Rename `PadocsWeb.DocServerSupervisor` to a domain name.
- Avoid broadcasting all document lifecycle events on a global `"documents"`
  PubSub topic (relates to
  [sub-documents/live-sidebar.md](../sub-documents/live-sidebar.md)).
- Standardize actor-first `(user, ...)` arguments and a `Document` changeset.
- Clean up minor LiveView leftovers:
  - direct `handle_info/2` call from `handle_event/3`;
  - recursive `handle_params/3`;
  - raw `<form method="post">` in `PreferencesLive` and `Layouts`.
