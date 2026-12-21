# Contributing to Mac Mouse & Keyboard Center

Thanks for helping expand native macOS mouse & keyboard support!

## Ways to Contribute

### 1. Zero-Code Declarative JSON v2 Plugin (`~/.config/mac-mouse-center/protocols.json`)
If your wireless mouse or keyboard exposes a vendor HID channel (`UsagePage >= 0xFF00`), you can test read-only battery queries immediately without recompiling:

1. Inspect your device's exact `VID:PID`, `UsagePage`, and Report IDs:
   ```bash
   mac-mouse-center -v
   ```
2. Copy [`examples/protocols.example.json`](examples/protocols.example.json) to `~/.config/mac-mouse-center/protocols.json`, configure `checksumType` (`sum16_le`, `sum8`, `xor8`, `compx_0x55`, `aula_neg_sum8`) and `percentEncoding` (`u8`, `u8_mask`, `u16_le_tenths`, `u16_be_tenths`, `mv_u16_le`, `mv_u16_be`), and validate:
   ```bash
   mac-mouse-center validate-protocols ~/.config/mac-mouse-center/protocols.json
   ```

### 2. Add a Native Modular Brand Driver (`PeripheralDriver`)
1. Add pure packet builders & parsers in `Sources/MacMouseCore/Protocols/` (no IOKit imports so everything stays cleanly testable).
2. Implement `PeripheralDriver` in `Sources/MacMouseSystem/Drivers/` using `HidDeviceTransport`.
3. Register the driver in `DriverRegistry.builtInDrivers()` inside `Sources/MacMouseSystem/DriverRegistry.swift`.
4. Add unit tests AND a `MockHidTransport` integration test in `Tests/main.swift` and `Tests/MacMouseTests/MacMouseTests.swift`.
5. Run full local verification:
   ```bash
   ./build.sh
   swift test
   ```

## Safety & Quality Rules
- **Zero third-party dependencies**: pure Swift + Apple system frameworks only.
- **Zero compiler warnings**: keep both `arm64` and `x86_64` builds warning-free.
- **Never guess unsafe write packets**: default scanning must remain strictly read-only; never expose DFU, firmware flashing, unpair, or factory-reset commands.
- **Read-back verification**: every hardware write command must verify the updated value via read-back.
- **Privacy**: never commit personal paths, serial numbers, or credentials.
