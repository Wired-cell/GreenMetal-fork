# GreenMetal Stage 1 installer package

This package is intended for macOS 26 Tahoe x86_64 and the Stage 1 Metal-for-apps path only.

## Contents required

- `kext/deploy/MaxwellMetal.kext`
- Stage 1 deployment scripts, LaunchDaemon helper and allow-list
- `kext/gpubundles/NVMTLDriver.bundle`, including `air-runtime/libLLVM.dylib`
- `kext/gpubundles/nvmtl/libnvmtl_translate.dylib`
- `kext/gpubundles/nvmtl/libvulkan_nouveau.dylib`

The CI artifact currently published by the repository does **not** contain all user-space runtime files above. Do not run this installer from that incomplete artifact. The packaging job must not publish a runnable Stage 1 archive until every required file is supplied and verified.

## Install

1. Preserve a bootable copy of your current OpenCore EFI and recovery media.
2. Confirm the NVIDIA Web Driver resource manager is loaded and Tahoe is booting reliably.
3. Extract the complete package.
4. Run `sudo ./install-stage1.sh`.
5. Reboot and run `kext/deploy/pos_boot.sh` as your normal user.

This installer refuses to proceed if any required component is missing, if the OS/architecture is wrong, if the resource manager is not loaded, or if the code signatures are invalid. It does not install Stage 2 kexts and does not change WindowServer composition.

## Rollback

From the installed system, run `sudo ./uninstall-stage1.sh`. If macOS cannot boot, use the recovery instructions in `kext/deploy/RECUPERACAO.txt` and restore the saved Auxiliary Kernel Collection.

A successful CI build is not proof of hardware compatibility. Validate Metal device creation and a real Metal render on the target GTX 960 before considering Stage 2.
