# Montss

Lightweight native macOS menu bar monitor (CPU/RAM, memory pressure warning). SwiftPM, AppKit, no dependencies, macOS 14+.

- `MontssCore`: pure logic + samplers (no AppKit). `Montss`: AppKit app.
- Build: `swift build` · Test: `swift test` · Lint: `swift format lint -r Sources Tests` (fix with `swift format -i -r Sources Tests`)
- Run: `./scripts/build-app.sh && open build/Montss.app` (quit with `pkill -x Montss`)

Gotchas:
- Not sandboxed on purpose (needs process info / kill in later phases); ad-hoc signed.
- Never shell out (`ps`, `top`, `vm_stat`, `sysctl`) for sampling: use Mach/sysctl APIs. Idle budget is < 1 % CPU, < 30 MB RSS.
- Sampler failures surface as `nil` fields (UI shows `?`), never silent zeros.
