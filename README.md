Polystrata-pascal

Prebuilt PolyStrata Docker image for Pascal GPUs (Tesla P100, sm_60), built in GitHub Actions.

**Current version:** `73d9d188196bdb44047edaa1eba1cef7214b1b44`

## Reference numbers (P100, qwen4)

| Check | Expected |
|---|---|
| Short prompt generation | ~60 tok/s |
| Long prompt prefill | ~350 tok/s |
| Expert cache hit | ~95% |

See [UPGRADE.md](UPGRADE.md) for how to upgrade or roll back.
