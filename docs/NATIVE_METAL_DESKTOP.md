# Native Metal desktop: WindowServer boot path

Status: engineering plan, based on the current source tree and the reference-machine notes. No boot-time behavior is changed by this document.

## Goal

Make the normal macOS desktop use the GTX 960's Metal compositor from the first usable login, including blur, transparency, animations and Metal-only applications. Keep the existing CPU-composited desktop as a reliable recovery path until the automatic transition has been proven repeatedly.

This is a WindowServer/display integration milestone, not merely a Metal-device-enumeration milestone.

## What the repository already has

The current tree is further along than a device-only prototype:

- NVK runs GPU command buffers through the r387 resource manager.
- The Metal plugin exposes the GTX 960 to Metal applications.
- The Maxwell accelerator implements the IOAcceleratorFamily2 path.
- The reference-machine README reports WindowServer Metal composition working after a post-boot transition. The documented full path uses IOPresentment and the Maxwell display pipe; the reference notes report roughly 30 flips/s in one configuration and a 12-hour run without a stalled flip.
- The remaining desktop milestone is not “make Metal exist”; it is make the transition deterministic and safe at boot, then improve performance and compatibility.

These results are reference-machine results, not yet results on every GreenMetal target.

## Existing boot and activation choreography

The code currently separates several stages:

1. `nvaccel=1` allows the Maxwell accelerator path to start.
2. `nvaccelarm=1` schedules the accelerator's framebuffer registration after head 0 is published. The delayed call avoids doing the arm operation inside the IOKit publication callback. This is the framebuffer/scanout arm, **not** the separate Metal-plugin arm.
3. `MaxwellFBNub` waits asynchronously for the MaxwellMetal backend's home scanout surface and the monitor EDID before publishing the MaxwellFB service. This avoids holding up GFX0/RM startup.
4. `local.maxwell.mxfb-ws` waits for MaxwellFB and restarts WindowServer once if WindowServer has not opened that framebuffer.
5. The full desktop transition in `kext/troca/10_metal_total.sh` additionally:
   - enables the AGDC K5 path;
   - arms the accelerator and IOPresentment sysctls;
   - installs the WindowServer allow-list entry;
   - removes CoreDisplay overrides for `useIOP` and `useMetal`;
   - restarts WindowServer;
   - checks that WindowServer remains alive and that non-black frames are arriving;
   - restores the CPU path if its safety checks fail, and installs a WindowServer death guard.

The existing `local.maxwell.mxfb-ws` daemon is therefore not a complete Metal-desktop activator. It only makes sure WindowServer notices the late-published framebuffer. The full Metal/IOPresentment transition still has additional state and rollback logic in `10_metal_total.sh`.

There are three distinct boot-time states, which must not be conflated:

- `nvaccel=1`: starts the MaxwellAccel path.
- `nvaccelarm=1`: arms/registers the accelerator framebuffer path after head 0 is ready.
- `debug.maxwell_metal=1`: a separate `MaxwellMetal.kext` sysctl that writes `MetalPluginName=NVMTLDriver` and `MetalPluginClassName=NVMTLDevice` onto `nvAccelerator`. The current kext initializes this to **off** on every boot. `kext/deploy/pos_boot.sh` currently enables it manually after login. Therefore the current `nvaccelarm=1` boot argument does **not** by itself guarantee that the Metal plugin is available from boot.

The boot-time plugin arm is now implemented on the `boot/metal-plugin-arm` branch: stage one installs a bounded LaunchDaemon which waits for the NVIDIA Web Driver's `nvAccelerator`, then invokes the existing `debug.maxwell_metal=1` sysctl and verifies both plugin properties. On stage two, it accepts the `NVAccel` service when its IOKit personality already publishes those properties. It times out after five minutes, logs to `/var/log/greenmetal-metal-arm.log`, and never restarts WindowServer or changes CoreDisplay settings. This is code/CI validation only until exercised on a Tahoe GM206 system.

The word `arm` in `nvaccelarm=1` is a verb (arm the framebuffer registration after head 0 is published), not a reference to the ARM CPU architecture or Apple Silicon. It remains separate from `debug.maxwell_metal=1`.

The desktop boot switch is now implemented separately on the `boot/windowserver-metal` branch as an optional LaunchDaemon. After stage two, `install_metal_desktop_boot.sh` enables it for the next boot. It waits for NVAccel's plugin properties, MaxwellFB, an opened framebuffer user client, the relevant sysctls and WindowServer; then it invokes the existing `5_metal_windowserver.sh` once. It deliberately selects the legacy compositor path (`debug.nvaccel_iop=0`), not IOPresentment/zero-copy. It has a ten-minute readiness timeout and does not loop/retry a failed WindowServer restart. This code has CI-level shell/plist tests but still needs a real Tahoe/GM206 boot test.

The existing `10_metal_total.sh` remains the separate manual IOPresentment path with its own counters and watchdog. The plugin-arm and compositor-switch daemons are separate so that making Metal available to apps does not itself force a WindowServer restart.

## Priority order

### 1. Stabilize the ordinary Metal compositor first

Use the legacy display handoff path before making zero-copy IOPresentment the default. The first acceptance target is a stable WindowServer Metal compositor with correct presentation, blur, transparency, Dock/Finder/UI effects and ordinary Metal apps.

Why: a correct compositor with a safe presentation path is more valuable than a faster flip path that can strand the display.

### 2. Treat IOPresentment and zero-copy as a second gate

Only after the ordinary Metal compositor is repeatable should the full IOPresentment path be enabled. The existing `SURFSHARE=3 FLIP=1` path is an optimization experiment with additional failure modes (channel-base flips, wide-row surface handling and page-off fallback). Keep its current explicit opt-in and watchdog behavior until repeated target-machine validation.

### 3. Automate only the already-proven transition

Do not move the body of `10_metal_total.sh` into an unconditional boot daemon yet. First split it into idempotent phases with explicit preconditions and status reporting:

- backend ready;
- head 0 published;
- MaxwellFB registered and opened by WindowServer;
- AGDC K5 path ready;
- Metal plugin visible to WindowServer;
- WindowServer restarted exactly once for the transition;
- compositor and frame counters healthy;
- recovery guard armed.

A future launchd job should wait for those conditions, have a bounded timeout, record each phase, and leave the CPU path untouched if any prerequisite is missing. It must never repeatedly kickstart a failing WindowServer.

### 4. Validate desktop features, not just counters

A passing test must include:
- WindowServer remains alive and stable after the transition;
- the screen is updating and frames are not blank;
- Metal composition is active rather than CPU fallback;
- blur/transparency and normal desktop animations render correctly;
- Metal-only apps launch and render;
- no recurring kernel errors, GPU hangs or WindowServer crash loops;
- the recovery command and reboot fallback still work.

Performance measurements should include WindowServer CPU use, frame rate, flip failures, page-off fallbacks and GPU memory pressure. Compare legacy presentation against IOPresentment rather than assuming zero-copy is always the better result.

## Hardware assumptions

The user's machine has already run the GTX 960 with OpenCore Legacy Patcher graphics acceleration and the NVIDIA Web Driver on High Sierra. The user also reports a separate GT 710 Monterey test. This is strong practical evidence that the board/firmware can enumerate and operate supported NVIDIA graphics paths. It reduces the value of further generic PCIe compatibility speculation.

It does not by itself validate GreenMetal's Tahoe-specific RM, IOAccelerator, IOSurface or WindowServer integration. Those remain the tests for this project.

## Safety boundary

No automatic desktop switch should be enabled by default until it has been exercised repeatedly on the target machine with:
- a tested EFI rollback;
- a bootable recovery route;
- SSH access from a second device;
- a known-good CPU-composited fallback;
- logs that survive a WindowServer restart or kernel panic.

Until then, use the existing manual transition script and its rollback logic. Do not run experimental display-path changes on a machine without a recovery path.

## Next implementation task

Audit the activation state transitions in `NVAccel`, `MaxwellFB`, `MaxwellAGDC` and `10_metal_total.sh`. Identify which conditions can be queried without side effects, then add a read-only desktop-state diagnostic. After that, factor the existing transition into idempotent stages and add tests for the shell orchestration. Only then consider a launchd auto-activation service.


## Boot-time Metal requirement (not yet implemented)

The required end state is two independent guarantees:

1. **Metal device availability from boot:** the plugin properties must be published only after `nvAccelerator` exists. The present `debug.maxwell_metal` control is runtime-only and resets to off on each boot; the post-boot helper currently performs the arm manually.
2. **WindowServer Metal composition from boot:** the compositor transition must happen only after the plugin, accelerator, MaxwellFB and AGDC are all ready. It needs a health check and an automatic CPU-compositor rollback.

Do not claim `nvaccelarm=1` satisfies either guarantee. It handles the accelerator framebuffer arm, not the Metal plugin property or the WindowServer compositor. A future boot agent must be bounded, idempotent, log its state, and have a single-shot restart policy. Until that exists and is tested, keep boot on the CPU-composited recovery desktop and use the manual scripts.
