# Invoice Ninja

> **Proposed compatibility change: PHP 8.3 minimum (was 8.2).** Use PHP 8.3–8.5 for source installs; the release image stays on 8.4 and updates to 8.4.29. For source installs run both `composer install` and `composer --working-dir=tools/verifactu --no-plugins install --no-scripts`. The image installs both locks.

This repo is set up for one source repo and one production image:

1. Clone or pull this repo locally from `main`.
2. Make your code or branding changes.
3. Test locally.
4. Build the Docker image locally for `linux/amd64`.
5. Push the image to GitHub Container Registry.
6. Push the source changes to GitHub on `main`.
7. Hetzner pulls the image and restarts the containers.

## Build the image

```bash
docker buildx build \
  --platform linux/amd64 \
  -t ghcr.io/integratecore/invoiceninja:latest \
  --push .
```

## Deploy on Hetzner

```bash
cd /srv/invoiceninja
docker compose down --remove-orphans || true
docker system prune -af --volumes
docker pull ghcr.io/integratecore/invoiceninja:latest
docker compose up -d
docker system prune -af --volumes
```

## Notes

- Keep `.env`, storage files, database data, and backups on the server only.
- Production runs PHP-FPM, Nginx, the queue worker, and the scheduler inside the image.
- Production uses `ghcr.io/integratecore/invoiceninja:latest`.

## Dev branch

The `dev` branch is for the on-prem test server on `brates-server`.

- Pushing to `dev` builds and publishes `ghcr.io/integratecore/invoiceninja:dev`.
- `brates-server` polls the `dev` branch every 5 minutes, pulls the new image when it changes, and restarts the local dev stack.
- Dev access stays on the local network and does not touch production.
