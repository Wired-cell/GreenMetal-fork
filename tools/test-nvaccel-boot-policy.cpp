#include <assert.h>
#include <stdint.h>
#include "../accel/nvaccel_boot_policy.h"

int main(void)
{
    NvAccelBootPolicy p;

    p = nvaccel_boot_policy(0x10de, 0x1401, false, 0, false);
    assert(!p.start && !p.autoArm);                       // no arg keeps stage-one bridge mode

    p = nvaccel_boot_policy(0x10de, 0x1401, true, 1, false);
    assert(p.start && p.autoArm);                         // EFI nvaccel=1: GM206 auto-arms without nvaccelarm

    p = nvaccel_boot_policy(0x10de, 0x1401, true, 0, false);
    assert(!p.start && !p.autoArm);                       // nvaccel=0 opts out

    p = nvaccel_boot_policy(0x10de, 0x1401, true, 1, true);
    assert(!p.start && !p.autoArm);                       // -nvacceloff wins

    p = nvaccel_boot_policy(0x10de, 0x1c03, false, 0, false);
    assert(!p.start && !p.autoArm);                       // other NVIDIA: old opt-in

    p = nvaccel_boot_policy(0x10de, 0x1c03, true, 1, false);
    assert(p.start && !p.autoArm);                        // explicit opt-in on other NVIDIA

    p = nvaccel_boot_policy(0x1002, 0x67df, false, 0, false);
    assert(!p.start && !p.autoArm);                       // AMD: never claimed by this kext

    return 0;
}
