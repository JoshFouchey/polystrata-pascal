# Upgrading PolyStrata on the P100

The server's compose file pins an exact image tag (the PolyStrata commit), so nothing
changes until you change that tag. Rolling back is changing it back.

## 1. See what changed upstream
- Compare: https://github.com/simplexai-labs/PolyStrata/compare/<current-sha>...main
- Re-read docs/OLDER_GPUS.md (Pascal notes) and docs/models/qwen4.md (new flags, file changes).
- The weekly `:edge` build tells you whether `main` still compiles for sm_60
  (a failed Monday run = don't upgrade yet).
- The Monday build also moves `:latest` to PolyStrata's current `main`. If the compose file
  uses `:latest`, `docker compose pull` picks that up; if it pins a `:<short-sha>` tag,
  nothing changes until you edit the tag.

## 2. Build a candidate (doesn't touch :latest)
GitHub → Actions → "build PolyStrata for Pascal" → Run workflow:
- ref: the new full commit SHA (or `main`)
- promote: **unchecked**
Result: `ghcr.io/joshfouchey/polystrata-pascal:<short-sha>`

If the build fails:
- `identifier "__dp4a" is undefined` in another file → add that file to the sed fix in the Dockerfile.
- Anything else → check upstream issues; stay on the current version.

## 3. Test it on the server
In /opt/stacks/ai-server/docker-compose.yml set the polystrata image to the new `:<short-sha>`, then:

```bash
cd /opt/stacks/ai-server
docker compose pull polystrata && docker compose up -d polystrata
docker logs -f polystrata          # wait for "ready"
```

Check: /health responds, a short prompt (tok/s ≈ 60), a long prompt (prefill ≈ 350 tok/s),
expert cache hit ≈ 95%, and answers look right. Compare against the numbers in the README.

If qwen4.md mentions tokenizer or pack changes, regenerate them with the dev container
(/opt/stacks/polystrata/compose.dev.yaml) by re-running setup with --no-start.

## 4. Keep it or roll back
- Keep: update the "Current version" line in README.md. Optionally re-run the workflow with
  the same ref and promote checked to move `:latest`.
- Roll back: set the image tag back to the previous `:<short-sha>` and
  `docker compose up -d polystrata`.
