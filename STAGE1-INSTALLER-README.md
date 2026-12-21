# GreenMetal Stage 1 installer package

This package is intended for macOS 26 Tahoe x86_64 and the Stage 1 Metal-for-apps path only.

The package must include the following files:

- `kext/deploy/MaxwellMetal.kext`
- Stage 1 deployment scripts, LaunchDaemon helper and allow-list
- `kext/gpubundles/NVMTLDriver.bundle`, including `air-runtime/libLLVM.dylib`
- `kext/gpubundles/nvmtl/libnvmtl_translate.dylib`
- `kext/gpubundles/nvmtl/libvulkan_nouveau.dylib`

**The currently published CI artifact is incomplete.** It contains the compiled kext and the bare NVMTLDriver executable, but not the complete bundle, LLVM runtime, shader translator, or NVK library. Do not run the installer from that artifact. The installer intentionally stops if any of these files are absent.

## Install

1. Preserve a bootable copy of your current OpenCore EFI and recovery media.
2. Confirm the NVIDIA Web Driver resource manager is loaded and Tahoe is booting reliably.
3. Extract a complete Stage 1 package.
4. Run `sudo bash ./install-stage1.sh`.
5. Reboot and run `bash kext/deploy/pos_boot.sh` as your normal user.

The installer checks Tahoe x86_64, the loaded NVIDIA resource manager, SIP's Kext Signing state, all required runtime files, and code signatures before changing the system. It installs MaxwellMetal and the user-space Metal stack only. It does not install Stage 2 kexts, remove GeForceWeb, or change WindowServer composition.

## Rollback

Run `sudo bash ./uninstall-stage1.sh`. If macOS cannot boot, use `kext/deploy/RECUPERACAO.txt` from Recovery to restore the saved Auxiliary Kernel Collection.

A successful CI build is not proof of hardware compatibility. Validate Metal device creation and a real Metal render on the target GTX 960 before considering Stage 2.
