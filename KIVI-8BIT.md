# KIVI-8 G128 for Granite 4.2, Muse Glimmer 1.5 and Qwen3.8

## Summary

KIVI-8 compresses the **key/value cache**, not the model weights. These
engines adapt [KIVI's asymmetric quantization and residual windows](https://arxiv.org/abs/2402.02750)
to 8-bit codes and groups of 128. Switching cache profiles requires no
new weight conversion, calibration or fine-tuning.

| Gateway model ID | Global K/V | Active tokens | Managed compaction | K/V reservation |
| --- | --- | ---: | ---: | ---: |
| `granite-4.2-30b-512k-q4_k_m` | FP16 | 278,528 | 262,144 | 68 GiB |
| `granite-4.2-30b-512k-kivi8-g128-q4_k_m` | KIVI-8 | **524,288** | 262,144 | **66.03125 GiB** |
| `muse-glimmer-1.5-30b-q4_k` | FP16 | 1,048,576 | 524,288 | 13.08 GiB |
| `muse-glimmer-1.5-30b-kivi8-g128-q4_k` | KIVI-8 | 1,048,576 | 524,288 | **6.78 GiB** |
| `qwen3.8-27b-512k-q4_k_m` | FP16 | 524,288 | 262,144 | 32 GiB |
| `qwen3.8-27b-512k-kivi8-g128-q4_k_m` | KIVI-8 | 524,288 | 262,144 | **16.5078125 GiB** |

- **[Granite Extended](#granite-42-30b-extended)** shares Q4_K_M weights.
  KIVI expands the active window to the full 512K managed context, but
  reserves another 10 GiB for prefill. The ordinary 68 GiB cache covers
  fewer positions; an FP16 cache at 512K would need 128 GiB.
- **[Muse Glimmer](#muse-glimmer-15-30b)** shares Q4_K text weights and
  the vision tower. Its experimental KIVI profile reduces the reservation
  by 48.1% at the **same** context length. Discovery lists FP16 K/V first.
- **[Qwen3.8 YaRN 512K](#qwen38-27b-yarn-512k)** shares Q4_K_M weights,
  vocabulary and vision assets with ordinary Qwen3.8. Only its 16 full-attention
  layers use KIVI; the 48 DeltaNet layers are unchanged. This experimental
  profile saves 48.4% of the K/V reservation, not of total model memory.
  Prefill adds a file-backed dense copy of one layer's K/V: 128 MiB for
  every 32,768 positions a conversation reaches, 2 GiB at 512K.

Active tokens include the prompt and generated reply. Managed compaction
is a Moirai policy, not a standalone engine limit. Reservations are not
measurements of resident memory or occupied disk space.

## Prefill and replay progress

Before the first reply token, `moirai-chat` updates one terminal line
about once a second as GPU work completes. Redirected output gets separate
lines. For example:

```text
[prefilling 2048/8192 tokens (25.0%)]
[replaying 4096/8192 tokens (50.0%)]
```

These are two different cases:

- **Prefilling** means the engine is reading new input. It can appear
  after a successful checkpoint restore without any history replay.
- **Replaying** means the engine is reading previously stored history,
  or the gateway has rendered the conversation into a fresh prompt. The
  latter can start at offset zero, for example after switching profiles.

`total` is the work left at submission, excluding the restored prefix.
`current` counts completed work in token-equivalents, including completed
layers within a batch. `100 * current / total` measures prefill work, not
context occupancy, time remaining or a safe checkpoint offset. A short
prompt may finish without a progress frame.

The C and Python gateways start a **10-second inactivity timer** when the engine accepts
the prompt. There is no overall limit on time to first token (TTFT) or
reply duration. An increasing count for the same total or a nonempty
text or control token renews the timer. Zero, repeated or decreasing counts
and partial frames do not. `reply_timeout` can shorten this window; older
values such as `1800` cannot extend it. Startup, queueing and tool execution
have separate limits.

If the gateway reports `timed out waiting for the reply: no progress for 10 seconds`,
it saw no qualifying update during that interval. The gateway stops the
stalled engine without committing the partial reply. Check that the engine,
output frontend, gateway and chat client were upgraded together. An older
engine can be doing work without reporting it.

The [frontend protocol](ananke/docs/PROTOCOL.md#reading-replies) uses
`SI current/total SUB` for new input and `SO current/total SUB` for replay.
The [native gateway](moirai/NATIVE_PROTOCOL.md#73-events) sends `progress`
events separately from assistant text. Streaming proxies preserve them as
`: moirai-progress` comments.

In M5 Max gateway checks, Granite KIVI sent 17 prefill updates for 6,920
tokens before the first reply piece at 18.97 seconds. Muse KIVI sent 22
replay updates for 4,429 tokens before the first piece at 20.83 seconds.
Both finished normally. With the engine deliberately silent, both gateways
timed out in about 10 seconds, before the first token or mid-reply.

## Why KIVI-8 works here

All three models use grouped-query attention, but the amount of history read
per generated token differs substantially:

| Dimension | Granite 4.2 30B | Muse Glimmer 1.5 30B | Qwen3.8 27B |
| --- | ---: | ---: | ---: |
| Decoder layers | 64 | 52 | 64 |
| Global / sliding attention layers | 64 / 0 | 13 / 39 | 16 / 0 |
| Recurrent layers | 0 | 0 | 48 |
| Hidden width | 4,096 | 6,656 | 5,120 |
| Query heads | 32 | 32 | 24 |
| Key/value heads | 8 | 2 | 4 |
| Query heads per KV head | 4 | 16 | 6 |
| Coordinates per head | 128 | 128 | 256 |
| Values per K or V row per layer | 1,024 | 256 | 1,024 |
| Vocabulary | 100,352 | 202,048 | 248,320 |

Granite's ordinary FP16 K/V cache stores:

```text
2 * 64 * 1,024 * 2 bytes = 262,144 bytes per token
```

That is 256 KiB per token, or 128 GiB at 524,288 tokens. Muse's global
history grows by only 13 KiB per token in FP16; its local rings stop
growing after 2,048 positions. Compressing history therefore saves much
more decode traffic on Granite at the same length.
Qwen's 16 full-attention layers need 64 KiB per position in FP16; its
DeltaNet recurrent state does not grow with context length.

The profiles quantize the global layers' two streams asymmetrically:

- **Keys:** one affine group per channel over 128 consecutive positions.
- **Values:** one affine group per position and 128-channel block within a KV head.

K quantization follows the temporal axis because nearby positions of one
channel have a useful shared range. V quantization follows the channel axis
because the channels of one value vector have a useful shared range.

## Quantization

Each group stores:

- one FP16 minimum `lo`;
- one FP16 step `step`;
- 128 unsigned 8-bit codes.

The mathematical layout is:

```text
step = FP16((maximum - minimum) / 255)
code = clip(floor((x - minimum) / step + 0.5), 0, 255)
x'   = minimum + step * code
```

A constant group has `step = 0`; all of its codes are zero and every value
reconstructs to the minimum.

Granite and Qwen quantize keys after RoPE. Muse quantizes global keys after
per-head normalization; its global layers do not use RoPE. None of the
profiles materializes the entire history in FP16 during decode.

## Residual windows

K and V keep 128-token FP16 residuals:

- A key group remains FP16 until it contains 128 positions. It is then packed
  into one block.
- V remains FP16 for the most recent 128 positions. When the oldest row
  leaves that rolling window, it is packed.
- A new query attends to the current FP16 K/V before the newest row is added
  to the cache or an expired V row is evicted.
- The next attention step sees only the immutable packed group plus the
  current FP16 residual.

This preserves exact current-token handling and avoids compressing a partial
group with an unstable one-token range.

## Granite 4.2 30B Extended

### Physical layout

The block type and quantization helpers are in
[`moirae/include/kivi_g128.h`](moirae/include/kivi_g128.h). Granite's layout and kernels are in
[`moirae/include/granite_kivi.h`](moirae/include/granite_kivi.h) and
[`moirae/engines/granite-4.2/kernels/common/granite_kivi.metal`](moirae/engines/granite-4.2/kernels/common/granite_kivi.metal).

For each layer in each of the K and V planes:

```text
FP16 tail ring:
  128 positions * 1,024 coordinates * 2 bytes = 262,144 bytes

one compressed block and one KV head:
  128 FP16 (step, minimum) pairs = 512 bytes
  128 * 128 unsigned codes       = 16,384 bytes
  total                          = 16,896 bytes
```

Blocks are contiguous by group and KV head. The V code layout interleaves
four positions so four adjacent values can be loaded as a vector.

At 524,288 positions:

```text
groups per head:       4,096
one layer/plane:       553,910,272 bytes
one complete plane:   35,450,257,408 bytes
K + V reservation:    70,900,514,816 bytes = 66.03125 GiB
```

The two planes are separate Metal buffers, each below the M5 Max buffer
limit.

At steady state, the profile reserves approximately 132.0625 KiB of K/V
mapping per token across all 64 layers, versus 256 KiB for FP16. That is a
48.413% mapping reduction at the same 512K capacity.

### Live decode traffic

The bandwidth benchmark counts only the active cache rows, rather than the
full reserved mapping. For `n` preceding tokens:

```text
tails = n % 128 + min(n, 128)
codes = (2 * n - tails) * 1,024
live_KV_bytes =
  64 * (codes + (codes / 128) * 4 + tails * 1,024 * 2)
```

Here `codes` includes K and V; four metadata bytes are counted for each
128-code group. The residual is FP16 in both planes. At 32,758 preceding
tokens the first decode step reads about 4.443 GB (4.138 GiB) of live K/V.

Weight traffic is counted separately as 17,486,661,888 bytes per generated
token: the actual AOT tensors plus one embedding row, excluding file padding
and the rest of the embedding table.

### Native prefill

The compressed cache is not expanded wholesale.

1. The prompt is copied to immutable token-ID storage once.
2. Each transformer layer expands only its own prior compressed K/V into
   dense staging buffers.
3. The incoming prompt uses 2,048-token chunks below 16K and 4,096-token
   chunks for longer submissions. `MOIRAE_GRANITE_PREFILL_CHUNK` accepts
   1-4,096 and overrides the automatic boundary.
4. For multi-chunk prompts, hidden and normalized activations are saved
   for the next layer.
5. Complete groups are packed after the whole submitted prompt has attended
   to exact FP16 K/V within the prompt.
6. The next layer starts.

Prefill attention reads those staging buffers in 32-key tiles. Where the
Metal 4 cooperative tensor layout allows it, eight SIMD groups take 64
queries of a head and each thread accumulates its share of the PV product
in registers; the results are bit-identical to the earlier 32-query kernel,
which `MOIRAE_GRANITE_ATTENTION_QUERY_TILE=32` selects and which remains
the fallback for any other layout.

This layer-major design retains exact in-prompt prefill attention without
allocating a 512K dense cache for every layer at once. At full active
capacity the two dense per-layer staging buffers occupy 2 GiB, and the
hidden/normalized backing store occupies 8 GiB. The dashboard estimates
95.5 GiB in total, including weights and other activations.

Because [Granite KIVI prefill](moirae/engines/granite-4.2/backend/granite_engine.c)
visits the entire prompt once per layer, finishing a chunk does not mean
those tokens have passed through all 64 layers. For `N` pending tokens,
`L` fully processed layers and `R` rows finished in the next layer:

```text
current = floor((L * N + R) / 64)
total   = N
```

For example, after 16 layers of an 8,192-token prompt, `current` is 2,048.
The backend counts work after Metal completes it, not when commands enter
the queue. This gives intermediate updates without reducing the prompt
chunk size. The ordinary Granite profile instead processes all layers of
one chunk before moving to the next.

### Native decode

The decode kernel operates directly on packed data:

- one threadgroup per KV-head/range;
- 128 threads per group;
- four query heads share one KV head;
- K affine scales are folded into the query;
- V affine offsets are reduced once per softmax weight set;
- at most 40 split ranges at 32K, selected for the M5 Max;
- a four-lane merge combines softmax partials and values.

The current token is read from separate FP16 K/V buffers and is pushed after
attention. K is flushed when the residual reaches a complete 128-position
group. V's oldest raw row is evicted only after the query that must see it
has completed.

### 512K context and compaction

The engine and Moirai use different limits deliberately:

- **Engine active context:** 524,288 prompt plus generated tokens.
- **Managed compaction threshold:** 262,144 tokens, half the configured
  context.
- **Manual compaction:** the `/compact` command forces the same rolling
  in-session summary at an earlier safe boundary.

At the managed threshold, Moirai asks the live session to summarize the
conversation while its K/V cache is still resident, persists the summary,
and starts a fresh managed session. Canonical conversation history remains
unchanged.

Standalone sessions do not receive that policy and can use the full 512K
window. Moirai does not force the backend to stop generation at 50%.

### Quality results

KIVI is lossy. It must be compared with an ordinary cache of the same model
and weights.

#### Granite 4.2 8B reference study

An isolated PyTorch/MPS implementation evaluated the 8-bit G128 variant:

| Measure | Result |
| --- | ---: |
| Compressed-history held-out predictions | 14,472 |
| Token agreement | 99.68% |
| Complete greedy reply matches | 5 / 5 |
| Long-context retrieval cases | 3 / 3 |

That study was on Granite 8B and is useful evidence for the quantization
policy, but it is not a quality proof for the native 30B backend.

#### Granite 4.2 30B native Q4

The Metal Q4_K_M backend was compared with ordinary Granite 4.2 30B
Extended:

- all five installed greedy continuations matched;
- 160 generated tokens matched in total;
- 8K retrieval: both tested facts matched exactly;
- 32K retrieval: both tested facts matched exactly;
- direct and checkpoint-resumed 96-token sampled outputs had the same token
  digest in all tested runs.

The profile has not been evaluated on a full-model 512K prompt. Its 512K
support is a capacity and correctness-capability result, not a claim that
arbitrarily old 512K information is recovered perfectly.

### Bandwidth results

The target was 66% of the M5 Max's rated 614 decimal GB/s:

```text
405.24 GB/s
```

Medians of three pairs of 96-token runs on an Apple M5 Max, 40 GPU cores,
128 GiB unified memory, 2026-12-26:

| Active prompt | Cache mode | Decode | Effective bandwidth | Rated utilization |
| ---: | --- | ---: | ---: | ---: |
| 1,452 | FP16 Extended | 25.60 tok/s | 457.72 GB/s | 74.55% |
| 1,452 | KIVI-8 | 27.98 tok/s | 495.31 GB/s | **80.67%** |
| 32,758 | FP16 Extended | 10.52 tok/s | 274.50 GB/s | 44.71% |
| 32,758 | KIVI-8 | 21.91 tok/s | 480.49 GB/s | **78.26%** |

At 32K the KIVI result was 2.08 times the ordinary Extended decode rate.
These medians used the earlier 278,528-slot reservation; live traffic at a
32K context is unchanged by the later increase to 524,288 reserved slots.

One 32K smoke run after increasing the reservation to 524,288 reached
22.48 tok/s and 492.98 GB/s, with the same 96 sampled token IDs.

### Suspend and resume

Both Granite Extended profiles use `<session>/attention.kv` for two
distinct checkpoint types:

- `GRNPFL01` is the opt-in, one-shot checkpoint at the prefill boundary.
  `--suspend-after-prefill` suppresses progress frames, saves the live K/V
  prefixes, pending token, sampler position, generation cap and history
  identity, then exits without a reply. Restart with `--resume-prefill`
  and the same session ID **without resubmitting the prompt**. An invalid
  pending checkpoint fails explicitly. It is not a fork point.
- `GRNTUR02` is written atomically on a clean backend shutdown after a
  completed reply. It contains the same live K/V prefixes and sampler state
  for exactly that history, but no pending reply. The next ordinary resume
  restores it and pre-fills only the newly appended prompt.

Resume from the prefill checkpoint:

- replays zero prompt tokens;
- restores 4.45 GB at 32K;
- took 1.65 seconds in the measured KIVI runs;
- preserved the generated token stream.

After a 60-second cooldown, resumed KIVI decode reached 20.05 tok/s and
439.84 GB/s (71.63%). That was 8.5% slower than direct decode, despite lower
thermal pressure, so suspend/resume is for releasing memory and stopping
work, not for improving bandwidth.

The completed-turn format deliberately excludes the session ID from its
content digest. `moirai.maintenance fork` can therefore clone `history.tokens`,
`context.meta`, and `attention.kv` with APFS `clonefile()`, give the clone a new
session ID, and resume every branch from the same K/V state. Parent and child
checkpoints remain copy-on-write. The first later clean shutdown in each
branch atomically replaces only its own snapshot. A missing, stale, damaged
or unsupported **completed-turn** snapshot falls back to history replay.
The interactive [`/fork` command](moirai/README.md#session-ownership-and-handoff)
reports `copy-on-write state` or `replay fallback`.

### Benchmark method

Build from the Moirae directory with seed 21:

```sh
make granite_30b_512k_q4_k_m \
  granite_30b_512k_kivi8_g128_q4_k_m \
  SAMPLING=-DMOIRAE_SEED=21

python3 tests/benchmark_granite_kivi.py \
  --profile paired --context both --trials 3 --tokens 96 --cooldown 60
```

The benchmark:

- alternates ordinary and KIVI order between pairs;
- uses temperature 1, top-k 0, top-p 0.95;
- generates 96 tokens;
- measures decode after the 1,452- or 32,758-token prefill;
- checks prompt length, active context, model profile, mapping size, and
  sampling configuration;
- computes decimal GB/s from actual weights plus active K/V;
- records thermal pressure before and after the reply.

For checkpoint timing:

```sh
python3 tests/benchmark_granite_kivi.py \
  --profile paired --context 32k --trials 3 --tokens 96 \
  --cooldown 60 --suspend-seconds 60
```

This is modeled useful bandwidth, not a hardware DRAM counter. It does not
credit prefill traffic, repeated loads, scratch buffers, or unused reserved
cache.

## Muse Glimmer 1.5 30B

### Packed attention and memory

Only the 13 global layers use KIVI. The 39 local layers keep their
2,048-token FP16 rings and rotary positions. They occupy 78 MiB in either
profile. Each global K or V plane per layer starts with a 65,536-byte
FP16 tail. A packed group spans both KV heads and takes `2 * 16,896`
bytes. At 1,048,576 positions the reservation is:

```text
FP16: 78 MiB + 13 * 2 * 1,048,576 * 256 * 2       = 14,040,432,640 bytes
KIVI: 78 MiB + 13 * 2 * (65,536 + 8,192 * 33,792) =  7,280,918,528 bytes
```

Unlike Granite KIVI, Muse processes a chunk through all 52 layers before
starting the next chunk (4,096 tokens by default). Each global layer
attends to the current chunk's FP16 rows before packing them. Earlier
chunks of that same prompt can already be quantized. This avoids
full-prompt staging. Progress counts finished chunks plus the completed
fraction of the current chunk's 52 layers.

Split and flash attention read adjacent channels from packed history
directly, preserving Muse's attention scale and sigmoid output gate.
During single-token decode, each local KV head serves two workgroups of
eight queries. Global single-token attention uses eight-query scalar groups
below 8K positions, then a matrix-unit path that processes all 16 queries
together. Both use up to 256 ranges; multi-token splits retain the 128-range
cap. The matrix path computes FP32 softmax weights, splits each into high/low
FP16 components for the matrix products, and accumulates in FP32. It reuses
the existing partials and merge, without changing cache or checkpoint formats.
The profile also shares Granite's word-level Q4_K unpacking.
For Metal 4 prefill batches of at least 256 tokens, it also shares the
Q4_K/Q4_K_M whole-matrix predecode path: one Q4 matrix is expanded to a
253.5 MiB private FP16 scratch buffer and then used by the direct MPP
product. On the M5 family, Muse uses a 128×32 token/output tile, Granite KIVI
uses 128×64, and Qwen3.8 KIVI Q4_K_M uses 128×48.
`MOIRAE_QWEN_F16_PREFILL_TILE=128x32` restores the shared prior tile and
`64x64` selects the older tile. Up to a K of 24,576 the product's SIMD
groups run without a barrier on every 32-value step of K; Granite's
32,768-wide MLP down projection keeps it, and
`MOIRAE_QWEN_F16_PREFILL_FREE_K=0` restores it everywhere. The output bytes
are the same either way.
Smaller batches use the 128×32 weight-stationary tile from 64 tokens
upward. These paths are prefill-only; one-token decode continues to use
the Muse GEMV.

### Checkpoints, forks and rollback

Muse KIVI keeps its live GPU cache separate from its durable checkpoint. The
live cache is a sparse file in the backends' scratch directory (`MOIRAE_TMP`,
else `/tmp`), mapped shared and unlinked as soon as it is mapped, so a killed
backend leaves nothing there. That volume needs 7.8 GiB free when the
backend starts. The durable files are in the session directory:

- `attention.kv` starts with `MUSKV801`. For each completed group `g`
  (numbered from zero), the engine appends `K[g]` and, when `g > 0`,
  `V[g-1]` for each global layer. The newest values are still in FP16.
- After syncing the sealed groups, the engine atomically publishes
  `mamba.state`. It records the covered history and digest, local rings,
  global FP16 tails and any partially packed V block. Restarts verify the
  covered prefix and ignore unfinished appends beyond it.

A state-assisted `/fork` needs **both files** as well as `history.tokens`
and `context.meta`. Keep the same profile for the parent and child: shared
weights do not make FP16 and KIVI checkpoints interchangeable. If a client
tool call is rejected, Muse can restore the pre-prompt rings, tails, partial
V block, digest and sampler state in process. A visual turn or an unavailable
rollback checkpoint can still require canonical replay.

### Muse performance and quality

The direct comparison used an Apple M5 Max, 128 GiB, Metal 4, on 2026-12-29,
before the progress reporting change. Both profiles used the same Q4_K
weights and matching input histories. Decode rates and reply times are
medians from four alternating pairs per length, with a 37-token follow-up
and 96 greedy output tokens.

| Measurement | 8K FP16 | 8K KIVI | 32K FP16 | 32K KIVI |
| --- | ---: | ---: | ---: | ---: |
| Initial prefill, one run (s) | 39.35 | 38.56 | 161.18 | 164.47 |
| Live decode (tok/s) | 29.99 | **30.59** | 27.75 | **28.55** |
| First reply after restart (s) | 6.70 | **4.37** | 7.56 | **5.26** |
| Checkpoint before cloning (MiB) | 183.53 | **133.25** | 493.90 | **293.29** |

The 8,310- and 32,756-token checkpoints were restored without replay.
Restart timing runs from launching the backend on a fresh APFS clone to
receiving the complete reply, not just the first token. Live decode was
measured after a lookup in the same running backend. Its gains were **2.0%
and 2.9%**, not the 30-35% reduction in first-reply time after restart.
The [separate tuning study](moirae/PERFORMANCE.md#muse-kivi-single-token-decode)
compares two KIVI builds, not KIVI against FP16.

On 2026-12-30, the shared predecode path removed repeated Q4_K unpacking
from batched Muse prefill. Two 2,048-token trials per path changed the
median from 219.9 to 659.9 tok/s; one controlled 8,192-token pair changed
218.3 to 622.8 tok/s. All 48-token continuations matched byte for byte,
and decode stayed effectively unchanged (30.60 versus 30.57 tok/s at 2K;
29.98 versus 30.09 tok/s at 8K). A post-change 8K smoke run reached 612.8
tok/s and used the `Q4_K` predecoded dispatch. All seven installed Muse
oracles and the full-size KIVI kernel checks passed.

Muse's predecoded FP16 product now uses a 128×32 tile, and its default
chunk is 4,096 tokens. The wider tile and chunk remain prefill-only and
preserve KIVI-8, checkpoint and decode formats. A cooled three-run 32,768-
token M5 Max benchmark produced 55.461, 55.499 and 55.786 seconds, with
nominal thermal pressure before and after each run. The 55.499-second
median is 590.4 tok/s and 473.6 GB/s under the fixed 64×64 reference
traffic model, **77.13% of 614 GB/s**. The current path does less scratch
traffic, so 77.13% is reference-equivalent effective throughput, not a
hardware counter. `MOIRAE_MUSE_PREFILL_CHUNK=2048` and
`MOIRAE_QWEN_F16_PREFILL_TILE=64x64` restore the prior shapes.

Allocated checkpoint space (`st_blocks * 512` for both files) fell by
27.4% and 40.6%. Measure this before cloning: after an APFS clone the
sparse FP16 file can report its full allocation, including shared blocks. A smaller cache
reservation did not imply a smaller macOS process footprint after restore:
at 32K it was about 619 MiB for FP16 versus 923 MiB for KIVI.

Both profiles passed all six parcel lookups and both ATEM tool-call checks.
The 32K report matched token for token. The first 8K report after restart
diverged at generated token 51. KIVI is not a bit-exact substitute for FP16.

## Qwen3.8-27B YaRN 512K

### Layout and attention

`qwen3.8-27b-512k-kivi8-g128-q4_k_m` is a separate experimental profile,
not a new weight conversion or the discovery default. It preserves the
ordinary 512K profile's static YaRN factor 2, correction range 14-22 and
attention multiplier 1.069314718. The active context and managed compaction
threshold remain 524,288 and 262,144 tokens respectively.

Only the 16 full-attention layers change. Each has four KV heads of 256
coordinates, split into eight 128-channel blocks per temporal group.
Each K or V plane starts with a 262,144-byte FP16 tail and reserves 4,096
packed groups of `8 * 16,896` bytes:

```text
FP16: 16 * 2 * 524,288 * 1,024 * 2              = 34,359,738,368 bytes
KIVI: 16 * 2 * (262,144 + 4,096 * 8 * 16,896)   = 17,725,128,704 bytes
```

This is 32 GiB versus 16.5078125 GiB, including 8 MiB of FP16 tails:
48.41% less K/V reservation. Weights, DeltaNet state, activation buffers
and the vision tower are additional allocations.

Qwen processes a chunk through all 64 layers before the next chunk. Full
attention reads earlier packed history and the incoming chunk's FP16 K/V,
then packs completed K groups and expired V rows. Single-token (split)
attention dequantizes on demand. A batch expands the layer's packed history
once into a dense FP16 copy, writes the chunk's rows after it and runs QK
and PV on the Metal 4 tensor products. The six query heads per KV head
retain the ordinary attention scale and sigmoid gate. The 48 DeltaNet
layers and multimodal position handling are unchanged. Prefill uses
2,048-token chunks below 8K
and 8,192-token chunks for longer submissions;
`MOIRAE_QWEN_PREFILL_CHUNK` overrides the automatic boundary from 1 to
8,192. One-token decode uses at most 64 split ranges by default;
`MOIRAE_QWEN_KIVI_SPLIT_RANGES` permits diagnostic caps from 1 to 256.

The dense copy holds one layer at a time, 2 KiB a position for each of K
and V. It is a sparse file in the backends' scratch directory (`MOIRAE_TMP`,
else `/tmp`), mapped shared and unlinked as soon as it is mapped, so a
killed backend leaves nothing behind. Metal wires a buffer whole the first
time a dispatch takes it, whatever the dispatch touches, so the copy is
bound 32,768 positions at a time as prompts reach them: 128 MiB of physical
memory up to 32K tokens and 2 GiB at 512K. The memory budget counts the
2 GiB. Where that does not fit, where the Metal library lacks the tensor
kernels, or with `MOIRAE_QWEN_KIVI_FLASH=simd`, batches keep the earlier
kernel, which dequantizes every tile it reads and needs no copy.

The cache itself is bound whole: at 8K tokens the backend takes 19.5 to
19.8 GiB of free memory, its 16.5 GiB reservation and 2.9 GiB of
activations, and the first dispatch that takes the cache spends about
0.28 s wiring it.

The tensor products add in blocks of 16 where the earlier kernel added one
term at a time, so batch attention is not bit-identical to it: 1.8% of its
FP16 outputs differ on short prompts and 8.8% at 32K, nearly all by a unit
in the last place, with the same RMS and largest error against a
double-precision reference. A cache built by the earlier kernel therefore
differs in its last bits, and a sampled reply can differ; checkpoints
restore across the two. The 96-token reply of the 32K decode benchmark was
the same from a cache built by either.

### Checkpoints, forks and rollback

The live packed cache is separate from the durable files. Like Muse's, it
is a sparse file in the scratch directory without a name once it is mapped;
that volume needs 17.5 GiB free when the backend starts. The durable files
are in the session directory:

- `attention.kv` starts with `Q35KV801`. Completed group `g` appends `K[g]`
  and, for `g > 0`, `V[g-1]` for each full-attention layer.
- After syncing those immutable groups, `mamba.state` is atomically replaced.
  It holds DeltaNet and convolution state, FP16 K/V tails and the partial V
  block. Its fingerprint covers the packed prefix, recurrent/tail state,
  model, weights, context and token history.
- Restart verifies both files before resuming. A damaged or incompatible
  checkpoint reports replay instead of using the wrong cache.

An APFS state-assisted fork clones both files with `history.tokens` and
`context.meta`. Parent and child can independently resume the same profile;
FP16 and KIVI checkpoints are **not interchangeable** despite shared weights.
In-process rejection rollback restores the tails, partial V block, digest,
DeltaNet state and sampler. As with ordinary Qwen, durable checkpoints are
for text-only prefixes; image/video history can require replay.

### Initial FP16-cache comparison

Before the decode tuning below, on Apple M5 Max, 128 GiB, 2026-12-30.
Both profiles used identical Q4_K_M
weights and token histories, a 35-token follow-up and 96 greedy output
tokens. Decode rates are medians of two alternating pairs, each resumed
from a private APFS clone with a 60-second cooldown. Thermal pressure was
nominal before and after every measured reply.

| Restored prefix | FP16 decode (tok/s) | KIVI decode (tok/s) | FP16 checkpoint (MiB) | KIVI checkpoint (MiB) |
| ---: | ---: | ---: | ---: | ---: |
| 8,683 | 29.29 | 28.36 | 692.38 | 434.01 |
| 34,795 | 26.63 | 24.66 | 2,324.38 | 1,275.51 |

KIVI was **3.2% and 7.4% slower**, respectively. The initial implementation
saved memory but did not demonstrate a decode speedup. These are
96-token bursts, not sustained long-reply rates. Checkpoint
allocation (`st_blocks * 512`, both files, measured before cloning) fell
by 37.3% and 45.1%; that is not a resident-memory or process-footprint result.

All four paired 96-token continuations had identical token hashes. Both
profiles also recalled the code word placed near the beginning at both
lengths. These are small regression checks, not a general quality guarantee:
KIVI is lossy, and no full-model 512K quality or throughput run has been made.

Reproduce from the Moirae directory, using existing Qwen3.8 assets:

```sh
make qwen3_5_512k_q4_k_m qwen3_5_512k_kivi8_g128_q4_k_m \
  SAMPLING=-DMOIRAE_TEMPERATURE=0
python3 tests/benchmark_qwen_kivi.py \
  --repetitions 508 2044 --trials 2 --tokens 96 --cooldown 60
```

The benchmark isolates sessions and disables disk-cache eviction only inside
its temporary root. It verifies zero-replay restore, matching primed histories,
the cache profile and 512K context limit, and reports exact reply-token hashes.
It does not alter the live installation.

## Cooled 32K decode bandwidth benchmark

The common benchmark uses **32,768 tokens at decode start**, 96 generated
tokens and each model's normal sampling settings with seed 21. It tokenizes
the real native prompt, adjusts the follow-up to the exact context, and
requires a checkpoint restore rather than replay. Every measured run starts
from a fresh private APFS clone after at least 60 seconds of cooling.
Thermal pressure must be nominal both before and after the reply.

The target is **460.5 decimal GB/s**, 75% of the M5 Max's 614 GB/s rating.
This is **modeled useful read bandwidth**, not a hardware DRAM counter:

```text
useful bytes/token = active weight tensor payload + live K/V read payload
                  + fixed local-ring or recurrent-state reads
bandwidth          = useful bytes/token * generated tokens / decode seconds
```

Measured on 2026-12-31, medians of cooled runs per engine:

| KIVI engine | Decode (tok/s) | Useful bandwidth (GB/s) | Rated utilization | Three-run range |
| --- | ---: | ---: | ---: | ---: |
| Granite 4.2 30B Extended | 22.78 | 499.67 | **81.38%** | 81.21-81.50% |
| Muse Glimmer 1.5 30B | 30.71 | 467.54 | **76.15%** | 76.10-76.17% |
| Qwen3.8 27B YaRN 512K | 27.42 | 460.65 | **75.02%** | 74.09-75.15% |

All three nominal medians meet the target. **Qwen remains borderline:** its
median has 0.024% headroom and one run fell below 75%. This is a median
bandwidth result, not a guarantee of a 75% floor on every run.

All nine runs started at exactly 32,768 tokens and generated 96 tokens,
with nominal thermal pressure before and after. Each model's three
reply-token hashes matched its preserved pre-tuning baseline. The
numerical kernels, checkpoint/rollback/fork tests, and all seven installed
Muse oracle cases passed their existing criteria, including the established
near-tie oracle case. Synthetic Muse attention also passed at the last
1M-context position; this is not a full-model 1M quality test.

Weights exclude AOT padding and the unused embedding table, but include one
embedding row and the output projection. K/V counts codes, affine parameters
and the FP16 residuals actually attended. Muse includes its fixed local rings;
Qwen includes one read of DeltaNet/convolution state. Writes, activation
traffic, repeated loads, checkpoint I/O and prefill are not credited. The
backends' older aggregate `GB/s` log fields are not used for this comparison.

Qwen caches K scales across each temporal group, reconstructs V in vectors,
and unrolls the packed value loop. Single-token decode can use 256 ranges
inside the existing eight-token partials budget. Its KIVI build also reuses
Granite's word-wise Q4_K GEMV; ordinary Qwen builds and Q6_K decoding keep
their previous paths. Muse's long-context global decode uses matrix units
as described above.

From the Moirae directory in a full suite checkout:

```sh
make granite_30b_512k_kivi8_g128_q4_k_m muse_kivi8_g128_q4_k \
  qwen3_5_512k_kivi8_g128_q4_k_m build/bpe_tokenize_cli \
  SAMPLING=-DMOIRAE_SEED=21
work=$(mktemp -d /tmp/moirae-kivi-32k.XXXXXX)
for engine in granite muse qwen; do
  python3 tests/benchmark_kivi_decode.py --engine "$engine" --work "$work" --prepare
  python3 tests/benchmark_kivi_decode.py --engine "$engine" --work "$work" \
    --trials 3 --tokens 96 --cooldown 60
done
```

The private work directory retains its primed checkpoints for later runs.
`--reference RUNTIME_DIRECTORY` alternates preserved and candidate runtimes;
`--runtime` selects a candidate outside the default build directory. JSON
output records exact context, sampling, thermal state, bytes, throughput and
reply-token hashes. These are cooled bursts, not sustained long-reply results.
Normal sampling builds should be restored before installing.

## Cooled 32K prefill bandwidth benchmark

The Muse prefill benchmark is separate from the decode model above. It
prefills one fresh 32,768-token prompt and caps generation at one token, so
checkpoint restore and reply generation do not enter the measured interval.
The reference-equivalent traffic model fixes the prior 64×64 product path:

```text
per prefill chunk =
  Q4_K decoder-projection payload
  + one FP16 scratch write
  + ceil(chunk_tokens / 64) FP16 scratch reads

bandwidth = modelled reference bytes / prefill seconds
```

This deliberately fixes the denominator to the previous implementation,
while a faster tile and larger chunk reduce the actual scratch traffic.
It is therefore a work-equivalent bandwidth measure, not a hardware counter
or a claim of 75% physical DRAM occupancy.

The default 4,096-token chunk and 128×32 tile measured a 55.499-second
median across three M5 Max runs with 120 seconds of cooling and nominal
thermal pressure before and after each run. The fixed reference workload is
26.283512692736 TB, yielding **473.6 GB/s or 77.13% of 614 GB/s**.
The candidate path's lower modeled traffic was 13.39968454656 TB. Repeated
with the weight products free of their K-tile barrier, the same check
measures 51.350, 51.395 and 51.567 seconds: **511.4 GB/s or 83.29%**.

The same fixed-traffic definition applied to the current 32K profiles gives
the following target-context status:

| KIVI engine | Current prefill shape | 64×64 reference bytes | Latest 32K time | Effective bandwidth | 75% result |
| --- | --- | ---: | ---: | ---: | --- |
| Muse Glimmer 1.5 30B | 128×32, 4K chunks | 26.2835 TB | 51.395 s median | **511.4 GB/s (83.29%)** | pass |
| Granite 4.2 30B Extended | 128×64, 4K chunks, 64-query attention | 29.7295 TB | 60.493 s median | **491.5 GB/s (80.04%)** | pass |
| Qwen3.8 27B YaRN 512K | 128×48, 8K chunks, tensor attention | 25.1631 TB | 47.137 s median | **533.8 GB/s (86.94%)** | pass |

Granite's figure is the median of three runs with 75 seconds of cooling
(58.922-61.197 s, 79.12-82.18%). Its 64-query attention kernel took it from
a 78.740-second median (61.49%) to 63.800 s (75.89%), and letting the
weight products run without a barrier on every K tile took it from 63.477 s
to 60.493 s in a second set of three pairs. Two Muse pairs with the same
change measured 53.840 s against 54.503 s (79.51% against 78.54%) with 75
seconds of cooling; the Muse row is the three-run check above with 120
seconds (83.01-83.36%), which measured 77.13% before that change.

Qwen's figure is the median of three cooled pairs (47.134-47.752 s,
85.82-86.95%) against 76.481 s (53.58%) for its earlier attention kernel,
which took 46% of the GPU time of a 32K prompt. Nine cooled runs span
84.40-86.95%. Batch attention now runs on the Metal 4 tensor products over
a dense copy of the layer's K/V, with the same error as the earlier kernel
but not the same bytes; see [Layout and attention](#layout-and-attention).
Decode is unchanged: 75.24% (75.09-75.24%) in three cooled runs, and 75.30%
in nine after the live cache became a file.

The 75% prefill figure is therefore **met by all three KIVI engines** at
32K. Granite's and Muse's changes are byte-identical to the kernels they
replaced; Qwen's is equal in error. Tile, chunk, attention-sharing and
128×128 experiments that were slower or failed parity were removed;
[the Moirae performance log](moirae/PERFORMANCE.md) records their exact
results.

From the Moirae directory with a greedy Muse build:

```sh
make muse_kivi8_g128_q4_k SAMPLING=-DMOIRAE_TEMPERATURE=0
python3 tests/benchmark_muse_kivi_prefill.py \
  --tokens 32768 --chunk 4096 --trials 3 --cooldown 120 \
  --tiles 128x32 --require-75
```

Use `--tiles both` to alternate 64×64 and 128×32. The benchmark rejects
sampling builds, thermal drift, system sleep, clock changes and divergent
reply-token hashes.

## Build, install, and dashboard

The root default build includes all three KIVI runtimes and their ordinary
counterparts. To build just the KIVI runtimes from the repository root:

```sh
make -C moirae granite_30b_512k_kivi8_g128_q4_k_m muse_kivi8_g128_q4_k \
  qwen3_5_512k_kivi8_g128_q4_k_m
```

For a first suite installation use `make install`. To update an existing
installation, stop the gateway, run `make upgrade` with the same installation
paths, then restart the gateway and chat client. See the
[quickstart](QUICKSTART.md#1-build-the-programs).

Install assets once per model family. Skip the corresponding command if
the ordinary profile's assets are already installed:

```sh
~/.moirai/bin/ananke-aot-install \
  granite-4.2-30b-512k-kivi8-g128-q4_k_m \
  --prefix ~/.moirae \
  --precision q4_k_m \
  --accept-license apache-2.0

~/.moirai/bin/ananke-aot-install \
  muse-glimmer-1.5-30b-kivi8-g128-q4_k \
  --prefix ~/.moirae \
  --precision q4_k \
  --accept-license apache-2.0

~/.moirai/bin/ananke-aot-install \
  qwen3.8-27b-512k-kivi8-g128-q4_k_m \
  --prefix ~/.moirae \
  --precision q4_k_m \
  --accept-license apache-2.0
```

The Muse installer ID above is an alias for `muse-glimmer-1.5-30b`.
The Qwen installer ID is an alias for the existing `qwen3.8-27b` assets.
The Ananke dashboard distinguishes installed assets from `runtime_available`.
Each profile needs its own backend, frontends, session tools and Metal
library before the gateway can discover it. Select the desired gateway ID
from the [summary](#summary).

## Tests

From the repository root:

```sh
make -C moirae test_granite_kivi
make -C moirae test_granite_kivi_oracle
make -C moirae test_granite_checkpoint
make -C moirae test_input_protocol
make -C moirae test_muse_kivi test_muse_frontends test_qwen_output
make -C moirae MUSE_KIVI8_G128=1 test_muse_checkpoint test_muse_oracle
make -C moirae test_qwen3_5_kivi test_qwen3_5_kivi_checkpoint
```

The KIVI prefill reference-equivalent bandwidth check is:

```sh
cd moirae
python3 tests/benchmark_muse_kivi_prefill.py \
  --tokens 32768 --chunk 4096 --trials 3 --cooldown 120 \
  --tiles 128x32 --require-75
```

The kernel and frontend checks do not require full model weights. The
checkpoint and oracle checks use installed model assets. Rebuild with
normal sampling after the greedy and fixed-seed tests before installing:

```sh
make -C moirae granite_30b_512k_q4_k_m granite_30b_512k_kivi8_g128_q4_k_m \
  muse_all muse_kivi8_g128_q4_k \
  qwen3_5_512k_q4_k_m qwen3_5_512k_kivi8_g128_q4_k_m
```

The engine checks cover:

- affine packing and reconstruction;
- constant, non-integer, and boundary groups;
- 127/128/129 group rollover;
- many split ranges and uneven final groups;
- independent double-precision attention;
- Metal 4 and legacy prefill;
- Granite's 64-query prefill attention against the 32-query kernel, bit for
  bit, from aligned and unaligned positions with full and partial tiles;
- Muse Q4_K projection parity, 128×32/64×64 predecoded-tile parity, a
  two-wrap 4,096-token sliding-ring append and local attention after a ring wrap;
- 524,288-token frontend acceptance and 524,289-token rejection;
- checkpoint digest, corruption, stale use, and zero-replay resume;
- completed-turn APFS fork resume with identical branch continuations and
  source-checkpoint isolation;
- Muse rollback across a save, prefill progress within a batch and the
  final context position with synthetic attention;
- Qwen packed append chunk invariance, partial-block rollback across group
  boundaries, cold APFS fork resume and corrupt-cache replay;
- Qwen's tensor prefill attention against a double-precision reference and
  against the SIMD-group kernel, whose RMS error it may exceed by at most
  1%, from dense K/V and from a packed history expanded by `q35_kivi_expand`;
- Granite greedy continuations and Muse text, tool and multimodal oracles.

With the gateway and proxy built, check the prefill/replay distinction and
the inactivity timer in both gateways:

```sh
cd moirai
python3 -m unittest \
  tests.test_native.NativeTests.test_replay_progress_reaches_both_native_gateways \
  tests.test_native.NativeTests.test_newly_rendered_history_is_replay_but_its_next_turn_is_prefill \
  tests.test_native.NativeTests.test_only_advancing_replay_counts_extend_the_reply_deadline
```

## Limitations

- Quantization is lossy; full replies can diverge even when benchmark
  continuations and retrieval cases pass.
- The final-slot checks are not full-model quality or throughput measurements
  at 524,288 tokens for Granite or 1,048,576 tokens for Muse.
- Granite's 66.03125 GiB cache and 10 GiB prefill staging are in addition
  to the weights and smaller activations. The dashboard estimates 95.5 GiB.
- The Qwen and Muse KIVI live caches and Qwen's dense prefill copy are
  file-backed scratch. A backend does not start without room for its cache
  on the `MOIRAE_TMP` volume, and macOS can write the cache there when
  memory runs short.
- Bandwidth is machine-specific. The 40-range split and Metal kernel shape
  were selected on an M5 Max.
- Sustained replies will be slower than these short 96-token samples as the
  machine warms.
- Current Moirai and the dashboard use the 50% managed compaction policy;
  changing the engine's active capacity alone does not disable compaction.
- A checkpoint saved by the former 278,528-slot Granite KIVI build is
  intentionally rejected by the 524,288-slot build.

## Source map

- Shared [G128 block layout and quantization](moirae/include/kivi_g128.h)
  and [completed-work reporting](moirae/include/prefill_progress.h)
- [C gateway inactivity timer](moirai/src/coord.c) and
  [Python counterpart](moirai/moirai/coordinator.py)
- Granite geometry, live traffic and C ABI:
  [`moirae/include/granite_kivi.h`](moirae/include/granite_kivi.h)
- Host packing and decode dispatch:
  [`moirae/engines/granite-4.2/backend/granite_kivi.c`](moirae/engines/granite-4.2/backend/granite_kivi.c)
- Quantization, split attention and merge:
  [`moirae/engines/granite-4.2/kernels/common/granite_kivi.metal`](moirae/engines/granite-4.2/kernels/common/granite_kivi.metal)
- Layer-major prefill and engine integration:
  [`moirae/engines/granite-4.2/backend/granite_engine.c`](moirae/engines/granite-4.2/backend/granite_engine.c)
- Persistent prefill and completed-turn checkpoints:
  [`moirae/engines/granite-4.2/backend/granite_checkpoint.c`](moirae/engines/granite-4.2/backend/granite_checkpoint.c)
- CPU parity and rollover tests:
  [`moirae/tests/test_granite_kivi.c`](moirae/tests/test_granite_kivi.c)
- Paired bandwidth benchmark:
  [`moirae/tests/benchmark_granite_kivi.py`](moirae/tests/benchmark_granite_kivi.py)
- Muse prefill reference-bandwidth benchmark:
  [`moirae/tests/benchmark_muse_kivi_prefill.py`](moirae/tests/benchmark_muse_kivi_prefill.py)
- Qwen [packing and expansion](moirae/engines/qwen3.5/kernels/qwen3_5_kivi.metal),
  [attention](moirae/engines/qwen3.5/kernels/qwen3_5.metal) and
  [dispatch and dense copy](moirae/engines/qwen3.5/backend/qwen3_5_forward.c)
- Muse [packing](moirae/engines/muse-glimmer/kernels/muse_kivi.metal),
  [attention](moirae/engines/muse-glimmer/kernels/muse_glimmer.metal),
  [dispatch](moirae/engines/muse-glimmer/backend/muse_forward.c) and
  [checkpoint I/O and rollback](moirae/engines/muse-glimmer/backend/muse_engine.c)
- Detailed performance history:
  [Granite](moirae/PERFORMANCE.md#granite-42-30b-extended-kivi-8-g128)
  and [Muse](moirae/PERFORMANCE.md#muse-glimmer-15-kivi-8-g128)
