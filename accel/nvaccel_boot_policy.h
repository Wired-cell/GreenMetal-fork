#pragma once
#include <stdint.h>

/*
 * Boot policy for the GreenMetal NVIDIA accelerator.
 *
 * MaxwellMetal publishes a separate bridge in stage one when nvaccel is absent.
 * Keep the explicit nvaccel=1 opt-in so stage two suppresses that bridge and uses
 * NVAccel as the sole accelerator. The tested GM206 auto-arms once nvaccel=1 is set.
 * -nvacceloff and nvaccel=0 are explicit opt-outs.
 */
struct NvAccelBootPolicy {
    bool start;
    bool autoArm;
};

static inline NvAccelBootPolicy
nvaccel_boot_policy(uint16_t vendor, uint16_t device,
                    bool hasAccelArg, uint32_t accelArg, bool disabled)
{
    const bool gm206 = vendor == 0x10de && device == 0x1401;
    const bool start = !disabled && hasAccelArg && accelArg != 0;
    return { start, start && gm206 };
}
