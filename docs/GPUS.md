# Which GPU to ask for

Read off `sacctmgr show qos ... -p` and `sinfo -p gpu_partners` on 2026-12-11. Re-check with the commands at the
bottom before trusting it — limits change.

Everything here is for **`--partition=gpu_partners --qos=short_gpu`**, which is what `advisor/paths.slurm` asks
for. The wall limit under that QOS is **2 hours for every card**; the card changes how many you get at once, not
how long each runs.

## The table

| `--gres=gpu:<name>:1` | VRAM | you get | whole QOS | on the cluster | fits Qwen2.5-72B-AWQ (~40 GB)? | speed each | **total throughput** |
|---|---|---|---|---|---|---|---|
| `rtx_6000_pro` | ~96 GB | **8** | 12 | 23 | yes, comfortably | medium | **best — use this** |
| `h200` | ~141 GB | 2 | 4 | 15 | yes, easily | fastest | poor: only 2 |
| `h100` | ~80 GB | 2 | 2 | 8 | yes | fast | poor: only 2, and 2 is the whole QOS |
| `l40s` | ~48 GB | 4 | 8 | 88 | tight — ~8 GB left for KV cache | slow | fallback; most plentiful card |
| `a10` | ~24 GB | 4 | 8 | 8 | **no** | — | not for a 72B model |
| `a30` | ~24 GB | 4 | 4 | 4 | **no** | — | not for a 72B model |
| `a100` | — | **0** | 0 | 0 | — | — | not available under this QOS |

Total across all types under `short_gpu` is 24 per user, so cards can be mixed: 8 `rtx_6000_pro` + 2 `h200` +
2 `h100` + 4 `l40s` is legal and is the most a 72B job can hold at once.

**The counter-intuitive bit: h200 is the fastest card and the worst choice.** Two of them beat by eight of
something slower. Pick on `you get x speed each`, never on speed alone. h200 is also the most expensive by
billing weight (120, against 70 for `rtx_6000_pro` and 40 for `l40s`).

## Always name the job after its shard

```bash
sbatch --job-name=card-s$K --gres=gpu:rtx_6000_pro:1 --exclude=gpu42 advisor/paths.slurm
```

`squeue` then reads `card-s3`, `card-s11` instead of `advisor-` for every job. Without it there is no way to
tell which shard a pending job will run, which matters because two jobs writing one shard file corrupts it --
so a queue whose jobs are unlabelled cannot safely be rearranged, only left alone or cancelled whole. The only
fallback is guessing from which output file was written most recently, and a card job writes every 256 papers
(about 22 minutes), so recency is ambiguous for anything under half an hour.

`#SBATCH --job-name` cannot read a shell variable -- the directives are parsed before the script runs -- so this
has to be a command-line flag, like `--gres` below.

## Picking a card without editing the slurm file

A command-line `--gres` overrides the `#SBATCH --gres` line, so nothing in the repo needs changing:

```bash
STEP=cards SHARD=$K/16 ABSTRACTS=... sbatch --gres=gpu:rtx_6000_pro:1 --exclude=gpu42 advisor/paths.slurm
```

`#SBATCH` directives are read before the script runs, so an environment variable cannot set the GRES. It has to
be a command-line flag.

## Other QOS worth knowing

| QOS | wall | GPUs per user | catch |
|---|---|---|---|
| `short_gpu` | 2 h | 24 (8 `rtx_6000_pro`) | the default here; short wall is the real constraint |
| `scavenger_gpu` | **4 days** | **12** (any type) | preemptible — jobs can be killed at any moment |
| `partner_gpu` | 3 days | 4 (any type) | may need a partner account; test before relying on it |

**`scavenger_gpu` is usually the right trade for carding.** Preemption normally rules it out, but a card job
writes every 256 papers and `--resume` picks up where it stopped, so a killed job costs at most 256 cards. The
4-day wall also means a whole shard finishes in one go instead of dying at 1:55 and needing resubmission.

```bash
sbatch --qos=scavenger_gpu --time=24:00:00 --gres=gpu:rtx_6000_pro:1 --exclude=gpu42 advisor/paths.slurm
```

Note `--no-requeue` in `paths.slurm`: a preempted job dies rather than returning to the queue. Resubmit the same
loop and `--resume` handles the rest.

## Sizing a run

About **700 cards per GPU-hour** for v5 cards with Qwen2.5-72B-AWQ on an h200 (measured 2026-12-10: 1,280 cards
in a 1:55 job; 9,472 cards in 7 hours on 2 GPUs). So:

- one 2 h job ≈ 1,300 cards
- 54,000 cards ≈ 77 GPU-hours
- on 2 GPUs: a day and a half. On 10: about 8 hours.

A 16-shard split gives 3,380 papers per shard, which does **not** fit a 2 h wall — each shard needs about three
submissions. That is fine with `--resume`; just re-run the identical loop.

## Re-checking all of this

```bash
sacctmgr show qos format=Name,MaxWall,GrpTRES,MaxTRESPU,MaxJobsPU -p | grep -E '^(Name|short_gpu|scavenger_gpu|partner_gpu)'
sinfo -p gpu_partners -o "%n %G %t" | sort      # what exists, and what is busy
scontrol show partition gpu_partners | grep -E 'AllowQos|TRES='
squeue -u $USER                                  # PD with (QOSGrpGRES) means a limit above, not a busy cluster
```

`QOSGrpGRES` in the pending reason is the giveaway: the job is waiting on a QOS limit, not on free hardware.
Switching card type fixes it immediately; waiting does not.
