# Stage 2 troubleshooting notes (personal)

Last updated: 2026-12-22

This is a running diagnostic record for the GreenMetal Stage 2 installation on the target Tahoe system. It is not an installation guide and does not establish that any proposed fix is safe. Keep the working EFI backup and Recovery available.

## Target machine and known-good baseline

- GPU: ASUS GeForce GTX 960 OC, NVIDIA GM206, PCI ID `10de:1401`, 2 GB.
- OS: macOS Tahoe 26.7.4, build 25G429.
- CPU/platform: AMD Ryzen 7 PRO 2700, no integrated GPU.
- NVIDIA Web Driver / OCLP stack was previously loading.
- Stage 1 was successfully installed and its post-boot probe reported: Metal device creation, shader compilation, GPU execution, and readback succeeded. This proves Metal compute on the GPU, not WindowServer desktop composition.
- Stage 1 loaded `MaxwellMetal.kext` 0.7.6 alongside NVIDIA Web Driver RM/HAL components.

## Stage 2 boot attempt

- Stage 2 boot argument added: `nvaccel=1`.
- Boot reached a brief black screen and cursor flash, then remained on verbose output for more than five minutes without reaching the desktop.
- Visible repeated errors:
  - `com.apple.driver.IOVersatile` failed to load with `0xdc00800e`.
  - Message reported unresolved dependencies / `OSBundleLibraries` missing or invalid type.
  - Related `IOVersatile` class allocations failed.
- The same log then showed NVAccel user-client creation messages for `NV2DContext` and `IOAccelDisplayPipeUserClient2`. These are encouraging initialization signs but do not prove successful GPU rendering or WindowServer acceleration.
- No conclusion has been established that IOVersatile is the cause of the hang. It may be an unrelated Apple kext failure.

## Recovery volume layout observed

From `diskutil apfs list` in Recovery:

- Installed system volume: `disk6s4`, named `Install Macos here`, mounted at `/Volumes/Install Macos here`.
- Installed Data volume: `disk6s1`, named `Install Macos here - Data`, mounted at `/Volumes/Install Macos here - Data`.
- Installed Preboot: `disk6s2`.
- Installed Recovery: `disk6s3`.
- Recovery Base System appeared as `disk1s1`.
- Main container showed about 73.7 GB unallocated/free at the time of inspection.
- `diskutil apfs listSnapshots disk6s4` showed one non-purgeable sealed update snapshot named with prefix `com.apple.os.update-`. No new snapshot was created during this troubleshooting.

## Installed Stage 2 files observed

Under `/Volumes/Install Macos here - Data/Library/Extensions`:

- `MaxwellMetal.kext` present.
- `MaxwellAccel.kext` present.
- NVIDIA Web Driver kext bundles were present, including `NVDAStartupWeb.kext`, `NVDAResmanWeb.kext`, and GM100/GeForce-related bundles. Several test/backup variants were also listed; do not assume every listed bundle is active.

Under `/Volumes/Install Macos here - Data/Library/KernelCollections`:

- `AuxiliaryKernelExtensions.kc` present, approximately 14 MB.
- `AuxiliaryKernelExtensions.kc.troca` present, approximately 14 MB.
- `AuxiliaryKernelExtensions.kc.maxwell-backup` and `.maxwell-prev` present, approximately 15 MB each.
- These filenames indicate the installer retained multiple collections. Their actual contents and boot selection have not yet been verified.

Kext Info.plist values read from the Data volume:

- MaxwellMetal bundle ID: `local.maxwell.MaxwellMetal`; version `0.7.6`.
- MaxwellAccel bundle ID: `local.maxwell.MaxwellAccel`; version `0.4.6`.
- MaxwellAccel `OSBundleLibraries` entries observed:
  - `com.apple.kpi.mach = 8.0`
  - `com.apple.kpi.libkern = 8.0`
  - `com.apple.kpi.bsd = 8.0`
  - `com.apple.iokit.IOSurface = 1.0`
  - `com.apple.kpi.iokit = 8.0`
  - `com.apple.iokit.IOPCIFamily = 1.0.0b1`
  - `com.apple.iokit.IOGraphicsFamily = 1.0.0b1`
  - `com.apple.iokit.IOAcceleratorFamily2 = 2.0.0`

Apple kext metadata read from the installed system:

- `/Volumes/Install Macos here/System/Library/Extensions/IOVersatile.kext` exists.
- Bundle ID: `com.apple.driver.IOVersatile`.
- Version: `2.5.1`.
- Its `OSBundleLibraries` is a dictionary, with entries including `com.apple.kpi.bsd`, `com.apple.kpi.libkern`, `com.apple.iokit.IOSerialFamily`, `com.apple.iokit.IOHIDFamily`, `com.apple.kpi.iokit`, `com.apple.kpi.mach`, `com.apple.iokit.IOAudio2Family`, `com.apple.driver.AppleSMC`, and `com.apple.kpi.private`.
- Presence and a valid-looking plist do not prove that all dependencies are present in the booted kernel collection.

## NullMoth issue / version lead

- User identified a NullMoth GitHub issue where the reporter said they got it working with 2.8.1 rather than 2.5.0.
- Issue examined: https://github.com/nullmoth/1401/issues/87
- Official NullMoth 2.8.1 release: https://github.com/nullmoth/nvidia-macos-driver/releases/tag/v2.8.1
- The 2.8.1 release notes say the driver itself is unchanged from 2.8; 2.8.1 mainly changed download fallback and verification. The report therefore needs more context before treating 2.8.1 as a driver fix.
- The issue discussion also mentioned PCI-device initialization / Resizable BAR as a possible factor on that reporter's dual-processor platform. This is not established as relevant to this Ryzen/GM206 machine.
- Do not replace GreenMetal's Maxwell components with NullMoth binaries without checking architecture, GPU generation, ABI, dependencies, and source compatibility. Applicability to GM206 has not been established.

## Current hypotheses (unconfirmed)

1. The Stage 2 Auxiliary Kernel Collection may contain MaxwellAccel but have a dependency, compatibility, or activation issue.
2. The IOVersatile error may be unrelated to the graphics hang; it should not be patched or removed based only on the visible log.
3. A PCI/GM206 initialization issue is possible, but there is not yet evidence that Resizable BAR is involved on this machine.
4. WindowServer/MaxwellFB/MaxwellAGDC finishing steps have not run because macOS has not completed booting. Their absence from the current Data-volume kext listing is consistent with the documented staged installer flow; it is not yet the primary proven cause.

## Next diagnostic action

Use Recovery's `kmutil inspect` to inspect the installed Auxiliary Kernel Collection directly, rather than relying only on the existence of kext folders and KC files.

Recovery's `kmutil inspect --help` output showed:
- `-A, --auxiliary-path <auxiliary-path>`: path to the auxiliary kernel collection.
- `-S, --system-path <system-path>`: path to the system kernel collection.
- `-B, --boot-path <boot-path>`: path to the boot kernel collection.
- `-b, --bundle-identifier <bundle-identifier>`: filter for a bundle identifier.
- `--show-extension-info`: show extension information.
- `--json`: print collection section layout as JSON.

Suggested first read-only inspection (run in Recovery Terminal):

```bash
kmutil inspect -A "/Volumes/Install Macos here - Data/Library/KernelCollections/AuxiliaryKernelExtensions.kc" -b local.maxwell.MaxwellAccel --show-extension-info
```

If Recovery rejects this syntax, consult its local `kmutil inspect --help`; do not substitute a create/repair command. Also inspect `local.maxwell.MaxwellMetal` and the collection without the bundle filter. No files should be changed until collection membership and dependency errors are understood.

## Safety / state

- User explicitly wants to fix the current Stage 2 installation, not revert to Stage 1.
- Do not run rollback, restore a previous AuxKC, delete kexts, or change boot arguments without explicit discussion and a targeted reason.
- No SSH is available on the Hackintosh; do not make SSH a prerequisite.
- User has an EFI backup, macOS Recovery, and Linux available for offline recovery.
- No new APFS snapshot should be created as part of troubleshooting.
- All Portuguese installer messages/documentation should be translated into English for this user.


## New Recovery inspection result (2026-12-22)

- User ran:
  `kmutil inspect -A "/Volumes/Install Macos here - Data/Library/KernelCollections/AuxiliaryKernelExtensions.kc" -b local.maxwell.MaxwellAccel --show-extension-info`
- Recovery printed:
  - `No variant specified, falling back to release`
  - `Warning: com.apple.driver.KextExcludeList was not found!`
  - `auxiliary kext collection at .../AuxiliaryKernelExtensions.kc (...):`
  - `Extension Information:` followed by no extension details.
- This output alone is inconclusive: it does not explicitly say "not found", and the command omitted the explicit `-a x86_64` architecture used by the installer's own inspection helpers. Re-run inspection with explicit architecture and compare the active KC with the staged `.troca` and saved `.pre-troca` collections before changing anything.
- The source `accel/Info.plist` on the Stage 2 branch confirms bundle ID `local.maxwell.MaxwellAccel`, version `0.4.6`, and the same eight `OSBundleLibraries` dependencies the user read from the installed copy. The plist is structurally a dictionary; no malformed type was found in this source copy.
- The active KC, staged KC, and backup KCs are separate files. Presence of `MaxwellAccel.kext` in `/Library/Extensions` does not prove that it is in the KC selected at boot.

## Cross-reference: NullMoth issue #87

- Upstream issue: https://github.com/nullmoth/1401/issues/87
- The reporter's Tahoe boot log contains the same `IOVersatile` dependency error and failed class allocations seen on this machine.
- In a comment, the reporter described a PCI-device-list / dual-processor-board problem: boot hung with a Resizable BAR larger than 64 MB, while smaller values let boot continue but the driver was not picked up. A later comment says "got it with 2.8.1".
- The 2.8.1 release notes say the driver itself was unchanged from 2.8; the release primarily fixed download fallback and file verification. Thus the comment establishes a successful configuration after moving to 2.8.1, but does not establish that a driver-code change fixed `IOVersatile`.
- This report used an RTX 3080 Ti and a dual-Xeon Huananzhi X99-F8D board. Its PCI/ReBAR finding is not directly transferable to this Ryzen 7 PRO 2700 + GM206 system.
- GreenMetal's Maxwell path uses the r387 NVIDIA Web Driver and a custom `MaxwellAccel` port. NullMoth's current driver targets Turing and newer and uses a different NVRM/GSP architecture. Do not replace GreenMetal's Maxwell kexts with NullMoth 2.8.1 binaries. A compatible source-level change would need to be identified and ported deliberately.

## Updated next diagnostic

In Recovery, compare the three Auxiliary Kernel Collections with explicit x86_64 architecture and filter for the relevant Maxwell/NVIDIA bundle IDs. This is read-only. Do not rebuild, replace, or delete any collection until membership of each file is established.


## Active/staged AuxKC membership confirmed (2026-12-22)

The user ran `kmutil inspect -a x86_64 -A <collection> -b local.maxwell.MaxwellAccel --show-extension-info` against five collections. All five emitted the generic Recovery warning `com.apple.driver.KextExcludeList was not found!`; this warning did not prevent extension information from being printed.

- Active `AuxiliaryKernelExtensions.kc`: contains `local.maxwell.MaxwellAccel 0.4.6`, `local.maxwell.MaxwellMetal 0.7.6`, NVIDIA Startup/Resman, and GM100/GF100/GK100/GP100 HALs. It does not list `GeForceWeb`.
- `.kc.troca`: also contains MaxwellAccel 0.4.6 and MaxwellMetal 0.7.6 plus the NVIDIA Startup/Resman/HAL set; no GeForceWeb.
- `.kc.pre-troca`: contains MaxwellMetal and NVIDIA Startup/Resman/HALs plus GeForceWeb, but no MaxwellAccel.
- `.kc.maxwell-backup` and `.kc.maxwell-prev`: contain the older Web Driver set including GeForceWeb, but no MaxwellAccel.
- Therefore the active and staged Stage 2 collections both enumerate MaxwellAccel. The previous/pre-transition collections do not. This rules out the simple hypothesis that MaxwellAccel was omitted from the active AuxKC.
- The repeated KextExcludeList warning is not the differentiator: it appears for every inspected collection, including older collections where extension metadata is successfully printed.
- The boot failure must now be investigated as a runtime/load/dependency/initialization issue, not by blindly rebuilding the AuxKC or copying MaxwellAccel into it again. Preserve all current collections and backups.

## Next repair investigation

- Correlate the boot log's `com.apple.driver.IOVersatile` dependency-resolution failure and failed IOVersatile class allocations with the Stage 2 MaxwellAccel load/attach path. The fact that MaxwellAccel is present in the AuxKC does not prove it successfully loaded or attached to the GM206.
- Inspect the exact Tahoe 26.7.4 `IOVersatile.kext` bundle metadata and its declared dependencies, then compare those with the boot log and the exact MaxwellAccel binary's linked symbols/dependencies. Do not remove or replace Apple's IOVersatile kext as a speculative fix.
- Do not replace the GreenMetal MaxwellAccel with NullMoth 2.8.1 binaries: upstream 2.8.1 is not established as a compatible Maxwell/r387 build. Treat the NullMoth issue report as a lead for source-level investigation only.


## Recovery kmutil BootKC inspection correction (2026-12-22)

- An attempted inspection passed `BootKernelExtensions.kc` using `kmutil inspect -S`, which returned: `error occurred while loading system kext collection: Prelink info has no _BootKCID`.
- This is consistent with using the System KC option for a Boot KC file. The command has not established corruption of the collection or of IOVersatile.
- For the BootKC file, use the `-B` / `--boot-path` option (not `-S` / `--system-path`). Re-run as a read-only inspection before drawing conclusions.


## IOVersatile absent from BootKC-filtered output (2026-12-22)

- With the corrected `-B` option, the user inspected `BootKernelExtensions.kc` filtered by `com.apple.driver.IOVersatile`.
- Output showed the generic Recovery `KextExcludeList` warning, the BootKC UUID, and an empty `Extension Information:` section.
- This only means the requested bundle ID was not listed in that BootKC query. It does not establish that IOVersatile is absent from the System KC or that the BootKC is corrupt. IOVersatile may be in `SystemKernelExtensions.kc`.
- Next read-only check: verify the System KC file exists, then inspect it with `-S` (System KC) and the same bundle-ID filter. Do not modify Apple's IOVersatile kext.


## Tahoe IOAcceleratorFamily2 dependency metadata checked (2026-12-22)

- The user queried the installed system's `IOAcceleratorFamily2.kext` `CFBundleVersion` and reported `487.4.4`.
- The user also supplied the `OSBundleLibraries` dictionary for this installed Apple accelerator component. It contains:
  - `com.apple.kpi.bsd = 9.0.0b1`
  - `com.apple.driver.AppleMobileFileIntegrity = 1.0.1`
  - `com.apple.kpi.libkern = 9.0.0b1`
  - `com.apple.iokit.IOSurface = 87.0`
  - `com.apple.kpi.iokit = 9.0.0b1`
  - `com.apple.iokit.IOPCIFamily = 1.0.0b1`
  - `com.apple.kpi.mach = 9.0.0b1`
  - `com.apple.iokit.IOGraphicsFamily = 1.0.0b1`
  - `com.apple.kpi.unsupported = 9.0.0b1`
  - `com.apple.kpi.private = 10.0.0d3`
  - `com.apple.iokit.IOReportFamily = 1.0`
- Comparison with the installed `MaxwellAccel.kext` metadata: MaxwellAccel declares `IOAcceleratorFamily2 = 2.0.0`, `IOSurface = 1.0`, and KPI dependencies at `8.0`. The reported Tahoe versions are newer, so the version numbers alone do not indicate that the declared minimum versions are unmet.
- However, the Tahoe accelerator dependency set includes `AppleMobileFileIntegrity`, `kpi.unsupported`, and `IOReportFamily` entries not declared by MaxwellAccel. This is a metadata difference worth checking against the actual binary/API use, but it is not by itself proof of a load failure: a kext does not automatically need to repeat every dependency of a dependency.
- The earlier `IOVersatile` error is not explained by this version check. Do not change the Apple kext or raise/lower MaxwellAccel dependency versions speculatively.
- Next useful investigation is source/binary compatibility with Tahoe's newer IOAcceleratorFamily2 / IOSurface interfaces, plus the exact kext load failure from the boot log. The active AuxKC already contains MaxwellAccel, so do not rebuild it merely to address membership.


## MaxwellAccel executable architecture confirmed; Recovery tooling limits (2026-12-22)

- In Recovery, the user confirmed the executable directory contains the file named `MaxwellAccel`, matching the `CFBundleExecutable` value in the bundle's Info.plist.
- Recovery does not provide the `file`, `lipo`, `strings`, or `otool` commands in this environment. Do not keep asking the user to run those unavailable developer utilities.
- The user ran:
  `od -An -tx1 -N4 "/Volumes/Install Macos here - Data/Library/Extensions/MaxwellAccel.kext/Contents/MacOS/MaxwellAccel"`
  and reported the first four bytes: `cf fa ed fe`.
- `cf fa ed fe` is the 64-bit little-endian Mach-O magic for a thin x86_64 executable. This confirms the installed MaxwellAccel binary is built for the Intel x86_64 architecture required by this AMD Hackintosh; it is not an ARM-only binary.
- The user ran `plutil -p` on the installed MaxwellAccel Info.plist. It reports:
  - `CFBundleExecutable = MaxwellAccel`
  - `CFBundleIdentifier = local.maxwell.MaxwellAccel`
  - `CFBundleVersion = 0.4.6`
  - `OSBundleLibraries` is a dictionary with the eight dependencies already recorded above.
  - IOKit personality `NVAccel`: `IOClass = NVAccel`, `IOProviderClass = IOPCIDevice`, NVIDIA vendor match `0x000010de&0x0000ffff`, display-class match `0x03000000&0xff000000`, and Metal plugin name/class `NVMTLDriver` / `NVMTLDevice`.
- The plist is structurally valid and its executable name matches the file found in the bundle. This does not prove that the binary's linked libraries, unresolved symbols, or runtime API compatibility are correct.
- `otool -L` could not be run because `otool` is also absent in Recovery. Do not claim linked-library compatibility has been checked.
- Conclusion: wrong CPU architecture and missing executable are ruled out. Runtime/API compatibility, unresolved symbols, and actual kext load/attach behavior remain open. Next choose a binary-inspection method actually available in this Recovery environment, or inspect the same binary from Linux; do not make changes to the installed kext or AuxKC based on the architecture result alone.


## Original GreenMetal upstream and Claude diagnostics reviewed (2026-12-22)

### Upstream requirements

- Confirmed the original repository is Johncall20/GreenMetal. Read its README, docs/INSTALL.md, issues #1–#9, and the issue #7 release comment.
- The full GreenMetal graphics stack has four kexts: MaxwellMetal (kernel backend/VRAM/page flip), MaxwellAccel (IOAccelerator), MaxwellFB (framebuffer), and MaxwellAGDC (AppleGraphicsDeviceControl).
- Important staging nuance from upstream INSTALL.md: Stage 1 adds MaxwellMetal; the Stage 2 switch builds a collection with Web Driver minus GeForceWeb plus MaxwellMetal and MaxwellAccel; the subsequent update step adds MaxwellFB and MaxwellAGDC. The final display stack needs all four. Thus the initial two-kext Stage 2 collection is intentional staging, not the final installation state.
- Upstream issue #3, “Metal desktop straight from boot,” says the author's machine initially boots to a CPU-composited desktop; nvaccel=1 starts the accelerator, nvaccelarm=1 arms it at boot, and a separate post-login script switches WindowServer to Metal/IOPresentment. It explicitly records crash-loop/watchdog risk if WindowServer dies and restarts on the wrong path.
- Issue #7's release comment says the release archive contains four kexts and the Metal stack. It also warns that kmutil create can silently drop kexts not owned by root while exiting 0. Therefore verify actual AuxKC membership and ownership; never trust exit status alone.
- Sources: https://github.com/Johncall20/GreenMetal ; https://github.com/Johncall20/GreenMetal/blob/main/docs/INSTALL.md ; https://github.com/Johncall20/GreenMetal/issues/3 ; https://github.com/Johncall20/GreenMetal/issues/7

### Claude scripts and outputs reviewed

- Reviewed gm-diag.sh, gm-finish.sh, gm-open.sh, gm-check.sh, gm-cpu-desktop.sh, report.txt, check.txt, GreenMetalDiag.zip, and the screenshot.
- Do not ask the user to run file, lipo, strings, or otool in Recovery; those developer tools are absent there. Future Recovery guidance must use pre-made scripts built only from commands verified present in Recovery, or do binary inspection from Linux.

### Evidence from report.txt (10:39–10:41)

- WindowServer and loginwindow were running at both 60 seconds and 180 seconds.
- Loaded kexts included NVDAStartupWeb, NVDAResmanWeb, NVDAGM100HalWeb, MaxwellMetal 0.7.6, MaxwellAccel 0.4.6, and Apple IOAcceleratorFamily2 487.4.4.
- IORegistry showed NVAccel registered, matched, active, and with NVMTLDriver/NVMTLDevice properties.
- Sysctls: debug.nvaccelfb=1, debug.nvaccel_scanout=0, debug.nvaccel_iop=0.
- The Metal plugin log showed NVMTLDevice initialized inside WindowServer, WindowServer allow-listed, NVK descriptor heaps and render pipeline states created, and GPU heaps allocated. This is strong evidence WindowServer loaded the Metal plugin and issued GPU work; it does not prove successful display scanout or stable presentation.
- Kernel logs showed surface shaping and GPU virtual-memory mapping, including a message that the GPU can reach the mapped bytes.
- MaxwellFB was not listed in this early collector snapshot, which predates the later finish-stage installation.

### gm-open.sh experiment

- Before: debug.nvaccelfb=1, debug.nvaccel_scanout=0, debug.nvaccel_iop=0.
- The script set debug.nvaccel_iop=0 and debug.nvaccelfb=3; afterwards debug.nvaccel_scanout=1.
- Kernel logs then showed NVDisplayPipe::initFramebufferResource binding resources over a live scanout physical address, 1920x1080, with a 23777280-byte allocation. This proves scanout resource initialization began after opening the gate; it does not prove stable flips or a stable desktop.
- WindowServer restarted during the experiment. Inspect the collected WindowServer crash and spin reports before enabling this transition automatically.

### gm-finish.sh and report-cpu.txt

- report-finish.txt says the finish stage built a trial AuxKC from the current collection plus MaxwellFB/AGDC, backed up the old collection as GreenMetal-Stage2-backup-20261222-111311, updated AuxKC, installed a one-shot desktop transition job with IOPresentment still OFF, reported FINISH OK, and shut down.
- report-cpu.txt shows a registered, matched, active MaxwellFB IOService with a valid 1920x1080 mode, 148.5 MHz pixel clock, and IOAccelTypes pointing to NVAccel. MaxwellFB therefore did load and attach in that boot.
- report-cpu.txt does not independently prove MaxwellAGDC loaded/attached because it did not collect the loaded-kext list or AGDC registry service.
- The helper logged that it restarted WindowServer; this does not prove the restarted WindowServer used Metal.

### gm-cpu-desktop.sh is a CPU fallback, not an acceleration fix

- It changes WindowServer's allow-list rule from !WindowServer to -WindowServer, sets CoreDisplay useMetal=NO and useIOP=NO, and disables the automatic desktop-transition jobs.
- Therefore it deliberately denies WindowServer the GreenMetal Metal device and disables the Metal compositor path. MaxwellFB may remain loaded, but the desktop is intentionally on the CPU path.
- It does not remove the four kexts or rebuild AuxKC. It creates a report3 LaunchDaemon for evidence collection.
- Do not interpret this state as successful desktop acceleration or as a reason to roll back Stage 2. It is a controlled CPU fallback from which to debug the transition.

### Panic file in GreenMetalDiag.zip

- Kernel-2026-12-22-140047.panic reports: platform sandbox invalid (out-of-range address) @parse.h:21.
- Panicked process is xpcproxy (pid 107). The only kext named in the panic backtrace is Apple com.apple.security.sandbox (300.0), with AppleMobileFileIntegrity and other Apple dependencies.
- This panic file does not name MaxwellAccel, MaxwellMetal, MaxwellFB, MaxwellAGDC, or NVIDIA Web Driver components. This specific panic is not attributable to GreenMetal on the evidence in the file; it may be a separate Tahoe sandbox/xpcproxy failure. Correlate timestamps and full panic text before assigning cause.
- Do not assume this panic file is the same incident as the on-screen photograph unless timestamps and full panic details match.

### Current conclusion and next work

- Positive evidence: NVAccel service active; WindowServer loaded NVMTLDriver and issued GPU work; scanout resource initialization began when the scanout gate was opened; MaxwellFB subsequently loaded and attached.
- Not yet proven: MaxwellAGDC loaded/attached, WindowServer successfully presented frames through MaxwellFB/scanout, or IOPresentment/zero-copy flips work.
- Do not reinstall Stage 1 or blindly duplicate kexts. Next verify all four kexts are present in the final booted AuxKC and check AGDC service registration; then analyze the WindowServer .ips and spin reports from transition attempts against NVAccel scanout/flip logs. Keep IOPresentment disabled until scanout is demonstrated stable.


### WindowServer crash reports inside GreenMetalDiag.zip analyzed (2026-12-22)

- The archived WindowServer .ips files are userspace crash reports, distinct from the xpcproxy kernel panic above.
- Early WindowServer exits at 08:32 and 10:39 are SIGABRT in Apple CoreAnimation OpenGL surface handling: CA::OGL::Context::push_surface / FlattenNode::retain_surface / ImagingNode::render. Both reports list NVMTLDriver and libnvmtl_translate.dylib among loaded images.
- During the gm-open scanout-gate experiment, WindowServer restarted repeatedly and then crashed with SIGSEGV / KERN_INVALID_ADDRESS (often null, sometimes 0x84) in Apple CoreAnimation software rasterization paths: CA::OGL::SW::scanline / scan_convert, and in one report layer_blit_byte_ARGB8_RGB8. Those reports also list NVMTLDriver and libnvmtl_translate.dylib among loaded images.
- These are not kernel panics and do not directly identify the faulting instruction as inside NVMTLDriver; however, the repeated WindowServer crashes are temporally associated with the Metal plugin being loaded and the transition experiment. They strongly establish that the current WindowServer Metal/scanout transition is unstable. The exact plugin/API interaction or Apple CoreAnimation path still needs symbol/diagnostic analysis.
- The xpcproxy sandbox kernel panic at 14:00:47 is a separate report and must not be confused with these WindowServer process crashes.
- This supports keeping automatic WindowServer Metal switching disabled until the crash is fixed. The app-level Metal compute path can still work independently; do not conflate it with a stable desktop compositor.


## Recovery diagnostic ZIP reviewed (2026-12-22; collection 09:19:33)

### Confirmed current installation state

- The Recovery diagnostic ZIP shows the ACTIVE AuxKC at `/Library/KernelCollections/AuxiliaryKernelExtensions.kc` contains all four GreenMetal kexts:
  - MaxwellMetal 0.7.6
  - MaxwellAccel 0.4.6
  - MaxwellFB 0.2.2
  - MaxwellAGDC 0.4.2
- The active AuxKC also contains NVIDIA Startup, Resman and GM100 HAL plus GF100/GK100/GP100 HAL bundles. GeForceWeb is intentionally absent from this Stage 2 collection, consistent with the documented GreenMetal Stage 2 replacement path; do not add GeForceWeb blindly.
- All four GreenMetal kext bundle directories and their executables are present under Data/Library/Extensions. Their observed directory and executable ownership is root:wheel; executable mode is 755. No ownership failure is evident in this inventory.
- All four executable files begin with Mach-O magic `cf fa ed fe`, confirming thin x86_64 Mach-O format. This does not validate linked symbols or API compatibility.
- All four plist files were readable by plutil. MaxwellFB personality specifically matches PCI ID `0x140110de` (GTX 960 GM206). MaxwellAGDC executable is `NVRMAGDC` and its declared dependency is AppleGraphicsDeviceControl 1.0.0.
- The `.troca` staged AuxKC contains MaxwellMetal and MaxwellAccel but not MaxwellFB/AGDC; this is the earlier intermediate Stage 2 collection. The active AuxKC is the later finished collection with all four. Therefore the current boot's problem cannot be explained by the simple claim that the active AuxKC lacks the final two kexts.
- Current NVRAM boot-args from Recovery are exactly: `-v debug=0x100 keepsyms=1 npci=0x3000 alcid=1 -no_compat_check revpatch=sbvmm amfi_get_out_of_my_way=0x1 ngfxgl=1 ngfxcompat=1 nvda_drv_vrl=1 nvaccel=1`. No `nvaccelarm=1` token is present.
- System KC filtered query for IOVersatile returned no extension info. This remains inconclusive about whether it is supplied by another collection/path; do not remove Apple's IOVersatile.
- APFS system volume is sealed and has one non-purgeable update snapshot. Data volume has ~73.2 GB free. Do not create or delete snapshots.

### Crash-report evidence

- The ZIP contains numerous WindowServer crash reports from earlier boots (11:13–11:16), plus watchdog stackshots. They are not a crash report from the user's most recent failed Recovery boot; the latest boot attempt did not generate a new report in this collection.
- WindowServer crashes at 11:15:53 and 11:16:14 are SIGSEGV / KERN_INVALID_ADDRESS in Apple's CoreAnimation software-rasterizer/blit paths: `CA::OGL::SW::scanline`, `CA::OGL::SW::scan_convert`, and `layer_blit_byte_ARGB8_RGB8`.
- WindowServer at 11:16:56 likewise SIGSEGVs at address 0x84 in `CA::OGL::SW::scanline` after `CGBlt_fillBytes` / `memset_pattern16_sse_np`.
- An earlier 11:13:04 report is SIGABRT in Apple's `CA::OGL::Context::push_surface` / `FlattenNode::retain_surface` / `ImagingNode::render` assertion path.
- These faulting frames are in Apple CoreAnimation software OGL/rasterization code, not directly inside the GreenMetal plugin. NVMTLDriver is present in the WindowServer loaded-image lists in these reports, so an interaction remains plausible, but the report alone does not prove the plugin caused the Apple-side fault.
- A separate 10:55 watchdog stackshot records WindowServer initialization incomplete after IOKitWaitQuiet, following a prior signal-11 exit. This reinforces that WindowServer was not stabilizing during those earlier experiments.
- The kernel panic report at 14:00:47 is a distinct xpcproxy / Apple sandbox panic, not a GreenMetal backtrace. Do not conflate it with the WindowServer crashes or the later photographed verbose hang.

### Current repair decision

- Do not rebuild the AuxKC or reinstall/add the four GreenMetal kexts: the current active AuxKC already contains all four, and the on-disk bundle ownership is root:wheel.
- Do not enable `nvaccelarm=1` or IOPresentment yet. The current boot-args have `nvaccel=1` only, and the desktop transition has repeatedly produced WindowServer crashes.
- A controlled isolation test is warranted: preserve the exact current boot-args, remove only `nvaccel=1` from NVRAM, and attempt one boot. This does not uninstall GreenMetal or alter the AuxKC; it tests whether accelerator activation is the immediate cause of the boot hang. The original boot-args must be restorable exactly. If boot proceeds with nvaccel disabled, next patch/debug the accelerator/scanout activation path; if it still hangs, investigate the broader NVIDIA/Apple graphics initialization path rather than attributing it to the GreenMetal accelerator alone.
- Script prepared: `GreenMetal-Boot-Isolation.sh`, usage `bash <script> disable` then `bash <script> restore`. It backs up the exact current boot-args in `/Users/Shared/GreenMetal-boot-args-before-isolation.txt`, removes only the exact `nvaccel=1` token, verifies the NVRAM write, and provides an exact restore mode. It does not touch kexts, AuxKC, snapshots, system volume, or EFI.


## Additional Claude full.zip diagnostics and guarded Stage 3 profile (2026-12-22)

### New uploaded archive reviewed
- Reviewed full.zip, including run-first.txt, run.txt, 10_metal_total.sh, nvmtl-allow-troca.txt, 18:59 test logs, 16:45 test logs, WindowServer .ips reports, and watchdog spin reports.
- Important distinction: the archive contains two separate runs. The 16:45 attempt (`run-first.txt`) failed safely: only one IOP submission, blank frame, no changing samples, and the upstream script invoked its CPU fallback. The later 18:59 attempt (`run.txt`) passed the upstream 300-second WindowServer/IOPresentment checks: WindowServer PID remained stable, IOP success count rose 0 -> 9942, failures 0, empty 0, and final sample had 64/64 nonzero and varied values.
- The 18:59 successful attempt identified `GeForce GTX 960 (NVK GM206-A)` as UP inside the WindowServer Metal process, and logs show IOPresentment created presentation objects, valid AGDC nodes and successful AGDC plane scaler/capability conversions.
- This proves the Metal backend was initialized inside WindowServer and that changing surface data reached the IOPresentment pipe during that test. It does not by itself prove physical scanout or page-flip success.
- Counters in the successful 18:59 run: `debug.nvaccel_iop_ok=9942`, `iop_fail=0`, `iop_empty=0`, `iop_last_nz=64`, `iop_last_varied=64`, `heads_piped=1`; however `debug.nvaccel_iop_flip=0`, `debug.nvaccel_iop_flips=0`, and `debug.mxflip_count=0`. The test did not set FLIP=1, so zero flips were expected; no zero-copy flip conclusion can be drawn from that run.
- AGDC counters: commands 364, refused 201, K5 link 9, K5 caps 9, seven FB maps. Need further understand refused commands/capability warnings (`0x80e`, capabilities requested with no devices); do not assume all AGDC operations succeeded.
- The 18:59 test's `run.sh` wrapper then deliberately writes the CPU fallback allow-list (`-WindowServer`) and CoreDisplay `useMetal=NO`, `useIOP=NO` for the next boot. This is an intentional safety reset for subsequent boot, not a rollback of the kexts. The Metal session can remain active until reboot because those settings are written after WindowServer starts.
- Earlier WindowServer .ips reports, including the 16:48 report, show `EXC_BAD_ACCESS` / `SIGSEGV` in Apple `CA::OGL::SW::scanline` / `scan_convert` with NVMTLDriver loaded. These reports predate the later 18:59 stable 300-second test and must not be conflated with it. The later successful run is evidence the transition can remain stable for five minutes under its tested profile, not proof all sessions are stable.
- The original `10_metal_total.sh` comments document a more advanced no-copy profile: `SURFSHARE=3 FLIP=1 PERFIL=1`, using MaxwellAccel's surface-sharing/flip controls. The successful 18:59 test did not use this profile. Next guarded experiment should use that exact upstream profile, with the script's built-in WindowServer/flip-stall/page-off rollback. Do not enable IOPresentment or scanout by hand from Recovery; runtime sysctls must be applied by the installed macOS kernel.

### Guarded Stage 3 boot activation prepared
- A Recovery installer script was prepared to back up the existing allow-list, CoreDisplay preferences and prior diagnostic LaunchDaemon; set the upstream CPU-safe WindowServer allow-list and CoreDisplay preferences for initial boot; and install a one-shot-per-boot LaunchDaemon.
- The LaunchDaemon waits for macOS startup and invokes the original installed `10_metal_total.sh` with `SURFSHARE=3 FLIP=1 PERFIL=1 ESPERA=300`. It leaves the upstream script's built-in fallback in control. It does not modify kexts, AuxKC, snapshots, SIP, EFI, or boot-args.
- Do not claim the no-copy flip path works until `debug.nvaccel_iop_flips` and `debug.mxflip_count` show actual flips and the user confirms the display is visually stable.
