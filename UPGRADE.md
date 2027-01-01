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

---

# Upgrading Strata-NariQ on the P100

Strata-NariQ is the second engine (compose service `strata-nariq`, profile `nariq`), built by
`.github/workflows/build-nariq.yml` from `nariq/`. Unlike PolyStrata, **nothing updates on its own**:
there is no weekly build and the source fork does not sync itself. The compose file pins an exact
`:<short-sha>` tag, so nothing changes until you change it.

Source chain:

```
Niko1221/Strata  ->  zzzprojectpage/P100-Strata-Special-Kernels  (vendors a snapshot in engine/qwen4-nariq/)
                 ->  joshfouchey/P100-Strata-Special-Kernels      (fork, pinned SHA)
                 ->  build-strata-nariq workflow                  (manual only)
                 ->  ghcr.io/joshfouchey/strata-nariq-pascal:<short-sha>
```

Upstream Strata changes only reach NariQ when zzzprojectpage re-vendors `engine/qwen4-nariq/`.

## 1. See what changed upstream
- Watch `zzzprojectpage/P100-Strata-Special-Kernels` (Watch → Custom → All activity), or check its commits.
- Only commits that touch `engine/qwen4-nariq/` or `qwen4-35b-a3b-nariq/` matter. Everything else
  (NemoChonk, the CPU-offload `engine/qwen4`, `Dec29 Update/`) does not affect this engine.
- Read the diff of `qwen4-35b-a3b-nariq/README.md` and `REPORT.md` for new flags, env vars, or
  changes to the pack/MTP/extractor tools.

## 2. Sync the fork
On `github.com/joshfouchey/P100-Strata-Special-Kernels` click **Sync fork → Update branch**.
Copy the full 40-character SHA of the commit you want.

## 3. Build a candidate
GitHub → Actions → **build-strata-nariq** → Run workflow:
- src_ref: the new full SHA
- promote: **unchecked**

Result: `ghcr.io/joshfouchey/strata-nariq-pascal:<short-sha>`

If the build fails:
- `extractor_ref_optional.py: expected ...` → the extractor source changed. Update the patch to match;
  do not delete the check.
- `identifier "__dp4a" is undefined` → a file calls dp4a directly (sm_60 lacks it); needs a source patch.
- Other CUDA errors → likely CUDA 12.4 vs the author's 12.9. Stay on the current version. Never
  upgrade the host driver.

## 4. Prepare the server (no GPU needed)
```bash
cd /opt/stacks/ai-server
cp docker-compose.yml docker-compose.yml.bak-$(date +%F-%H%M)
sudo cp polystrata/qwen4-nariq.json polystrata/qwen4-nariq.json.bak-$(date +%F-%H%M)
sudo docker pull ghcr.io/joshfouchey/strata-nariq-pascal:<short-sha>   # ghcr creds are root's
```
- Set the `strata-nariq` image tag in `docker-compose.yml` to the new `:<short-sha>`.
- Merge any new flags/env from the upstream run config into `polystrata/qwen4-nariq.json`, but keep
  the deliberate local differences: `--ple-io direct`, `--max-context 131072`,
  `--conversation-cache-mib 2048`, no vision, `STRATA_PLE_AUTO_RAM=0`.

## 5. Regenerate derived files (only if the tools or formats changed)
If the diff touched `nariq_extract_dense*`, `iq_pack.py`, `qwen4_mtp_rt.py`, or the bundle README
says the pack/MTP format changed, regenerate them. This needs the GPU, so polystrata is stopped.
Keep the old files for rollback:

```bash
cd /opt/stacks/ai-server
docker compose stop polystrata
sudo mv /storage2/ai/strata-nariq-data/derived /storage2/ai/strata-nariq-data/derived.prev
sudo mv /storage2/ai/strata-nariq-data/packs   /storage2/ai/strata-nariq-data/packs.prev
sudo mv /storage2/ai/strata-nariq-data/mtp-1207 /storage2/ai/strata-nariq-data/mtp-1207.prev
mkdir -p /storage2/ai/strata-nariq-data/{derived,packs,mtp-1207}
```
Then run the derive commands from the handoff (Phase F) with the new image.

## 6. Test it
```bash
cd /opt/stacks/ai-server
docker compose stop polystrata
docker compose --profile nariq up -d --force-recreate strata-nariq
docker logs -f strata-nariq        # wait for the server to listen on 8080
```
Check: `/health` responds, `347*89` answers `30883`, MTP acceptance ≈ 70%+, no `out of memory`,
no swap growth. Re-run the benchmark (`bench-engine.sh`, `LABEL=nariq`) and compare with the
previous results.

## 7. Keep it or roll back
- Keep: note the new tag and source SHA in README.md. Delete the `*.prev` folders once you are sure.
- Roll back: set the image tag back and restore the `qwen4-nariq.json` backup. If you regenerated
  derived files, remove the new `derived`, `packs`, `mtp-1207` folders and rename the `*.prev` ones
  back. Then `docker compose --profile nariq up -d --force-recreate strata-nariq`.
- Back to PolyStrata at any time:
  `docker compose --profile nariq stop strata-nariq && docker compose up -d polystrata`.
