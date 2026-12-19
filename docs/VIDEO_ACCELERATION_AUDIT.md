# GM206 video acceleration audit

Status: **hardware capability is established; the macOS implementation is not started or validated**.

Target: ASUS GeForce GTX 960 2 GB OC, GM206 (Maxwell 2nd generation), using the NVIDIA Web Driver r387 resource manager on macOS 26.

## 1. What the silicon can do

NVIDIA's published video capability documents list the GM206 separately from other GM20x parts. They indicate:

| Engine | Codec capability to target | Important limit |
|---|---|---|
| NVDEC | H.264/AVC decode | Baseline/Main/High; up to 4096 × 4096 in NVIDIA's published table |
| NVDEC | HEVC/H.265 decode | Main profile; up to 4096 × 2304 |
| NVDEC | VP9 decode | Profile 0; up to 4096 × 2304 in the older GM206-specific table |
| NVDEC | MPEG-1/2, VC-1, MPEG-4 Part 2 and VP8 | Listed in NVIDIA's historical capability tables |
| NVENC | H.264 encode | Baseline/Main/High; Maxwell 2nd gen also supports H.264 4:4:4 and lossless modes |
| NVENC | HEVC/H.265 encode | Main profile only; no Main10 on Maxwell 2nd gen |

These are hardware capabilities, not a claim that macOS VideoToolbox can use them today. The GTX 960 cannot provide AV1 decode or encode, and it does not have modern HEVC Main10 encode.

References:
- NVIDIA, [Video Decoder API Programming Guide, GM206-specific table](https://developer.download.nvidia.com/designworks/video-codec-sdk/secure/7.1/01/NVDEC_VideoDecoder_API_ProgGuide.pdf#page=8)
- NVIDIA, [NVENC Application Note, hardware capabilities](https://developer.download.nvidia.com/designworks/video-codec-sdk/secure/7.1/01/NVENC_DA-06209-001_v08.pdf#page=5)
- NVIDIA, [current NVENC Application Note](https://docs.nvidia.com/video-technologies/video-codec-sdk/13.0/nvenc-application-note/index.html)

## 2. What GreenMetal has today

- The r387 resource-manager investigation records Maxwell NVDEC class `0xB6B0` and NVENC class `0xD0B7` as classes exposed by the Web Driver RM. Class exposure alone does not prove channel creation, command submission or a completed frame.
- The project currently has no NVDEC/NVENC decoder or encoder implementation and no VideoToolbox registration path.
- The current GreenMetal tree is based on NullMoth v2.7.2. That tag does not contain the later `vendor/nvenc` VideoToolbox library.
- The independent `mickys/nvenc` implementation is MIT-licensed and contains substantial decoder, encoder and VideoToolbox SPI code. Its current RM class selection covers later classes (for example `0xc4b0` through `0xcfb0` for NVDEC); it does not select Maxwell's `0xB6B0` or `0xD0B7`. It therefore cannot simply be dropped in and assumed to work on GM206.
- NVIDIA's 615.78.08 open kernel module headers do provide the Maxwell class identifiers `NVB6B0_VIDEO_DECODER` and `NVD0B7_VIDEO_ENCODER`. The corresponding class headers identify the classes, but do not provide a Maxwell-specific video method sequence. The shared `nvdec_drv.h` / `nvenc_drv.h` documentation is useful, but method compatibility with GM206 still needs evidence.
- The existing `libnvrm387` translation layer is a promising transport for the decoder/encoder's RM requests, but its video-specific object parameters, engine controls, notification path and memory layout have not been ported.

## 2.1. Current porting work

Draft PR #4 adds the first narrow step in this direction: the r387 translator now recognizes
the Maxwell NVDEC/NVENC class IDs, requires them to be children of a valid Maxwell GPFIFO
channel, validates the 12-byte allocation structures, and forwards those structures to r387.
Mock-transport tests cover both classes and invalid parameters. This is not yet evidence that
r387 accepts the objects on a physical GM206; that hardware test remains outstanding.

## 3. Licensing boundary

The `mickys/nvenc` source is MIT and can be considered as a separately attributed component, preserving its license and source provenance.

Do **not** copy the current NullMoth plugin's VideoToolbox loader into GreenMetal without a license review: current upstream plugin files identify themselves as GPL-3.0-only, whereas GreenMetal's existing NullMoth-derived code is marked PolyForm Noncommercial from v2.7.2. The VideoToolbox integration for GreenMetal should be newly written against the published WebKit SPI headers or imported only from a component whose license is compatible and clearly recorded. No NVIDIA Web Driver binary or closed NVIDIA source is needed or permitted for this plan.

## 4. Proposed implementation order

### Phase A — NVDEC H.264 proof of concept

1. Add the MIT `mickys/nvenc` decoder source as a separately tracked component, pinned to an exact commit and with its license and provenance.
2. Adapt its RM transport to the existing r387 user-client bridge; do not bypass the existing translation layer.
3. Add a GM206 class-selection path for `0xB6B0`, initially behind an explicit experimental build/runtime switch.
4. Verify the actual r387 class list, allocate a decoder channel and all required buffers, submit one known H.264 access unit, wait for completion and inspect the decoded surface.
5. Compare the output against a software decode of the same stream. Test baseline, main and high profile, reference frames, cropped dimensions and error/teardown paths.
6. Only after the raw decoder passes, write the small VideoToolbox registration adapter and test it with a known app/stream.

### Phase B — HEVC decode and additional decode formats

1. Reuse the proven NVDEC channel and memory path.
2. Add HEVC Main only after H.264 output, tiling and synchronization are correct.
3. Evaluate VP9 Profile 0 separately; do not register codecs whose method path has not passed hardware tests.
4. MPEG-2/VC-1/MPEG-4/VP8 are later compatibility goals, not prerequisites for the first useful release.

### Phase C — NVENC

1. Investigate the `0xD0B7` Maxwell encoder class independently; do not assume the later-generation `mickys/nvenc` encoder templates match it.
2. Establish channel creation, buffer layout, bitstream output and completion notification from public headers and controlled hardware tests.
3. Start with H.264 encode, then HEVC Main encode.
4. Verify generated streams with an independent software decoder and only then register VideoToolbox encoder sessions.

## 5. Hardware and stability constraints

- The 2 GB VRAM limit means decoder surfaces and temporary allocations must be bounded. Prefer explicit memory budgets and reject oversized sessions cleanly.
- Initial NVDEC tests should run outside WindowServer and should not depend on the experimental desktop switch-over.
- Keep software decode as the fallback. A failed or unsupported hardware session must not take down the display stack.
- CI can build the libraries and run parser/translation tests, but only the actual GM206 can validate the Maxwell video method sequence and output.
- No test should alter OpenCore, SIP, AMFI, the sealed system volume or the installed NVIDIA driver.

## 6. Immediate next engineering task

1. Run a read-only RM probe that checks the GTX 960 PCI ID and reports whether `0xB6B0` and `0xD0B7` appear in `CLASSLIST_V2`. The probe must not allocate video objects or touch the display.
2. Prepare a valid Maxwell GPFIFO channel using the already-understood r387 channel path, but do not submit decoder/encoder commands.
3. Allocate and free the NVDEC/NVENC engine objects **as children of that channel**, with the class-specific 12-byte allocation parameters. These are not standalone device children.
4. Only after allocation and teardown work should the project add a minimal H.264 decode submission and inspect one output surface.

This sequence distinguishes class visibility, engine-object allocation and actual engine execution. It avoids involving WindowServer or the experimental desktop switch-over.
