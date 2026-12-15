# A bare machine without containers

## 1. Release built by a workflow

Publish a `.tar.gz` for Debian 13 (`amd64` and `arm64`) with each version (a
GitHub release).

On the machine, neither Elixir nor Node is required:
- unpack the archive in `/opt/padocs`;
- run a systemd unit (`bin/migrate`, then `bin/server`, as a dedicated user,
  with a stop timeout allowing the last saves to flush);
- put Caddy in front;
- provide a cloud-init file as well (similar to `cloud-init.yaml`);
- run Litestream as a binary with its own systemd unit.

The same release workflow also serves the YunoHost package (`padocs_ynh`).

## 2. Annex: building on the machine from sources

Document building directly from source as an annex:
- Erlang and Elixir installed via `mise` (Debian's packages are too old:
  Elixir 1.18, OTP 27);
- Node and npm for the assets (the NIFs of Tantivy, Yex and Typst come
  precompiled);
- then `mix assets.deploy` and `mix release`.

The versions follow the `Dockerfile`'s.

Costs to state clearly in the guide:
- about 2 GB of memory and ~15 minutes on 2 virtual CPUs to build;
- compilers present on the server;
- manual updates (pull, build, restart) with no automatic rollback when a new
  version fails.
