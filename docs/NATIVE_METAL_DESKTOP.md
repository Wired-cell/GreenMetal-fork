# Native Metal desktop: WindowServer boot path

Status: boot implementation in progress. With `nvaccel=1` configured in OpenCore, the GM206 auto-arm policy and one-shot legacy WindowServer transition are implemented in the current development branch. CI validates builds and orchestration; a physical Tahoe/GM206 boot is still required.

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

1. Stage two requires `nvaccel=1` in OpenCore boot-args. This also tells `MaxwellMetal.kext` not to publish the stage-one sandbox bridge; without it, the stock-accelerator bridge and custom NVAccel could coexist.
2. For GM206, head 0 publication schedules framebuffer registration and explicitly restores the Metal plugin property. The delayed callback now calls `armNow()` even when the NVIDIA display family already counts all heads (the old count-growth path otherwise left Metal hidden). Thus GM206 needs only `nvaccel=1`; `nvaccelarm=1` is not required. Other explicitly enabled NVIDIA GPUs can still use `nvaccelarm=1`.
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

The old three-flag description was misleading for the stage-two GM206 path. The tested GTX 960 still requires `nvaccel=1` in OpenCore so MaxwellMetal suppresses its stage-one bridge and NVAccel becomes the sole accelerator. Once started, GM206 auto-arms when head 0 appears: the kext registers the framebuffer and restores the Metal plugin property. The plugin's allow-list uses the accelerator-armed sysctl to permit WindowServer, Dock, Finder, loginwindow and other UI processes. This is what makes the native Metal device available to the desktop components rather than only to test apps.

Stage one (without MaxwellAccel) still has the separate `debug.maxwell_metal=1` control on the stock `nvAccelerator`; the bounded LaunchDaemon from PR #6 arms that path. Stage two uses the custom `NVAccel` personality's `MetalPluginName` and the new GM206 auto-arm path instead.

The one-shot desktop LaunchDaemon waits for NVAccel, MaxwellFB and WindowServer's framebuffer client, then invokes the existing `5_metal_windowserver.sh` legacy compositor transition. The stage-two update script now installs and enables this daemon automatically for the next boot. It keeps IOPresentment/zero-copy disabled; `10_metal_total.sh` remains a separate manual experiment. This code has CI-level tests but still needs a physical Tahoe/GM206 boot test.

## Priority order

### 1. Stabilize the ordinary Metal compositor first

Use the legacy display handoff path before making zero-copy IOPresentment the default. The first acceptance target is a stable WindowServer Metal compositor with correct presentation, blur, transparency, Dock/Finder/UI effects and ordinary Metal apps.

Why: a correct compositor with a safe presentation path is more valuable than a faster flip path that can strand the display.

### 2. Treat IOPresentment and zero-copy as a second gate

Only after the ordinary Metal compositor is repeatable should the full IOPresentment path be enabled. The existing `SURFSHARE=3 FLIP=1` path is an optimization experiment with additional failure modes (channel-base flips, wide-row surface handling and page-off fallback). Keep its current explicit opt-in and watchdog behavior until repeated target-machine validation.

### 3. Default-on boot activation for the tested GM206

With `nvaccel=1` in OpenCore, the exact tested GTX 960 GM206 (PCI `10de:1401`) starts on every boot and auto-arms when head 0 publishes; no separate `nvaccelarm=1` is needed. The explicit boot argument is intentional: without it, MaxwellMetal publishes its stage-one sandbox bridge, which must not coexist with the stage-two NVAccel provider. Other NVIDIA GPUs retain the same explicit start opt-in and may need `nvaccelarm=1`.

The stage-two update script installs the one-shot desktop LaunchDaemon automatically. It waits for NVAccel, MaxwellFB and WindowServer's framebuffer client, then runs the legacy compositor switch once. It does not enable IOPresentment/zero-copy. The switch has a bounded WindowServer restart and refuses to proceed unless the plugin and accelerator sysctls are present.

This is automatic on every boot once `nvaccel=1` is present in the EFI; it is not a claim of target-machine validation. The next gate is a physical Tahoe boot on GM206 and verification of the visible desktop effects and long-running stability.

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

## Opt-out and validation boundary

The GM206 boot configuration is opt-out: `nvaccel=0` or `-nvacceloff` disables both MaxwellAccel and the MaxwellMetal backend. The kext can also be disabled/removed from Recovery. Other NVIDIA devices remain opt-in. The desktop job is single-shot and uses the legacy compositor path, while IOPresentment remains manual.

The code is built and orchestration-tested in CI, but no physical Tahoe/GM206 boot has been performed on the user's machine. The first hardware acceptance run must verify that WindowServer stays alive, the screen updates, blur/transparency/animations render, Metal-only apps launch, and no recurring GPU or WindowServer faults occur.

## Next implementation task

Run the first physical Tahoe/GM206 boot with the default policy. Verify the kext start log, `debug.nvaccelfb`, NVMTLDriver visibility, WindowServer's framebuffer client, and actual WindowServer Metal initialization. Then exercise blur, transparency, Dock/Finder animations, Mission Control and a Metal-only application. Keep IOPresentment/zero-copy disabled until this ordinary compositor path is repeatable.


## Boot-time Metal: current implementation

There are two distinct layers:

1. **Metal device availability:** stage one uses the stock NVIDIA `nvAccelerator` and the `debug.maxwell_metal` sysctl helper. Stage two uses the custom `NVAccel` personality and the GM206 auto-arm path in `accel/src/nvrm-accel.cpp`.
2. **WindowServer composition:** after stage two installs MaxwellAccel, MaxwellFB and MaxwellAGDC, `atualizar_accel.sh` enables a one-shot LaunchDaemon. It waits for the framebuffer to be opened by WindowServer and then switches to the legacy Metal compositor once.

The `nvaccelarm=1` argument is still a framebuffer-arm request, not an ARM-CPU selector. GM206 no longer needs it because the tested `10de:1401` path auto-arms after head 0 publishes once `nvaccel=1` has enabled stage two. Other NVIDIA GPUs remain opt-in. The boot transition is bounded and single-shot; it does not enable IOPresentment or promise that Tahoe hardware validation has already passed.
