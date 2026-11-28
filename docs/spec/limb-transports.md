# Limb transports — contracts and the Tier-2 plan

Status: **Tier 1 implemented (2026-11-28)** — the read/write seam, HTTP and
serial transports, the `body_read`/`body_write` agent tools, and the bench
firmware. **Tier 2 planned** — each item below names the trigger that flips it
on; none is built speculatively.

The seam: `april/body/base.py` — `DeviceSource` with `devices()`,
`read(device_id)` and `write(device_id, command)`, all returning `Telemetry`
(the device's post-command state on write). One `Telemetry` shape serves both
directions on purpose: a write is only done when the resulting state is known.

## 1. Safety rules that hold in every tier

- **Risk is declared per device** (`low`/`medium`/`high`, validated at
  construction). `write()` on a `high`-risk device is refused by the shared
  gate in `base.py` (`actuation_denied`) with "requires explicit user
  approval". Low/medium limbs act on a bare command; the approval surface for
  high-risk limbs is a Tier-2 item (it lands with the desired-state contract,
  §3.4).
- **Actuation is auditable**: `body_write` is a builtin tool, so every
  command already rides the tool-call event stream (`emit_tool_call_start` /
  `emit_tool_call_done`). No new audit path is needed; none may be bypassed.
- **Sensing can be sensitive** (a camera, an ECG): reads are free, but a
  sensitive limb's data stays on the machine — the privacy stance is the
  point.
- **A limb can be closed to the LAN**: the bench firmware's optional
  `LIMB_TOKEN` is checked before any pin is touched (`?token=…` in the
  registered address, so the existing client needs no header plumbing), and a
  wrong or missing token is a `401`. Empty keeps a bench limb open; set it for
  anything not on a network you trust.

## 2. Tier-1 wire contracts (implemented)

**HTTP limbs** (`april/body/esp32.py`, env `APRIL_ESP32_DEVICES="id=url"`):
one URL, GET = status JSON, POST body = command JSON, response = new status
JSON. The device is stateless between requests; APRIL polls.

**Serial limbs** (`april/body/serial.py`, env
`APRIL_SERIAL_DEVICES="id=/dev/cu.usbserial-*"`): NDJSON exchange over the
tty — one JSON line in (command), one JSON line out (status). `read()` sends
`{"cmd": "status"}`. 115200 raw mode via stdlib `termios`; USB-CDC ignores
the baud anyway.

**Reference command vocabulary** (what the bench firmware speaks, and what
the agent is told to send):

```json
{"pin": 2, "state": "high"}      // also "low", "toggle" (mode -> output)
{"pin": 2, "mode": "output"}     // "input", "input_pullup", "input_pulldown"
{"pin": 2, "pwm": 0}             // 0..255, LEDC 5 kHz / 8-bit
{"cmd": "status"}                // read only; serial read() sends this
{"pins": [{...}, {...}]}         // apply in order, stop at the first refusal
```

Status shape — the legacy keys stay (`gpio` map + `uptime_ms`, which the
transport's self-checks pin); `pins` is the surface the agent reads:

```json
{"ok": true, "device": "esp32-limb", "transport": "wifi",
 "wifi": "connected", "ip": "10.0.0.7", "rssi": -58,
 "uptime_ms": 12345, "heap": 231000,
 "gpio": {"2": "high", "34": "low"},
 "pins": [{"pin": 2, "mode": "output", "level": "high", "out": true, "strap": true},
          {"pin": 32, "mode": "input_pulldown", "level": "low", "out": true,
           "adc": "adc1", "mv": 12}],
 "reserved": "1,3 uart0; 6-11 flash; 20,24 absent; adc2 unusable while wifi is up"}
```

Refusals are `422` (or `401` when a token is configured) with
`{"ok": false, "error": "..."}`, and `april/body/esp32.py` surfaces that reason
instead of the bare HTTP status — a refused command tells the agent why
(e.g. "GPIO 34-39 are input-only"), so it can correct instead of retrying
blindly.

The vocabulary is the *firmware's* contract, not APRIL's — `write()` passes
any dict through; the spec firmware pins the GPIO shape so bench tests are
reproducible.

**Bench firmware**: `firmware/esp32_limb/esp32_limb.ino` — one sketch, two
modes: wifi (WebServer GET/POST) when `WIFI_SSID` is set, serial line-JSON
mode when empty. **Wifi is station-only** (`WIFI_STA`): the limb joins the
existing network and never hosts one, so the host keeps its own uplink — the
LLM API call does not travel through the limb and a limb on the LAN cannot
displace the host's internet. The AP alternative is deliberately absent: it
only makes sense on a bench with no network at all, and then it takes the
host's wifi with it (the host needs ethernet/tether for a cloud model, or a
local model). It carries the **whole exposed GPIO surface** in one table
(23 pins: 2–5, 12–19, 21–23, 25–27, 32–36, 39) with each pin's ADC channel;
34–39 are flagged input-only and 2/5/12/15 carry their strapping caveat.
GPIO 1/3 (UART0), 6–11 (SPI flash) and the absent 20/24 are excluded, and the
status `reserved` string says so. ADC2 pins report their channel but no
reading while wifi is up (ADC2 and the radio share hardware); ADC1 reports
raw millivolts. Boot state is `input_pulldown` on drivable pins, so a limb
never drives unknown wiring on power-up, and modes are runtime state, not
persisted (durable desired state is §3.4). Two trust boundaries: the pin
table is the device-side allowlist, and an optional `LIMB_TOKEN` checked
from the query string (`http://host/?token=…` — the existing client can
carry it in the registered address, no header plumbing) refuses everything
else with `401`. WiFi connect/reconnect is non-blocking and both transports
stay live, so serial answers while the radio is still associating.

**Agent tools** (`april/tools/builtin/body.py`): `body_read` (omit
`device_id` to list limbs) and `body_write` (`device_id` + `command`). The
composition root mounts `CompositeDevices([ESP32Devices(), SerialDevices()])`
so both transports are one body.

## 3. Tier 2 — production transports (planned, trigger-gated)

Ordered by when their trigger is likely to fire.

### 3.1 UDP broadcast telemetry — the first push seam

- **Trigger:** any sensor that streams faster than we want to poll.
- **Design:** the limb blasts a JSON datagram every N seconds to a fixed
  multicast/broadcast port; APRIL runs one listener thread that pushes into
  `EventBus.emit_telemetry` (already exists, unrouted for limbs). Devices
  are discovered by their datagrams rather than registered by address.
- **APRIL-side:** a `UdpDevices` source that reports last-heard state from a
  ring buffer, plus the listener lifecycle (daemon thread started by the
  composition root). This listener lifecycle is the shared prerequisite for
  3.2 and 3.3 — build it once here.
- **Device-side:** trivial — the cheapest firmware of any transport.
- **Limits:** lossy, no ack, commands never go over UDP (send-and-pray is not
  an actuation contract).

### 3.2 WebSocket — one limb, genuinely realtime both ways

- **Trigger:** the bench limb needs sub-100 ms round trips, or continuous
  pin-state streaming.
- **Design:** the Tier-1 firmware gains a WS upgrade on the same URL with the
  same JSON vocabulary; APRIL holds one persistent client per limb, auto
  reconnect with backoff. Telemetry arrives as push frames, commands as
  send-frames on the same pipe.
- **APRIL-side:** `WebsocketDevices` source riding the 3.1 listener
  lifecycle; the read-only `read()` contract stays (it returns the latest
  pushed frame). `write()` sends on the socket and waits one frame for the
  reported state.
- **Device-side:** `WebSocketsServer` (arduinoWebSockets lib) alongside the
  existing WebServer routes.
- **Dep note:** a stdlib-only WS *client* (handshake + frame codec) is ~150
  lines; take `websockets` as a pip dep only if that proves fragile — a
  one-line justification in the commit, per house style.

### 3.3 MQTT — many limbs, retained commands

- **Trigger:** the limb count passes ~5, or appliances must recover their
  last commanded state after a wifi blip.
- **Design:** local broker (mosquitto) on the APRIL host; namespace
  `limb/<id>/status` (device publish), `limb/<id>/cmd` (APRIL publish,
  **retained** so the limb re-reads state after reconnect), QoS 1 for
  commands, QoS 0 for telemetry floods.
- **APRIL-side:** `MqttDevices` source; the broker process is a machine
  dependency, started/checked like any other service, config in `.env`.
- **Device-side:** `PubSubClient` (ESP8266/ESP32 Arduino lib).
- **Dep note:** `paho-mqtt` — justified: implementing QoS + retained
  messages by hand is a protocol stack, not a shortcut.

### 3.4 Desired-state / shadow contract — the production control plane

- **Trigger:** the first limb whose wrong command is *expensive* (anything
  beyond a single LED), or the first high-risk approval surface.
- **Design:** transport-agnostic, rides on 3.2 or 3.3. APRIL writes *intent*
  (`{"desired": {"gpio": {"2": "high"}}}`), the limb reconciles and reports
  *actual* state; the diff between the two is the audit record. A
  disconnected limb degrades to stale-intent instead of lost commands, and
  APRIL never "fires" — it moves a setpoint. The high-risk approval gate
  becomes: approval is recorded on the *desired* write, not the transport
  send.
- **APRIL-side:** `write()` semantics stay (send intent, read back actual);
  the API surface gains a desired-vs-reported diff view for the Body tab.

### 3.5 MCU-local fast loops + ESP-NOW — precision

- **Trigger:** any closed-loop control requirement (motor PID, thermal hold).
- **Design:** the fast loop lives on the MCU, always. APRIL sends setpoints
  over whatever transport exists; the limb ACKs the setpoint, not each loop
  iteration. ESP-NOW (Espressif connectionless radio) carries limb-to-limb
  coordination at sub-ms without routing through the host — the host needs
  one ESP radio node to speak it.
- **APRIL-side:** no new transport source; a `setpoint` command vocabulary in
  the firmware contract and a host-side ESP radio node (itself a limb) when
  the time comes.
- **Hard rule:** no host protocol makes wifi a hard-realtime bus. Anything
  needing guaranteed < 10 ms stays on a wire or on the MCU.

### 3.6 CAN / Modbus — the industrial domain

- **Trigger:** the first PLC, CNC, or warehouse controller.
- **Design:** USB-CAN / RS-485 adapter on the host; Modbus TCP for anything
  already on ethernet, Modbus RTU/CAN for the fieldbus floor. Sources follow
  the same seam.
- **Dep note:** `pymodbus` / `python-can`, both justified at trigger time.

### 3.7 OTA flashing — the multiplier

- **Trigger:** the second firmware revision of any deployed limb.
- **Design:** ArduinoOTA / esp_ota on the firmware; APRIL-side is a
  `scripts/` step (shell tool) that pushes a compiled binary to a limb by id.
  Flashing is risk-`high` by definition — it rewrites the limb's whole
  behaviour contract — and rides the approval gate.
- **Payoff:** this is how a deployed limb migrates Tier-1 wire to Tier-2
  (3.1–3.3) without being touched, and how a generic ESP32 becomes a new
  kind of limb.

## 4. Deliberately not doing (with triggers)

- **CoAP** — until a constrained device rejects the HTTP/WS stack.
- **BLE** — until a phone/wearable/wearable-class sensor joins; `bleak` +
  async at that point. (Deferred in CLAUDE.md already.)
- **WebRTC / gRPC** — until vision streams exist.
- **Cloud/vendor bridges (Tuya, Home Assistant, ONVIF)** — software-pillar
  integrations, not raw limbs; they arrive per-domain.
- **UDP for commands** — never; send-and-pray is not actuation.
