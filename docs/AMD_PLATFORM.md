# AMD platform audit: Acer Veriton B350 + Ryzen 7 PRO 2700

Status: **target profile recorded; not hardware-validated**.

## Target configuration

- Platform: Acer Veriton B350 / AM4, AMD B350 chipset.
- CPU: AMD Ryzen 7 PRO 2700 (Pinnacle Ridge / Zen+), 8 cores / 16 threads.
- Discrete GPU: ASUS overclocked GeForce GTX 960 2 GB (GM206).
- Integrated graphics: none available in this CPU configuration; the GTX 960 is the only display adapter.
- System memory: 12 GB DDR4.

Acer's Veriton M200-B350 quick specification identifies the B350 chipset and Ryzen R3/R5/R7 support. AMD's B350 platform specification lists a processor-connected PCIe 3.0 x16 graphics link. These establish that the platform is a plausible PCIe host for the GTX 960; they do **not** establish macOS/OpenCore compatibility for this particular BIOS revision.

References:
- Acer, [Veriton M200-B350 Quick Spec](https://www.acer.com/ns/en/IN/tender/Brochure/VERITON%20M200%20B350-%20DESKTOP_2017.pdf)
- AMD, [Socket AM4 chipset specifications](https://www.amd.com/en/products/processors/chipsets/am4.html)

## What the source audit says so far

- The framebuffer personality matches NVIDIA PCI device ID `10de:1401`; this is the GTX 960 device ID used by the reference machine. ASUS board branding/overclocking does not by itself imply a different GPU architecture, but the actual PCI device and subsystem IDs must be checked on the target.
- The accelerator personality matches NVIDIA display-class PCI devices and then performs runtime provider/driver checks. The inspected code does not show an Intel CPU requirement.
- The GPU backend is discovered through IOKit services and the NVIDIA Web Driver resource manager. No AMD CPU-specific backend exists today.
- The only reference machine recorded in the project README uses an Intel Core i3-6100. Therefore, AMD Ryzen boot, PCI enumeration, IOMMU/DMA mapping, interrupt routing, power management and OpenCore kernel-patch interactions remain unverified.
- The project assumes an installed and working NVIDIA Web Driver r387 resource manager. Getting that proprietary driver stack loaded on Tahoe is a separate prerequisite; GreenMetal does not contain NVIDIA binaries.

## Constraints for this target

1. Never assume an `IGPU` device or an iGPU framebuffer exists. Do not use an iGPU as a required boot or recovery path.
2. Keep the GTX 960 on the same PCIe slot and display connection during initial validation.
3. Do not enable the experimental desktop switch-over automatically at boot. The current boot-time fallback and rollback controls must remain available.
4. Do not infer that a successful cross-build means the AMD kernel will load or run the kexts.
5. Build the kexts and user-space components on GitHub Actions where practical; reserve the 12 GB target machine for runtime validation.

## Next AMD-specific checks

When the target system is eventually booted into a safe, recoverable macOS installation, collect only non-identifying details:

- CPU vendor and model string.
- macOS version/build and OpenCore version.
- Acer motherboard identifier/revision and BIOS version (do not share serial numbers).
- GTX 960 PCI vendor/device and subsystem IDs, plus BAR sizes.
- Whether `NVDAResmanWeb`, `NVDAStartupWeb` and the GM100 HAL load successfully.

Do not change Above 4G Decoding, Re-Size BAR, CSM, IOMMU or PCIe settings as a blind fix. Record the current BIOS configuration first; change one variable at a time only when a specific failure points to it.
