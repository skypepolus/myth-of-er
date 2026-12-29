# Granite 4.2 30B KIVI-8

## Summary

`granite_30b_512k_kivi8_g128_q4_k_m` is the optional Granite 4.2 30B
Extended profile that keeps a 524,288-token active K/V cache with
asymmetric 8-bit quantization. It uses the ordinary Q4_K_M model weights;
there is no weight conversion, calibration file, or fine-tuning.

The profile is inspired by KIVI's tuning-free asymmetric quantization and
residual-window design ([paper](https://arxiv.org/abs/2402.02750)). This
implementation uses 8-bit groups of 128 rather than the paper's original
lower-bit configurations.

The [experimental Muse profile](moirae/README.md#muse-kivi-8-g128) uses the
same quantization on global layers only. Its grouped attention, code order,
prefill and checkpoint layout differ from Granite's.

| Property | `granite-30b-512k` | `granite-30b-512k-kivi8-g128` |
| --- | ---: | ---: |
| Managed context | 524,288 | 524,288 |
| Active engine context | 278,528 | **524,288** |
| Managed compaction trigger | 262,144 | 262,144 |
| Active K/V mapping | 68 GiB | **66.03125 GiB** |
| FP16 cache equivalent at 512K | 128 GiB | 128 GiB |
| Extra prefill staging | small chunk | 10 GiB |
| Model weights | shared Q4_K_M | shared Q4_K_M |

The 50% Moirai compaction boundary is an in-memory managed-conversation
policy. It does not limit standalone prompts: the KIVI engine accepts all
524,288 active tokens.

## Why KIVI-8 works here

Granite 4.2 30B uses grouped-query attention:

| Dimension | Value |
| --- | ---: |
| Transformer layers | 64 |
| Hidden width | 4,096 |
| Query heads | 32 |
| Key/value heads | 8 |
| Query heads per KV head | 4 |
| Coordinates per head | 128 |
| K/V values per layer/token | 1,024 |
| Vocabulary | 100,352 |

An ordinary FP16 K/V cache therefore stores:

```text
2 * 64 * 1,024 * 2 bytes = 262,144 bytes per token
```

That is 256 KiB per token, or 128 GiB at 524,288 tokens. The largest part
of 32K-and-longer decode is reading this cache repeatedly across all layers.

The KIVI profile stores the same eight KV heads, but quantizes the two
streams asymmetrically:

- **Keys:** one affine group per channel over 128 consecutive positions.
- **Values:** one affine group per position and KV head over 128 channels.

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

Quantization is performed at runtime after RoPE. There is no channel
calibration, learned scale table, weight conversion, or fine-tuning. Native
attention folds key scales into queries and value scales into softmax weights,
so it does not materialize an FP16 K/V history during decode.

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

## Physical layout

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

## Live decode traffic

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
tokens the first decode step reads about 4.443 GiB of live K/V.

Weight traffic is counted separately as 17,486,661,888 bytes per generated
token: the actual AOT tensors plus one embedding row, excluding file padding
and the rest of the embedding table.

## Native prefill

The compressed cache is not expanded wholesale.

1. The prompt is copied to immutable token-ID storage once.
2. Each transformer layer expands only its own prior compressed K/V into
   dense staging buffers.
3. The incoming prompt is processed in chunks for that layer.
4. Hidden and normalized activation state is transferred between chunks.
5. Complete groups are packed after the whole submitted prompt has attended
   to exact FP16 K/V within the prompt.
6. The next layer starts.

This layer-major design retains exact in-prompt prefill attention without
allocating a 512K dense cache for every layer at once. At full active
capacity the two dense per-layer staging buffers occupy 2 GiB, and the
hidden/normalized backing store occupies 8 GiB. Other activation buffers and
the Q4_K_M weights bring the tested dashboard estimate to 95.5 GiB including
weights.

## Native decode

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

## 512K context and compaction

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

## Quality results

KIVI is lossy. It must be compared with an ordinary cache of the same model
and weights.

### Granite 4.2 8B reference study

An isolated PyTorch/MPS implementation evaluated the 8-bit G128 variant:

| Measure | Result |
| --- | ---: |
| Compressed-history held-out predictions | 14,472 |
| Token agreement | 99.68% |
| Complete greedy reply matches | 5 / 5 |
| Long-context retrieval cases | 3 / 3 |

That study was on Granite 8B and is useful evidence for the quantization
policy, but it is not a quality proof for the native 30B backend.

### Granite 4.2 30B native Q4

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

## Bandwidth results

The target was 66% of the M5 Max's rated 614 decimal GB/s:

```text
405.24 GB/s
```

Paired 96-token measurements on an Apple M5 Max, 40 GPU cores, 128 GiB
unified memory:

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

There are two checkpoints:

- `GRNPFL01` is the opt-in, one-shot checkpoint at the prefill boundary. It
  exits the backend and writes the live compressed prefixes, pending token,
  sampler position, generation cap, and history identity to
  `<session>/attention.kv`.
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
branch atomically replaces only its own snapshot. A missing, stale, damaged,
or unsupported snapshot falls back to ordinary history replay.

## Benchmark method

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

## Build, install, and dashboard

Build the runtime:

```sh
make -C moirae granite_30b_512k_kivi8_g128_q4_k_m
```

Install the shared 30B assets through either Extended installer ID:

```sh
~/.moirai/bin/ananke-aot-install \
  granite-4.2-30b-512k-kivi8-g128-q4_k_m \
  --prefix ~/.moirae \
  --precision q4_k_m \
  --accept-license apache-2.0
```

The root default build already includes KIVI:

```sh
make
make install
make upgrade
```

The Ananke dashboard lists
`granite-4.2-30b-512k-kivi8-g128-q4_k_m` as an installable model and as a
gateway default-model choice. Both Granite profiles share the same 30B
Q4_K_M weights, tokenizer, and vocabulary.

## Tests

Relevant targets:

```sh
make -C moirae test_granite_kivi
make -C moirae test_granite_kivi_oracle
make -C moirae test_granite_checkpoint
make -C moirae test_input_protocol
```

They cover:

- affine packing and reconstruction;
- constant, non-integer, and boundary groups;
- 127/128/129 group rollover;
- many split ranges and uneven final groups;
- independent double-precision attention;
- Metal 4 and legacy prefill;
- exact Q4_K/Q6_K projection parity;
- 524,288-token frontend acceptance and 524,289-token rejection;
- checkpoint digest, corruption, stale use, and zero-replay resume;
- completed-turn APFS fork resume with identical branch continuations and
  source-checkpoint isolation;
- ordinary versus KIVI greedy Q4 continuations;
- 8K and 32K follow-up retrieval.

## Limitations

- Quantization is lossy; full replies can diverge even when benchmark
  continuations and retrieval cases pass.
- A complete 524,288-token model prefill and generation-quality evaluation
  has not been measured.
- The 66.03125 GiB cache and 10 GiB prefill staging are in addition to the
  weights and smaller activations. The dashboard estimates 95.5 GiB.
- Bandwidth is machine-specific. The 40-range split and Metal kernel shape
  were selected on an M5 Max.
- Sustained replies will be slower than these short 96-token samples as the
  machine warms.
- Current Moirai and the dashboard use the 50% managed compaction policy;
  changing the engine's active capacity alone does not disable compaction.
- A checkpoint saved by the former 278,528-slot KIVI build is intentionally
  rejected by the 524,288-slot build.

## Source map

- Geometry, live traffic and C ABI:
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
- Detailed performance history:
  [`moirae/PERFORMANCE.md`](moirae/PERFORMANCE.md#granite-42-30b-extended-kivi-8-g128)
