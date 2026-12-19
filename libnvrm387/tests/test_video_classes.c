/*
 * test_video_classes - non-destructive GM206 NVDEC/NVENC class-list probe.
 *
 * It creates/frees temporary RM client/device objects, then queries CARD_INFO and
 * CLASSLIST_V2 through libnvrm387/NVDAUser. It does not allocate video engine
 * objects, channels, surfaces, or submit commands.
 * Engine objects are channel children; a later hardware test must create a
 * valid Maxwell GPFIFO channel before attempting NVDEC/NVENC object allocation.
 *
 * Run on the target Hackintosh with NVIDIA Web Driver r387 loaded:
 *   sudo ./build/test_video_classes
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
#include "class/clb6b0.h"
#include "class/cld0b7.h"
#include "nvrm_xnu.h"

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

int main(int argc, char **argv)
{
    if (argc == 2 && (!strcmp(argv[1], "-h") || !strcmp(argv[1], "--help"))) {
        printf("usage: sudo %s\n", argv[0]);
        puts("Read-only CARD_INFO + CLASSLIST_V2 query; no engine objects or channels are allocated.");
        return 0;
    }
    if (argc != 1) {
        fprintf(stderr, "usage: %s\n", argv[0]);
        return 2;
    }
    if (geteuid() != 0) {
        fprintf(stderr, "run with sudo: NVDAUser requires root unless the machine has a special boot configuration\n");
        return 2;
    }

    g_fd = nvrm_xnu_open("/dev/nvidiactl");
    if (g_fd < 0) { perror("nvrm_xnu_open"); return 1; }

    int rc = 0;
    nv_ioctl_card_info_t ci[4];
    memset(ci, 0, sizeof(ci));
    if (nvrm_xnu_ioctl(g_fd, NV_ESC_CARD_INFO, ci, sizeof(ci)) || !ci[0].valid) {
        fprintf(stderr, "[video] CARD_INFO failed or no NVIDIA GPU\n");
        rc = 1;
        goto out;
    }
    printf("[video] PCI %04x:%04x gpu_id 0x%x\n", ci[0].pci_info.vendor_id,
           ci[0].pci_info.device_id, ci[0].gpu_id);
    if (ci[0].pci_info.vendor_id != 0x10de || ci[0].pci_info.device_id != 0x1401) {
        fprintf(stderr, "[video] expected GTX 960 10de:1401; refusing to continue on another GPU\n");
        rc = 2;
        goto out;
    }

    {
        NvHandle hc = 0;
        NvU32 st = api_alloc(0, &hc, 0x41, NULL);
        if (st || !hc) {
            fprintf(stderr, "[video] root client allocation failed: 0x%08x\n", st);
            rc = 1;
            goto out;
        }
        g_client = hc;
    }

    {
        struct { NvU32 gpuId, gpuFlags, devInst, subInst, sli, board, gi; NvS32 numa; } ii = {
            .gpuId = ci[0].gpu_id
        };
        NvU32 st = api_ctrl(g_client, 0x205, &ii, sizeof(ii));
        if (st) {
            fprintf(stderr, "[video] GPU_GET_ID_INFO_V2 failed: 0x%08x\n", st);
            rc = 1;
            goto cleanup;
        }

        NV0080_ALLOC_PARAMETERS dp = {
            .deviceId = ii.devInst, .hClientShare = g_client,
            .vaMode = NV_DEVICE_ALLOCATION_VAMODE_MULTIPLE_VASPACES
        };
        st = api_alloc(g_client, &g_device, 0x80, &dp);
        if (st || !g_device) {
            fprintf(stderr, "[video] device allocation failed: 0x%08x\n", st);
            rc = 1;
            goto cleanup;
        }
    }

    {
        struct { NvU32 count; NvU32 classes[200]; } cl;
        memset(&cl, 0, sizeof(cl));
        NvU32 st = api_ctrl(g_device, 0x800292, &cl, sizeof(cl));
        if (st) {
            fprintf(stderr, "[video] CLASSLIST_V2 failed: 0x%08x\n", st);
            rc = 1;
            goto cleanup;
        }
        int has_dec = 0, has_enc = 0;
        for (NvU32 i = 0; i < cl.count && i < 200; i++) {
            has_dec |= cl.classes[i] == NVB6B0_VIDEO_DECODER;
            has_enc |= cl.classes[i] == NVD0B7_VIDEO_ENCODER;
        }
        printf("[video] CLASSLIST_V2: %u classes; NVDEC 0x%04x %s; NVENC 0x%04x %s\n",
               cl.count, NVB6B0_VIDEO_DECODER, has_dec ? "present" : "ABSENT",
               NVD0B7_VIDEO_ENCODER, has_enc ? "present" : "ABSENT");
        if (!has_dec || !has_enc) rc = 1;
    }

cleanup:
    if (g_device) {
        NvU32 st = api_free(g_client, g_device);
        printf("[video] FREE device: status 0x%08x\n", st);
        if (st) rc = 1;
        g_device = 0;
    }
    if (g_client) {
        NVOS00_PARAMETERS f = { .hRoot = g_client, .hObjectOld = g_client };
        if (nvrm_xnu_ioctl(g_fd, NV_ESC_RM_FREE, &f, sizeof(f)) || f.status) {
            fprintf(stderr, "[video] FREE root client failed: 0x%08x\n", f.status);
            rc = 1;
        } else {
            puts("[video] FREE root client: ok");
        }
        g_client = 0;
    }
out:
    nvrm_xnu_close(g_fd);
    puts(rc ? "[video] probe failed" : "[video] read-only probe complete");
    return rc;
}
