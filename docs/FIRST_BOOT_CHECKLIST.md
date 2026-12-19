# First installation and recovery checklist

This is a cautious bring-up checklist for the GTX 960 GM206 target. It is not an installer and does not make any system changes.

## Important: GreenMetal kexts do not go in the OpenCore EFI

The four GreenMetal kernel extensions are installed under `/Library/Extensions` and incorporated into the macOS Auxiliary Kernel Collection by the project's scripts. Do **not** add MaxwellMetal, MaxwellAccel, MaxwellFB or MaxwellAGDC to OpenCore's `EFI/OC/Kexts`, and do not inject them with Kernel -> Add.

The Metal user-space bundle and NVK libraries go under `/Library/GPUBundles`. OpenCore is used for boot configuration and boot arguments, not as the installation location for these components.

## Stage 0: preserve a working boot

Before installing or changing macOS:

- Export and keep a copy of the known-good OpenCore EFI on a separate USB drive.
- Keep a second copy of the current `config.plist`.
- Keep the macOS installer/recovery USB.
- If possible, enable Remote Login and verify SSH from another computer.
- Keep a full system backup or a clean install path.
- Do not remove the only working display driver while the GTX 960 is the only GPU.

## Stage 1: establish the supported OS baseline

GreenMetal's current target is **macOS 26 Tahoe, x86_64**. Do not use a Monterey or High Sierra installation as the GreenMetal test baseline.

Boot and install Tahoe using the existing OpenCore EFI that you already know boots this motherboard. Keep the EFI bootloader and its essential ACPI, AMD kernel patches, USB mapping and platform configuration unchanged initially.

Do not apply a new OCLP root-patch operation as part of this first baseline. Also do not run the GreenMetal stage-two OCLP-removal/snapshot-switch scripts yet. The aim is to establish which boot configuration and NVIDIA resource-manager components are actually present before replacing any graphics path.

## Stage 2: verify prerequisites before GreenMetal

GreenMetal currently depends on the NVIDIA Web Driver r387 resource-manager components being present in the running Tahoe kernel collection:

- `NVDAStartupWeb`
- `NVDAResmanWeb`
- `NVDAGM100HalWeb`

It also expects the Tahoe-compatible OpenCore/macOS environment described in the main installation guide. The project does not supply NVIDIA binaries or provide a supported recipe for installing r387 on Tahoe. If these three components are not available and loaded, stop here; do not attempt the GreenMetal install.

Run the read-only preflight `tools/greenmetal-check.sh` only after Tahoe is installed and the required components have been established. Save its output for review. Do not share serial numbers, MLB, ROM, UUIDs, passwords or other secrets.

## Stage 3: first GreenMetal stage only

The first GreenMetal stage installs **MaxwellMetal.kext and the user-space Metal bundle** while leaving the existing display/compositor path alone. It is intended to make Metal available to applications first; it does not replace the NVIDIA display accelerator or enable WindowServer composition.

Follow the current `docs/INSTALL.md` stage-one procedure only after:
- the OS and RM prerequisites pass the preflight;
- a full EFI backup and system recovery path are ready;
- the exact release/build artifacts and their hashes have been reviewed;
- SSH or an equivalent recovery route is available.

Reboot, run the post-boot probe, and verify the Metal device and a simple Metal render. Do not proceed to stage two just because the kext loaded.

## Stage 4: accelerated display and WindowServer

Stage two replaces the current non-Metal display stack with MaxwellAccel and the custom framebuffer/AGDC path. It changes the system snapshot and Auxiliary Kernel Collection, disables OCLP auto-patching, and can result in a black screen. It is **not** part of a clean-install baseline and must not be attempted until stage one is proven and a tested rollback is available.

The manual WindowServer transition is a separate operation. The normal target is:
1. CPU-composited recovery desktop remains available.
2. MaxwellFB and AGDC are confirmed ready.
3. Metal plugin is armed.
4. WindowServer is switched to the Metal compositor.
5. frame delivery and WindowServer stability are checked.
6. automatic rollback restores the CPU path if checks fail.

Do not configure boot-time WindowServer switching until this sequence has been validated repeatedly on the target machine.

## What belongs in OpenCore

For the initial baseline, keep the existing known-good EFI. Do not add GreenMetal kexts to EFI.

Only after the GreenMetal installation guide's stage-two prerequisites have been met should the documented boot arguments `nvaccel=1 nvaccelarm=1` be considered. They enable the accelerator/framebuffer path; they do **not** currently guarantee the separate `debug.maxwell_metal=1` plugin arm or a Metal-composited WindowServer from boot. See [NATIVE_METAL_DESKTOP.md](NATIVE_METAL_DESKTOP.md).

## Stop conditions

Stop and collect diagnostics rather than proceeding if:
- Tahoe cannot boot reliably with the preserved EFI;
- the NVIDIA r387 resource manager is missing or fails to load;
- the preflight reports missing required components;
- there is no independent recovery path;
- the machine is not reachable over SSH and the screen is the only way to recover;
- any install script proposes removing or replacing components not covered by the reviewed plan.
