# Hosts to try and document

Each has a page in [docs/deployment/](../../../docs/deployment/), marked not
tried, with what we know: try it, then make it a guide (or drop it, in
[not-considered.md](../../../docs/deployment/not-considered.md)). What a host
must give: "Choosing a host" in
[docs/deployment/README.md](../../../docs/deployment/README.md). The offers
change often: check them when trying.

## Dedicated specs

- [A bare machine without containers](bare-machine-without-containers.md)

## Smaller items

### Railway

([railway.md](../../../docs/deployment/railway.md)): how it deploys with a
volume.

### Koyeb

([koyeb.md](../../../docs/deployment/koyeb.md)): what its volumes allow, first.

### Clever Cloud

([clever-cloud.md](../../../docs/deployment/clever-cloud.md)): the `fly` image
with Litestream at start, to Cellar; first, whether its deploys overlap.

### Scaleway Serverless Containers

([scaleway.md](../../../docs/deployment/scaleway.md)): the same, to its Object
Storage; whether its deploys overlap, the restore at wake-up.

### Litestream at start

([litestream.md](../../../docs/deployment/litestream.md), "Without a persistent
disk"): if a host overlaps its deploys, a lock in the bucket taken at start by
a conditional write, as for
[several nodes](../hosting-multi-node/object-store-log.md).

### A bare machine at a cloud

([bare-machine.md](../../../docs/deployment/bare-machine.md)): `cloud-init.yaml`
was tried in a local virtual machine only (Debian 13, Caddy's own
certificates). Still to try at a cloud, with Let's Encrypt and the host's S3
for Litestream; and on Ubuntu 24.04 (Podman 4.9).

### A YunoHost package

([yunohost.md](../../../docs/deployment/yunohost.md)): `padocs_ynh`, with a
release per architecture built by a workflow (reusing the release workflow in
[bare-machine-without-containers.md](bare-machine-without-containers.md)).

### Let's Encrypt on Dokku

The plugin was not tried (it needs a public domain); HTTPS was tried with a
self-signed certificate.
