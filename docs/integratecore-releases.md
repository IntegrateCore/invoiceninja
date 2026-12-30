# Deploying IntegrateCore Invoice Ninja

> **Proposed compatibility change: PHP 8.3 minimum (was 8.2).** Use PHP 8.3–8.5 for source installs; the release image stays on 8.4 and updates to 8.4.29. For source installs run both `composer install` and `composer --working-dir=tools/verifactu --no-plugins install --no-scripts`. The image installs both locks.

This follows upstream 5.14.3. Check any independent consumers before merging. Verifactu uses xmlseclibs 5.0.3 with phpseclib 3 in a separate autoloader so Socialite retains phpseclib 4. Audit both locks (also run `composer --working-dir=tools/verifactu audit --locked`). The verifier accepts only the application's whole-document RSA-SHA256 profile using a configured certificate. Recheck third-party formats before relying on them.

Before any future rollout, update the privileged release receiver's runtime checks to match this image. This PR does not deploy or change installed receivers.

A push to `dev` deploys to the on-prem development server. A push to `main` deploys to Hetzner. GitHub Actions reports success after the target runs the expected image, its migrations are complete, and its health, login and portal endpoints respond. See the [Release runs](https://github.com/IntegrateCore/invoiceninja/actions/workflows/release.yml).

## Ship a fix

1. Start from the latest `dev`. Use a normal Git merge to preserve upstream and IntegrateCore history. Pull requests to either release branch run the focused regression suite on disposable MySQL.
2. Push the change to `dev`. Wait for its **Release** run to succeed.
3. To promote, fast-forward `main` to that exact SHA. The workflow reuses the digest from the successful development deployment. When branches have diverged, reconcile changes with a merge and test that commit on development before promotion.
4. For a production-only push, the workflow builds and tests the new revision before deployment. A failed dev run for the same revision blocks promotion. Rerun a failed job after resolving its cause. Check the Actions run for the exact branch and SHA.

The candidate uses the backend SHA and the public UI commit in `scripts/integratecore-release/ui-revision`. It builds the portal and React UI, tests the customized application and PHP runtime, publishes to private GHCR, then boots the registry digest against a second empty database. The successful deployment receipt holds source revisions, PHP base and image digest. Once a receipt expires, Actions rebuilds and verifies the exact inputs.

Development builds publish a private Docker build cache after the image passes the fresh-database check. Builds reuse matching layers between pushes and refresh system packages on the first build each ISO week. Each deployment still selects an immutable image digest.

## Updating from Invoice Ninja

Fetch the official `invoiceninja/invoiceninja` repository and merge its `v5-stable` branch into your development work. Review paths edited on both sides, especially API routes, branding, translations and client settings. Re-run the customization tests. Update the UI pin separately when changing the React source.

## Host configuration and recovery

Development and production have separate GitHub environments and SSH keys restricted to one fixed release receiver. The development connection uses a separate relay key limited to the on-prem SSH endpoint over the existing tailnet. Both SSH host keys are pinned. The targets use the deployment job's short-lived read-only registry credential in a temporary Docker configuration.

The installed receiver, host script and common functions live under `/usr/local/libexec/invoiceninja-release/`. The host administrator uses `scripts/integratecore-release/install-host.sh` to install revisions to that privileged component. An application push can deliver a tested image. The deploy key only accepts the receiver protocol. Host deployment logs stay in `/var/log/invoiceninja-release/`.

Before rolling out the PHP 8.4.29 image, ensure both installed release receivers have the matching reviewed runtime profile from this revision. The old profile rejects a new base digest. The app build also checks production Composer requirements against the actual image PHP and extensions, not the Composer resolution floor.

Each host saves its Compose configuration, environment, previous image reference, checked database dump and storage archive under the Compose project's private `releases/` directory. Compose pins the new image by digest. If a release fails after the application stops, inspect `releases/recovery-required` and its attempt directory. The `candidate-start-attempted` marker covers migrations as well as application startup. Verify schema and storage compatibility before selecting the old image. Restoring a database or storage can discard subsequent writes and needs an explicit recovery decision.

The on-prem host reserves 4 GiB of free disk space and Hetzner reserves 6 GiB. If a first pull crosses that threshold, the host releases its unused local copy of that new digest before reporting the failed deployment. The tested image remains in private GHCR.
