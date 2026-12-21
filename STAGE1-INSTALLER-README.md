# GreenMetal Stage 1 installer package

This package is intended for macOS 26 Tahoe x86_64 and the Stage 1 Metal-for-apps path only.

The package must include the following files:

- `kext/deploy/MaxwellMetal.kext`
- Stage 1 deployment scripts, LaunchDaemon helper and allow-list
- `kext/gpubundles/NVMTLDriver.bundle`, including `air-runtime/libLLVM.dylib`
- `kext/gpubundles/nvmtl/libnvmtl_translate.dylib`
- `kext/gpubundles/nvmtl/libvulkan_nouveau.dylib`\n- `kext/deploy/mtlprobe` (compiled, signed x86_64 Metal compute test)

The CI package rebuilds the fork's kexts from source and stages the unchanged, upstream-tested x86_64 Metal plugin, NVK, shader translator and LLVM runtime from GreenMetal 0.1.0-alpha. The downloaded release archive is pinned by SHA-256 and cached by GitHub Actions. The original release's kexts are **not** copied; only its user-space runtime is reused. If this fork changes the plugin, NVK patches, translator or LLVM runtime, the full source-build path in `tools/build-stage1-runtime.sh` must be run and the pinned runtime baseline updated deliberately.

## Install

1. Preserve a bootable copy of your current OpenCore EFI and recovery media.
2. Confirm the NVIDIA Web Driver resource manager is loaded and Tahoe is booting reliably.
3. Extract a complete Stage 1 package.
4. Run `sudo bash ./install-stage1.sh`.
5. Reboot and run `bash kext/deploy/pos_boot.sh` as your normal user.\n\nThe post-boot probe must report `PASS`: it must enumerate the GTX 960, compile an MSL compute kernel, execute it through a Metal command queue, and verify the returned buffer. A device-name listing alone is not a pass.

The installer checks Tahoe x86_64, the loaded NVIDIA resource manager, SIP's Kext Signing state, all required runtime files, and code signatures before changing the system. It installs MaxwellMetal and the user-space Metal stack only. It does not install Stage 2 kexts, remove GeForceWeb, or change WindowServer composition.

## Rollback

Run `sudo bash ./uninstall-stage1.sh`. The rollback restores the saved AuxKC and any pre-existing GPUBundles runtime/plugin/allow-list that Stage 1 backed up. If macOS cannot boot, use `kext/deploy/RECUPERACAO.txt` from Recovery to restore the saved Auxiliary Kernel Collection.

A successful CI build is not proof of hardware compatibility. Validate Metal device creation and a real Metal render on the target GTX 960 before considering Stage 2.
