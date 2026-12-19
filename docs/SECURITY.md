# Security notes

GreenMetal is experimental kernel and GPU-driver research code. It is not hardened for multi-user systems or general distribution.

## Current NVIDIA RM access exception

`kext/MaxwellMetal/MaxwellMetal.cpp` registers a KAUTH listener for
`com.nvidia.NVDA`. Its current callback returns `KAUTH_RESULT_ALLOW` for
action 0 without checking the caller identity. The code comment identifies
this as the `NVDA::newUserClient` authorization path, which otherwise rejects
non-root callers.

This is currently used so ordinary and sandboxed Metal applications can reach
the NVIDIA resource manager through the bridge. However, the exception is
broader than a per-application allowlist: local processes may be able to open
the NVIDIA RM user client directly. That expands the kernel/GPU attack surface.

**Until this is redesigned and reviewed, only test on a machine whose local
accounts and running applications you trust. Do not deploy this stack on a
shared or security-sensitive system.**

## Hardening work required before wider use

1. Replace the blanket KAUTH allow with an authorization design that identifies
   the requesting task and permits only the intended bridge path.
2. Verify the caller identity using a kernel-supported credential/audit-token
   mechanism; do not trust a process name or user-supplied bundle identifier.
3. Keep the RM bridge's selectors and structure sizes explicitly allowlisted,
   validate all scalar and structure arguments, and test teardown/race paths.
4. Ensure the debug backend test client remains privileged and unavailable to
   ordinary applications.
5. Add negative tests proving an unapproved process cannot obtain a raw RM
   client and that approved Metal clients still work in the App Sandbox.

No security hardening is claimed by the current CI workflow. CI compiles and
tests the user-space RM translation layer; it does not load kexts or exercise
kernel authorization on hardware.
