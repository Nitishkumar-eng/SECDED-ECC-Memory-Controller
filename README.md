# ![SECDED ECC memory controller · 2,964 double errors detected](docs/overview.svg)

[![ECC reliability](https://github.com/Nitishkumar-eng/SECDED-ECC-Memory-Controller/actions/workflows/ecc.yml/badge.svg)](https://github.com/Nitishkumar-eng/SECDED-ECC-Memory-Controller/actions/workflows/ecc.yml) [![MIT](https://img.shields.io/badge/license-MIT-087f70)](LICENSE)

**[Can a scrub prevent two upsets from accumulating?](#fault-injection-results)**  
[Scrubbing](#datapath) · [Run locally](#reproduce) · [Engineering portfolio](https://github.com/Nitishkumar-eng)

A single-port SystemVerilog memory controller protects 32-bit words with six Hamming checks and one overall parity bit. It corrects a single error on read, repairs latent errors during scheduled scrubs and flags double errors without overwriting the damaged word.

**What does scrubbing buy?** In a 16-word experiment, two bit flips at the same address always produced an uncorrectable word when scrubbing was off. A full patrol between the flips allowed the controller to repair the first error before the second arrived. All 16 addresses then returned the original payload.

[Controller](rtl/ecc_memory.sv) · [Codec](rtl/codec.sv) · [Formal miter](formal/proof.sv) · [Fault campaign](tb/test.sv) · [CI outputs](https://github.com/Nitishkumar-eng/SECDED-ECC-Memory-Controller/actions)

## Datapath

```mermaid
flowchart TD
  A[Host read or write] --> B[Port arbiter]
  C[Scrub timer and cursor] --> B
  D[Optional fault injector] --> B
  B -->|Host write| E[32 to 39 encoder]
  E --> F[Single-port memory]
  B -->|Read address| F
  F --> G[Registered word]
  G --> H[Syndrome and overall parity]
  G --> I[Injection XOR mask]
  I --> F
  H -->|Correctable| J[Repair writeback]
  J --> F
  H -->|Host read| K[Data and status]
  H --> L[Event counters and last address]
```

The default design holds 256 words, or 1 KiB of user data. The 1,792 check bits add **21.875% storage overhead** relative to the data bits. Logic cost depends on how synthesis implements the array.

### Decoding

Code positions 1–38 map to vector bits 0–37. Powers of two hold check bits, and the other positions carry data from least to most significant. Bit 38 provides even parity across the entire codeword.

| Syndrome | Overall parity | Controller action |
|---|---|---|
| 0 | Even | Return clean data |
| 0 | Odd | Repair the overall parity bit |
| 1–38 | Odd | Flip the indicated bit, return corrected data and write it back |
| Nonzero | Even | Flag uncorrectable, return zero, preserve memory |
| 39–63 | Odd | Reject an invalid shortened-code position |

The guarantee covers at most two flipped bits per protected word between successful repairs. Some higher-weight patterns can be miscorrected or undetected. Control logic, address lines and permanent memory defects require separate protection.

### Interface and scheduling

| Parameter | Default | Meaning |
|---|---:|---|
| AW | 8 | Word address width. Depth is 2 to the power AW. |
| INTERVAL | 64 | Timer threshold in clocks, minimum 2 |
| INJECTION | 0 | Set to 1 at elaboration to enable the test interface |

- Synchronous active-high reset starts a **destructive zero fill**, one address per rising edge. Wait for initialized before issuing traffic. Reset also clears diagnostics and outstanding responses.
- A request transfers on req_valid and req_ready. Hold the word address, write flag and full-width data stable until accepted. A store produces its response at the accepting edge. A read checks and optionally repairs the word on the following edge.
- Consume responses on rsp_valid and rsp_ready. Responses stay stable under backpressure. Treat rsp_ue as a failed read even when the expected value is zero. Recovery requires a trusted full-word overwrite.
- Set scrub_enable high to advance the timer. A due patrol wins the next idle port slot, followed by the injector and then host traffic. Patrol and injection each use two edges. Outstanding host responses can stay stalled while service proceeds. A continuous injection stream can delay the host.
- With no conflicts, successive patrol starts are INTERVAL + 1 clocks apart. At default settings a sweep takes 16,640 clocks in steady state. A two-cycle operation already in progress can defer a due visit. Disabling the timer keeps the cursor and allows an accepted patrol to finish.
- With injection enabled, fi_valid and fi_ready capture fi_addr and a 39-bit fi_mask. The following edge writes the stored word XOR the mask. Injection itself raises no ECC event. The next protected access detects the change.
- event_ce and event_ue are one-cycle notifications. event_scrub marks a scrub-originated event. last_addr and last_syndrome retain the most recent error. The two 32-bit saturating counters count detections, so repeated reads of one damaged word can raise ue_count multiple times.

## Fault injection results

The [Verilator testbench](tb/test.sv) uses AW 4, INTERVAL 7 and injection enabled. Four payloads exercise all 39 single-bit positions and all 741 distinct two-bit pairs per payload.

| Test | Observed result |
|---|---|
| Single-bit upsets | 156 corrected reads followed by clean rereads |
| Double-bit upsets | 2,964 detections with raw damaged words preserved |
| Continuous host writes | 193 stores and 31 patrol completions in 256 measured clocks |
| Held response | Scrubbing continued and the pending response remained stable |
| Out-of-range syndrome | One directed three-bit pattern produced syndrome 39 and was rejected |

### Two upsets at one address

Each [trial](reports/campaign.csv) starts with a fresh reset, known payload and patrol cursor at zero. The test flips stored bit 2, enables or disables patrol for the selected idle window, flips bit 4, then checks the host response. It repeats for each of 16 addresses. The first visit completes at clock 9 and the next visits follow at eight-clock intervals.

| Idle window in clocks | Recovered without scrub | Recovered with scrub |
|---:|---:|---:|
| 0 | 0/16 | 0/16 |
| 17 | 0/16 | 2/16 |
| 33 | 0/16 | 4/16 |
| 65 | 0/16 | 8/16 |
| 129 | 0/16 | 16/16 |

These 160 deterministic trials measure the timing of repair opportunities. Estimating a field failure rate would require device-specific fault rates and an exposure model.

## Output waveform

![Corrected error and uncorrectable error during a stalled response](reports/scrub.svg)

The patrol repairs word 0 at offset 4 and detects two damaged bits in word 1 at offset 12. At offset 16 a host read correctly reports the same persistent error. The UE counter reaches two. The [renderer](tb/wave.py) uses the [sampled controller outputs](reports/events.csv). The full VCD is available as a CI artifact.

## Formal verification and synthesis

[Proof results](reports/formal.txt) cover the **combinational codec**. Yosys SAT first checks all fault index pairs at zero payload. A separate [CUDD pass](formal/check.py) evaluates the flattened gate network with all 32 payload bits and both 6-bit indices symbolic. The output must reduce to constant true. An index above 38 introduces no error, and equal flips cancel. The miter checks flags, decoded data and the repaired codeword or preservation of corrupted bits. Controller scheduling and memory behavior are simulation-tested.

[Yosys 0.52 synthesis](reports/synthesis.txt) produced **21,685 generic cells** for the default 256-word top with injection disabled and the array mapped to registers and logic. The result excludes ABC technology mapping. SRAM macro area, physical timing, power and FPGA operation remain unmeasured.

## Reproduce

Use Linux, Python 3.12 in a virtual environment, GNU Make, g++ and Yosys 0.52. The workflow pins the Python packages and Debian synthesis package.

```bash
python3 -m pip install verilator==5.48.0 dd==0.6.0
make lint test
make formal
make synth
```

Open `build/scrub.vcd` in GTKWave. The test target compares generated data and the waveform with the committed outputs. [Verification log](reports/verification.txt) · [CI workflow](.github/workflows/ecc.yml) · [MIT license](LICENSE)
