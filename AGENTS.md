# IntegrateCore release workflow

For a request to deploy to development and production, push the fix to `dev`, wait for the GitHub Actions **Release** run for that commit, then fast-forward `main` to the verified commit and wait for its **Release** run. Check the result of both deploy jobs. Report the commit and run links. Reconcile any divergent commits before pushing. Use normal pushes that preserve branch history.

The production branch is `main`. Upstream stable updates come from `invoiceninja/invoiceninja:v5-stable`. The React revision is pinned in `scripts/integratecore-release/ui-revision`. See [the release guide](docs/integratecore-releases.md) for checks and recovery.
