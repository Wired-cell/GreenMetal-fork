/*
 * test_video_classes - non-destructive GM206 video-engine class probe.
 *
 * Default mode only queries CARD_INFO and CLASSLIST_V2.
 * --alloc additionally creates and frees the NVDEC/NVENC engine objects; it does
 * not allocate surfaces, create channels, submit commands or touch the display.
 * Run only on the target Hackintosh with the Web Driver r387 loaded:
 *   sudo ./build/test_video_classes
 *   sudo ./build/test_video_classes --alloc
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "nvtypes.h"
#include "nvstatus.h"
#include "nvos.h"
#include "nv_escape.h"
#include "nv-ioctl.h"
#include "nv-unix-nvos-params-wrappers.h"
#include "class/cl0080.h"
#include "nvrm_xnu.h"

enum { CLASS_NVDEC_GM206 = 0xB6B0, CLASS_NVENC_GM206 = 0xD0B7 };

static int g_fd = -1;
static NvHandle g_client;
static NvHandle g_device;

static NvU32 api_alloc(NvHandle parent, NvHandle *handle, NvU32 cls, void *params)
{
    NVOS21_PARAMETERS p = {
        .hRoot = g_client, .hObjectParent = parent, .hObjectNew = *handle,
        .hClass = cls, .pAllocParms = params
    };
    if (nvrm_xnu_ioctl(g_fd, NV_ESC_RM_ALLOC, &p, sizeof(p))) return 0xEEEEEEEE;
    *handle = p.hObjectNew;
    return p.status;
}

static NvU32 api_free(NvHandle parent, NvHandle handle)
{
    NVOS00_PARAMETERS p = {
        .hRoot = g_client, .hObjectParent = parent, .hObjectOld = handle
    };
    if (nvrm_xnu_ioctl(g_fd, NV_ESC_RM_FREE, &p, sizeof(p))) return 0xEEEEEEEE;
    return p.status;
}

static NvU32 api_ctrl(NvHandle object, NvU32 command, void *params, NvU32 size)
{
    NVOS54_PARAMETERS p = {
        .hClient = g_client, .hObject = object, .cmd = command,
        .params = params, .paramsSize = size
    };
    if (nvrm_xnu_ioctl(g_fd, NV_ESC_RM_CONTROL, &p, sizeof(p))) return 0xEEEEEEEE;
    return p.status;
}

static int probe_allocations(void)
{
    int failures = 0;
    NV_NVDEC_ALLOCATION_PARAMETERS dec = {
        .size = sizeof(dec), .prohibitMultipleInstances = 0, .engineInstance = 0
    };
    NvHandle hdec = 0;
    NvU32 st = api_alloc(g_device, &hdec, CLASS_NVDEC_GM206, &dec);
    printf("[video] ALLOC NVDEC class 0x%04x: status 0x%08x handle 0x%08x\n",
           CLASS_NVDEC_GM206, st, hdec);
    if (!st && hdec) {
        NvU32 fs = api_free(g_device, hdec);
        printf("[video] FREE NVDEC: status 0x%08x\n", fs);
        if (fs) failures++;
    } else failures++;

    NV_NVENC_ALLOCATION_PARAMETERS enc = {
        .size = sizeof(enc), .prohibitMultipleInstances = 0, .engineInstance = 0
    };
    NvHandle henc = 0;
    st = api_alloc(g_device, &henc, CLASS_NVENC_GM206, &enc);
    printf("[video] ALLOC NVENC class 0x%04x: status 0x%08x handle 0x%08x\n",
           CLASS_NVENC_GM206, st, henc);
    if (!st && henc) {
        NvU32 fs = api_free(g_device, henc);
        printf("[video] FREE NVENC: status 0x%08x\n", fs);
        if (fs) failures++;
    } else failures++;
    return failures ? 1 : 0;
}

int main(int argc, char **argv)
{
    int do_alloc = 0;
    if (argc == 2 && !strcmp(argv[1], "--alloc")) do_alloc = 1;
    else if (argc == 2 && (!strcmp(argv[1], "-h") || !strcmp(argv[1], "--help"))) {
        printf("usage: sudo %s [--alloc]\n", argv[0]);
        printf("default: CARD_INFO + CLASSLIST_V2 only; --alloc creates/frees the two video engine objects\n");
        return 0;
    } else if (argc != 1) {
        fprintf(stderr, "usage: %s [--alloc]\n", argv[0]);
        return 2;
    }
    if (geteuid() != 0) {
        fprintf(stderr, "run with sudo: NVDAUser requires root unless the machine has a special boot configuration\n");
        return 2;
    }

    g_fd = nvrm_xnu_open("/dev/nvidiactl");
    if (g_fd < 0) { perror("nvrm_xnu_open"); return 1; }

    nv_ioctl_card_info_t ci[4];
    memset(ci, 0, sizeof(ci));
    if (nvrm_xnu_ioctl(g_fd, NV_ESC_CARD_INFO, ci, sizeof(ci)) || !ci[0].valid) {
        fprintf(stderr, "[video] CARD_INFO failed or no NVIDIA GPU\n");
        nvrm_xnu_close(g_fd);
        return 1;
    }
    printf("[video] PCI %04x:%04x gpu_id 0x%x\n", ci[0].pci_info.vendor_id,
           ci[0].pci_info.device_id, ci[0].gpu_id);
    if (ci[0].pci_info.vendor_id != 0x10de || ci[0].pci_info.device_id != 0x1401) {
        fprintf(stderr, "[video] expected GTX 960 10de:1401; refusing to allocate video objects on another GPU\n");
        nvrm_xnu_close(g_fd);
        return 2;
    }

    NvHandle hc = 0;
    NvU32 st = api_alloc(0, &hc, 0x41, NULL);
    if (st || !hc) {
        fprintf(stderr, "[video] root client allocation failed: 0x%08x\n", st);
        nvrm_xnu_close(g_fd);
        return 1;
    }
    g_client = hc;

    struct { NvU32 gpuId, gpuFlags, devInst, subInst, sli, board, gi; NvS32 numa; } ii = {
        .gpuId = ci[0].gpu_id
    };
    st = api_ctrl(g_client, 0x205, &ii, sizeof(ii));
    if (st) {
        fprintf(stderr, "[video] GPU_GET_ID_INFO_V2 failed: 0x%08x\n", st);
        goto done;
    }

    NV0080_ALLOC_PARAMETERS dp = { .deviceId = ii.devInst, .hClientShare = g_client,\n                                  .vaMode = NV_DEVICE_ALLOCATION_VAMODE_MULTIPLE_VASPACES };
    NvHandle hd = 0;
    st = api_alloc(g_client, &hd, 0x80, &dp);
    if (st || !hd) {
        fprintf(stderr, "[video] device allocation failed: 0x%08x\n", st);
        goto done;
    }
    g_device = hd;

    struct { NvU32 count; NvU32 classes[200]; } cl;
    memset(&cl, 0, sizeof(cl));
    st = api_ctrl(g_device, 0x800292, &cl, sizeof(cl));
    if (st) {
        fprintf(stderr, "[video] CLASSLIST_V2 failed: 0x%08x\n", st);
        goto done;
    }
    int has_dec = 0, has_enc = 0;
    for (NvU32 i = 0; i < cl.count && i < 200; i++) {
        has_dec |= cl.classes[i] == CLASS_NVDEC_GM206;
        has_enc |= cl.classes[i] == CLASS_NVENC_GM206;
    }
    printf("[video] CLASSLIST_V2: %u classes; NVDEC 0x%04x %s; NVENC 0x%04x %s\n",
           cl.count, CLASS_NVDEC_GM206, has_dec ? "present" : "ABSENT",
           CLASS_NVENC_GM206, has_enc ? "present" : "ABSENT");
    if (do_alloc && (!has_dec || !has_enc)) {
        fprintf(stderr, "[video] --alloc requested but one or both Maxwell video classes are absent; refusing\n");
        st = 0xFFFFFFFFu;
        goto done;
    }
    if (do_alloc) {
        int rc = probe_allocations();
        if (rc) st = 0xFFFFFFFFu;
    }

done:
    if (g_device) {
        NvU32 fs = api_free(g_client, g_device);
        printf("[video] FREE device: status 0x%08x\n", fs);
        if (fs) st = fs;
    }
    if (g_client) {
        NVOS00_PARAMETERS f = { .hRoot = g_client, .hObjectOld = g_client };
        nvrm_xnu_ioctl(g_fd, NV_ESC_RM_FREE, &f, sizeof(f));
        printf("[video] FREE root client: status 0x%08x\n", f.status);
        if (!st) st = f.status;
    }
    nvrm_xnu_close(g_fd);
    if (st) {
        fprintf(stderr, "[video] probe completed with status 0x%08x\n", st);
        return 1;
    }
    puts("[video] probe complete");
    return 0;
}
