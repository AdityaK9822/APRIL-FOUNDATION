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
`{"cmd": "status"}`. 115200 raw mode via stdlib `termios`, applied through the
raw `ispeed`/`ospeed` struct indices (macOS has no `termios.ISPEED` constant);
a CP210x needs that, USB-CDC ignores it. Only lines that start with `{` are
taken as the reply, so firmware log lines can never become a status, and a
`{"ok":false,"error":…}` line is a failed `Telemetry` carrying that reason —
the same contract as an HTTP limb's `422`. The tty stays open for the process
lifetime: opening an auto-reset devkit reboots it, so reopening per call would
wipe every pin mode between polls. The reply budget is 4 s so a blocking
`{"cmd":"scan"}` fits; a dead port drops the fd and the next call reopens it.

**Reference command vocabulary** (what the bench firmware speaks, and what
the agent is told to send):

```json
{"pin": 2, "state": "high"}      // also "low", "toggle" (mode -> output)
{"pin": 2, "mode": "output"}     // "input", "input_pullup", "input_pulldown"
{"pin": 2, "pwm": 0}             // 0..255, LEDC 5 kHz / 8-bit
{"cmd": "status"}                // read only; serial read() sends this
{"cmd": "scan"}                  // what the limb's own radio sees
{"cmd": "wifi", "ssid": "…", "pass": "…"}  // save to NVS, reboot into http
{"cmd": "serial"}                // USB only, radio off
{"cmd": "forget"}                // clear NVS, reboot into the config AP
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

**Env registration**: `APRIL_ESP32_DEVICES` / `APRIL_SERIAL_DEVICES` are
deployment config, read at startup.

**App registration** (`april/body/limbs.py`): a file-backed registry at
`.ade/limbs.json` (`APRIL_LIMB_REGISTRY`, `APRIL_ADE_ROOT` honored) with CRUD
through `/api/body`. It is itself a `DeviceSource` mounted in the composition
root beside the env sources, so a limb added at runtime is visible to
`body_read`/`body_write` on the next call — no restart. Records carry
`name`, `transport` (`http`/`serial`), `address`, `risk`; the id is the slug of
the name, and `POST` refuses an id already present anywhere in the body
(`409`), so a registry row can never shadow an env one. Deleting an env limb is
refused with `409` — env is config, and config is edited where it lives. The
one dispatch rule is address-shaped: `http(s)://` is an HTTP limb, anything
else is serial (`limbs.source_for`).

**Serial discovery**: `GET /api/body` also returns `ports`, the candidate USB
ttys from `limbs.serial_ports()` — `cu.usbmodem*` (native CDC), `cu.usbserial*`
/ `cu.wchusbserial*` / `cu.SLAB*` (CP210x, CH340), `ttyUSB*`/`ttyACM*` on
Linux. It is a glob, not a probe: opening a port to identify a board would
steal it from whatever holds it. The Body tab renders the list as pickable
chips and fills the address field on switching to Serial; typing a path by
hand stays available for a driver outside those patterns. A serial limb works
over USB while the firmware is in wifi mode too — the sketch keeps both
transports live.

**Bench firmware**: `firmware/esp32_limb/esp32_limb.ino` — one sketch, three
runtime states, chosen once and stored in NVS:

- **config** — nothing configured yet: the limb hosts its own WPA2 AP
  `esp32-limb-XXXX` and a dashboard at `http://192.168.4.1/` (DNS-spoofed
  captive portal) where a phone picks **Serial** or **WiFi (HTTP)** and enters
  the network. This is the only state that hosts a network.
- **serial** — USB NDJSON only, radio off.
- **http** — station mode (`WIFI_STA`): the limb joins the network and serves
  GET/POST on `/`. USB stays live in every state.

The AP is **configuration-only**, so runtime never depends on it and the host
keeps its own uplink (the LLM API call does not travel through the limb). If a
configured network cannot be joined, the AP reopens after 25 s so a wrong
password or a hidden SSID is fixed from a phone instead of a reflash. The
dashboard's `/api/state`, `/api/scan` and `/api/mode` are served only while the
AP is up (`403` otherwise); on the runtime LAN the surface stays `/` +
`LIMB_TOKEN`.

The GPIO table is **per chip**: the classic ESP32 keeps the 23-pin surface
(2–5, 12–19, 21–23, 25–27, 32–36, 39), while ESP32-S3/S2 exclude GPIO 26–37 —
SPI flash plus the in-package octal PSRAM on 33–37 — and the C3 has its own
smaller table. Reconfiguring 32–36 on an S3, as one classic table does, resets
the board in a boot loop with no telemetry at all; that is why the table is
split. 34–39 are input-only on the classic part, 2/5/12/15 carry their strapping
caveat, and the `reserved` string is target-specific. ADC2 pins report their
channel but no reading while wifi is up (ADC and radio share hardware); ADC1
reports millivolts, and only for pins that are not driven — an ADC read retunes
the pad, which would drop an output or PWM.

Credentials live in **NVS**, set without a recompile — the dashboard page, or
over USB: `{"cmd":"wifi","ssid":"…","pass":"…"}` saves and reboots into http,
`{"cmd":"serial"}` drops to USB-only, `{"cmd":"forget"}` clears everything and
reboots into the config AP. There are no compile-time credentials. The limb takes
`esp32-limb` as its DHCP hostname and answers on `esp32-limb.local` (mDNS),
printing the IP at boot. The radio is **2.4 GHz / WPA2 only**: an iPhone hotspot
needs *Maximize Compatibility*, and a hotspot that advertises itself hidden
cannot be found by name. `{"cmd":"scan"}` lists what the limb's own radio sees
(SSID/RSSI/channel) — the honest answer to "why is it not on the network" — and
every rejected association prints the ESP-IDF reason (15 handshake timeout,
201 no AP found). Auto-reconnect is off on purpose: core 3.3 defaults it on and
retries synchronously inside the disconnect event (`disconnect(); connect();`),
which spins forever on a rejected AP and starves the loop; the sketch retries
`begin()` every 15 s instead.

Boot state is `input_pulldown` on drivable pins, so a limb never drives unknown
wiring on power-up, and modes are runtime state, not persisted (durable desired
state is §3.4). Two trust boundaries: the pin table is the device-side
allowlist, and an optional `LIMB_TOKEN` checked from the query string
(`http://host/?token=…` — the existing client can carry it in the registered
address, no header plumbing) refuses everything else with `401`. Both transports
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
