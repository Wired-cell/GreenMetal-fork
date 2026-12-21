# Original GreenMetal hardware results: what has actually been demonstrated

**Purpose:** preserve the hardware evidence already documented by the original GreenMetal author, and keep it separate from work that is merely planned, inferred, or not yet tested.

**Primary sources (original repository):**
- [README.md](https://github.com/Johncall20/GreenMetal/blob/main/README.md)
- [docs/ESTUDO_KEXT.md](https://github.com/Johncall20/GreenMetal/blob/main/docs/ESTUDO_KEXT.md) — chronological lab notebook, including direct test output
- [docs/ANALISE_RM.md](https://github.com/Johncall20/GreenMetal/blob/main/docs/ANALISE_RM.md) — r387 reverse-engineering notes and hardware probe results
- [nvk/README.md](https://github.com/Johncall20/GreenMetal/blob/main/nvk/README.md) — Mesa/NVK revision, patches, build and test descriptions
- [nvk/tests/](https://github.com/Johncall20/GreenMetal/tree/main/nvk/tests) — Vulkan enumeration, compute and triangle test sources, plus the GTX 960 triangle image

The results below are **author-reported measurements from the original project's test machine**, not independent reproduction by this fork. The README identifies that machine as a **GeForce GTX 960 2 GB (GM206), Intel Core i3-6100, macOS 26.7.2, one 1920×1080 display**. The original author states that the project has only been tested on that one GPU.

## 1. Directly reported hardware results

The original README's status table reports the following as working on that reference machine:

| Capability | Original project's reported result |
|---|---|
| GPU command buffers submitted through NVIDIA Web Driver r387 resource manager | Works |
| NVK Vulkan device creation | Works |
| NVK compute tests | Work |
| NVK triangle tests | Work |
| Metal device discovery via `MTLCopyAllDevices` | Works |
| Metal in sandboxed applications | Chrome GPU process and Find My reported working |
| GreenMetal framebuffer and display-channel page flips | Work |
| WindowServer compositing on Metal | Works when switched manually by a script after boot |
| Zero-copy display flips | Reported working in that manually started desktop path |
| Long-duration operation | One 12-hour run with video playing; 1.37 million flips and no stalls |

The README reports approximately **30 flips/s with video playing** and WindowServer using about **45% of one CPU core** during the demonstrated Metal-composited desktop run.

The README also embeds `nvk/tests/tri_gtx960.png`, captioned as the first triangle rendered by the GTX 960 through NVK over the r387 resource manager. This image is useful provenance, but the more meaningful evidence is the accompanying test code and lab-notebook results below.

## 2. The lab notebook contains stronger, specific test evidence

### 2.1 r387 user-space interface and GPU command submission

In `docs/ANALISE_RM.md`, the author documents reverse engineering the NVIDIA Web Driver 387.10.10.10.40.140 resource manager and testing its `NVDAUser` user client on the live GTX 960 system.

Reported probe results include:
- Opening `NVDAUser` with `IOServiceOpen`.
- Allocating the RM root client, device and subdevice.
- Querying the GPU name as **GeForce GTX 960**.
- Querying 56 supported classes, including `MAXWELL_CHANNEL_GPFIFO_A (0xB06F)`, `MAXWELL_B (0xB197)`, `MAXWELL_COMPUTE_B (0xB1C0)`, `MAXWELL_DMA_COPY_A (0xB0B5)`, and `FERMI_VASPACE_A (0x90F1)`.
- Submitting a pushbuffer through the Maxwell GPFIFO channel and writing the USERD `GPPut` field.
- Receiving the expected semaphore value `0xCAFEF00D` in approximately 1 ms, with `GPGet = GPPut = 1` and no channel error.

This is direct evidence that the r387 compatibility work reached a functioning Maxwell command channel. It is more substantial than class enumeration or successful object allocation alone.

### 2.2 Vulkan compute and triangle execution through NVK

The original `nvk/README.md` identifies the tested driver as Mesa revision `17ca6174` with two patches:
1. NullMoth v2.7.2's macOS NVK patch, which supplies the macOS port and `nvkmd/nvrm` backend.
2. GreenMetal's `0002-nvk-maxwell-r387.patch`, which adds Maxwell host-class handling, USERD/GPPut submission instead of the newer doorbell path, and the `libnvrm387` transport.

The README describes three Vulkan test programs:
- `vk_enum`: enumerate the Vulkan device.
- `vk_compute`: run a compute shader that fills a buffer.
- `vk_triangle`: render the triangle shown in the top-level README.

The lab notebook's later Metal/render results also record successful Vulkan regressions after fixes to r387 memory-kind handling. Therefore the evidence is not limited to the single triangle screenshot.

### 2.3 A real Metal compute kernel on GM206

In `docs/ESTUDO_KEXT.md`, the author records a command-line Metal harness run on the GTX 960. The harness created an `NVMTLDevice` using the existing GeForceWeb `nvAccelerator`, compiled MSL, translated AIR to SPIR-V, compiled the pipeline through NAK for **SM 5.2**, submitted work, and verified the output.

Recorded output:
```text
[metal] initWithAcceleratorPort: OK
[metal] MTLDevice: "GeForce GTX 960 (NVMTL over GeForce GTX 960 (NVK GM206-A))"
[metal] newLibraryWithSource (MSL): OK
[metal] newComputePipelineState (AIR -> SPIR-V -> NAK SM 5.2): OK
[metal] commit + waitUntilCompleted: status 4
[metal] => OS 1024 VALORES CONFEREM: A GTX 960 RODOU UM KERNEL METAL
```

The notebook subsequently records:
- `MTLCopyAllDevices` discovering one GeForce GTX 960 device.
- `MTLCreateSystemDefaultDevice` selecting that device.
- A non-root Metal probe producing the expected values `1, 6, 11, 16`, with zero incorrect results.
- A nine-step Metal render test covering clears, RGBA8/BGRA8 triangles, textures, blending, IOSurface BGRA8, 4x MSAA, depth/stencil and instancing. After an r387-specific depth/stencil memory-kind fix, the notebook reports **9/9**.
- Find My using NVK in its sandbox with 140+ submits.
- Chrome's sandboxed GPU process loading NVK and the translator through the GreenMetal bridge.

These results establish that the original project did run actual Metal workloads on GM206; it was not merely exposing a fabricated Metal device or compiling shader libraries without executing them.

## 3. What this proves about NVK and Maxwell

The original GreenMetal result directly answers the question of whether NVK can run on Maxwell:

**Yes. The original project reports NVK executing Vulkan compute and graphics work on a GTX 960 (GM206), and reports the Metal-to-SPIR-V-to-NAK path executing Metal compute on that same GPU.**

This is not an inference from Linux Nouveau support. It is a reported macOS implementation using:
- Mesa NVK and NAK,
- the NullMoth macOS NVK backend,
- GreenMetal's Maxwell/r387 patch,
- `libnvrm387`,
- NVIDIA's proprietary r387 resource manager.

It does **not** mean an arbitrary upstream NVK build will work on Maxwell or macOS. The GreenMetal-specific patches and r387 translation layer are integral to the demonstrated configuration. Nor does it establish that every later Mesa revision, NullMoth release, or forked build preserves the same working behavior.

## 4. Desktop acceleration: demonstrated, but not boot-complete

The README says WindowServer Metal compositing and zero-copy flips work **when started by a script after boot**. It separately says Metal desktop straight from boot is **not yet working**; the reference system initially reaches a CPU-composited desktop.

The 12-hour run is meaningful stability evidence, but it is one run, not repeated multi-day validation. The README does not claim:
- Metal desktop active from the first boot/login sequence;
- wallpaper processes accelerated (they were disabled because of a VideoToolbox pipeline issue);
- multiple-display, hotplug, sleep/wake or HDMI audio support.

This distinction matters for this fork's boot automation: the original project proves the post-boot desktop switch path, not that our new automatic-at-boot integration is already validated.

## 5. Explicitly unimplemented, unsupported or untested

The original README says:
- Hardware video decode and encode were **not started**, although the RM exposes NVDEC/NVENC classes.
- Multiple displays, hotplug, sleep/wake and HDMI audio were **untested**.
- Ray tracing, mesh shaders and DLSS are **not possible on this hardware**.
- Only the GTX 960 had been tested. GTX 950/970/980/980 Ti/Titan X were described as close relatives, not verified working cards. First-generation Maxwell requires different class numbers; Pascal requires a different HAL/class port.

The README also notes practical limitations: wide-row display surfaces (about 34 MB each at 1080p, capped at ten), slow CPU readback (about half a second), and an unoptimised NVK build.

## 6. What the evidence does not validate in this fork

The original measurements are from macOS **26.7.2** on the author's Intel Core i3-6100 test machine. They do not prove operation on every Tahoe point release, on this fork's newer changes, or on a different motherboard/CPU combination.

In particular, they do not validate:
- this fork's current installer/package assembly;
- this fork's revised boot-argument policy and automatic plugin arming;
- this fork's automatic WindowServer switching at boot;
- the current CI-built runtime until its artifact is tested on GM206;
- the user's separate Ryzen 7 PRO 2700 / Acer B350 platform.

Those are fork-specific validation tasks. They should not be confused with the original project's already-reported GPU, Vulkan, Metal and post-boot desktop successes.

## 7. Engineering conclusion

The original GreenMetal work has already crossed the hardest foundational milestones on a real GM206:
1. r387 RM access and Maxwell GPFIFO command submission;
2. NVK Vulkan compute and graphics execution;
3. Metal device creation and actual Metal compute;
4. Metal rendering and sandboxed application workloads;
5. post-boot WindowServer Metal composition with zero-copy page flips.

Accordingly, work in this fork should **preserve and reproduce the known-good original stack first**, then focus on the remaining gaps: packaging/build reproducibility, Tahoe point-release compatibility, automatic boot activation, desktop reliability, and eventually video engines. Re-proving basic Maxwell NVK feasibility or rebuilding unrelated components without comparing against the original working revisions is not the right priority.

---

*Evidence classification: “reported working” means the original author documents a successful hardware test or run. It is not an independent audit or a guarantee for other hardware/software revisions. When reproducing a result, retain the original Mesa revision, NullMoth base version, GreenMetal patches, r387 driver version, macOS build, and test output.*
