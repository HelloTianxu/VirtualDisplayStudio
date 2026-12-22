# Third-Party Notices & Attributions

VirtualDisplay Studio is licensed under the **MIT + NO CLAUDE License (MITNC-1.0)** (see [LICENSE](LICENSE)).

Design patterns and mathematical algorithms referenced during development include:

1. **Crisp** (https://github.com/didriksg/Crisp) — MIT License
   - ColorSync RGB monitor (`mntr`/`spac`) profile safety filtering
   - Display LUT gamma formula & Tanner Helland Kelvin color-temperature math
   - CGS hidden display mode enumeration and atomic origin-normalized arrangement pattern

2. **force-hidpi** (https://github.com/sammcj/force-hidpi) — MIT License
   - SkyLight dynamic symbol lookup for bit-depth / HDR diagnostics (`SLDisplayBitsPerSample`, `SLDisplayBitsPerPixel`, `SLSDisplayIsHDRModeEnabled`)
   - CIE 1931 xy color primaries & PQ ST 2084 16-bit transfer function / EOTF compensation LUT concept

3. **Chromium `virtual_display_util_mac`** — BSD-3-Clause License
   - CoreGraphics `CGVirtualDisplayDescriptor` property conventions

No third-party source files are vendored verbatim; all upstream projects retain their respective original licenses and copyrights.
