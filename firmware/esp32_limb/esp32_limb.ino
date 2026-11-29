// Tier-1 limb firmware — full GPIO surface (spec: docs/spec/limb-transports.md §2).
// Three runtime states, chosen once and stored in NVS:
//   config — nothing configured yet: the limb hosts its own AP `esp32-limb-XXXX`
//            (WPA2) and serves a dashboard at http://192.168.4.1/ where a phone
//            picks Serial or WiFi. This is the only state that hosts a network.
//   serial — USB NDJSON only, radio off.
//   http   — the limb joins your network as a station (GET / = status, POST / =
//            command JSON) and keeps answering on USB.
// The AP is configuration-only: runtime never depends on it, so the host keeps
// its own uplink (the LLM API does not travel through the limb). If a configured
// network cannot be joined, the AP reopens after 25 s so a bad password or a
// hidden SSID can be fixed from a phone instead of a reflash.
// The PINS table below is the device-side trust boundary: a pin not listed is
// never driven, whatever the command says. Requires ArduinoJson 7.
//
// Pin tables are per chip. On ESP32-S3/S2 GPIO 26-37 are the SPI flash/PSRAM
// lines (an S3R8's octal PSRAM sits on 33-37) and are never touched; the classic
// ESP32 keeps its 23-pin surface. Reconfiguring 32-36 on an S3 — as the old
// single table did — resets the board in a loop, so there is no telemetry at all.
//
// Provisioning, no recompile — the dashboard, or over USB:
//   {"cmd":"wifi","ssid":"MyNetwork","pass":"secret"}  -> http mode, reboots
//   {"cmd":"serial"}                                   -> USB only, reboots
//   {"cmd":"forget"}                                   -> clears config, back to the AP
// The radio is 2.4 GHz / WPA2 only (no 5 GHz, no WPA3): an iPhone hotspot needs
// Settings -> Personal Hotspot -> Maximize Compatibility.
//
// Command vocabulary (one object, or {"pins":[...]} to apply several in order —
// a failure stops the batch and names the cause, earlier pins stay applied):
//   {"pin":2,"state":"high"|"low"|"toggle"}       drive (sets mode output)
//   {"pin":2,"mode":"output"|"input"|"input_pullup"|"input_pulldown"}
//   {"pin":2,"pwm":0..255}                        LEDC 5 kHz / 8-bit
//   {"cmd":"status"}                              read only (serial read uses it)
//   {"cmd":"scan"}                                visible 2.4 GHz networks
//   {"cmd":"wifi"|"serial"|"forget"|"reboot"}     mode / provisioning / restart
// Status carries "gpio":{pin:high|low} (legacy) plus "pins":[{pin,mode,level,
// out,adc,mv,pwm,strap}] and "reserved", so the caller learns the whole surface
// in one read. Modes are runtime state, not persisted — durable desired state is
// Tier-2 §3.4, trigger: a limb whose wrong command is expensive.

#include <WiFi.h>
#include <WebServer.h>
#include <DNSServer.h>
#include <ESPmDNS.h>
#include <Preferences.h>
#include <ArduinoJson.h>

const char* LIMB_ID = "esp32-limb";       // mDNS host: esp32-limb.local
const char* LIMB_TOKEN = "";              // empty -> open LAN access; else ?token=…
const char* AP_SSID = "esp32-limb";       // config AP becomes esp32-limb-XXXX
const char* AP_PASS = "aprillimb";        // WPA2 for the config AP; empty -> open

const uint32_t PWM_FREQ = 5000;
const uint8_t PWM_BITS = 8;

// adc: 0 = none, 1 = ADC1 (readable on wifi), 2 = ADC2 (dead while wifi is up).
struct PinSpec {
  uint8_t pin;
  uint8_t adc;
};

#if defined(CONFIG_IDF_TARGET_ESP32S3) || defined(CONFIG_IDF_TARGET_ESP32S2)
// GPIO 26-32 flash, 33-37 octal PSRAM (S3R8), 19/20 native USB, 43/44 UART0.
const PinSpec PINS[] = {
  {1, 1},  {2, 1},  {4, 1},  {5, 1},  {6, 1},  {7, 1},  {8, 1},  {9, 1},
  {10, 1}, {11, 2}, {12, 2}, {13, 2}, {14, 2}, {15, 2}, {16, 2}, {17, 2},
  {18, 2}, {21, 0}, {38, 0}, {39, 0}, {40, 0}, {41, 0}, {42, 0}, {47, 0},
  {48, 0},
};
const char* RESERVED = "0,3,45,46 strapping; 19,20 usb; 26-37 flash/psram; 43,44 uart0; adc2 unusable while wifi is up";
#elif defined(CONFIG_IDF_TARGET_ESP32C3)
// DevKitM-1 surface; 18/19 are native USB.
const PinSpec PINS[] = {
  {2, 1}, {3, 1}, {4, 1}, {5, 2}, {6, 0}, {7, 0},
  {8, 0}, {9, 0}, {10, 0}, {20, 0}, {21, 0},
};
const char* RESERVED = "0 strapping; 18,19 usb; adc2 unusable while wifi is up";
#else
// Classic ESP32: 23 pins, 34-39 input-only.
const PinSpec PINS[] = {
  {2, 2},   {4, 2},   {5, 0},   {12, 2},  {13, 2},  {14, 2},
  {15, 2},  {16, 0},  {17, 0},  {18, 0},  {19, 0},  {21, 0},
  {22, 0},  {23, 0},  {25, 2},  {26, 2},  {27, 2},  {32, 1},
  {33, 1},  {34, 1},  {35, 1},  {36, 1},  {39, 1},
};
const char* RESERVED = "1,3 uart0; 6-11 flash; 20,24 absent; 34-39 input-only; adc2 unusable while wifi is up";
#endif
const uint8_t PIN_COUNT = sizeof(PINS) / sizeof(PINS[0]);

uint8_t modes[PIN_COUNT];
bool pwmOn[PIN_COUNT];
uint8_t pwmDuty[PIN_COUNT];

Preferences prefs;
String runMode;         // "http" | "serial" | "" (empty -> config AP)
String ssid, pass;      // the network to join in http mode
String apSsid;          // unique config AP name: esp32-limb-XXXX
bool portalUp = false;
bool radioUp = false;   // ADC2 loses its pins while the radio is running, linked or not
String replyOverride;   // a command that answers with more than its status
uint32_t rebootAt = 0;  // non-zero -> restart once the reply has been sent

DNSServer dns;

int pinIndex(int pin) {
  for (uint8_t i = 0; i < PIN_COUNT; i++) {
    if (PINS[i].pin == pin) return i;
  }
  return -1;
}

#if defined(CONFIG_IDF_TARGET_ESP32)
bool canDrive(uint8_t pin) { return pin < 34; }  // 34-39 are input-only
#else
bool canDrive(uint8_t) { return true; }          // every pin in these tables drives
#endif

bool isStrap(uint8_t pin) {
  return pin == 0 || pin == 2 || pin == 3 || pin == 5 ||
         pin == 12 || pin == 15 || pin == 45 || pin == 46;
}

// Core 3 attaches LEDC by pin; core 2 needs an explicit channel (table index).
#if ESP_ARDUINO_VERSION_MAJOR >= 3
bool pwmAttach(uint8_t pin) { return ledcAttach(pin, PWM_FREQ, PWM_BITS); }
void pwmSet(uint8_t pin, uint8_t duty) { ledcWrite(pin, duty); }
void pwmFree(uint8_t pin) { ledcDetach(pin); }
#else
bool pwmAttach(uint8_t pin) {
  ledcSetup(pinIndex(pin) % 16, PWM_FREQ, PWM_BITS);
  ledcAttachPin(pin, pinIndex(pin) % 16);
  return true;
}
void pwmSet(uint8_t pin, uint8_t duty) { ledcWrite(pinIndex(pin) % 16, duty); }
void pwmFree(uint8_t pin) { ledcDetachPin(pin); }
#endif

const char* modeName(uint8_t mode) {
  if (mode == OUTPUT) return "output";
  if (mode == INPUT_PULLUP) return "input_pullup";
  if (mode == INPUT_PULLDOWN) return "input_pulldown";
  return "input";
}

const char* wifiStateName() {
  switch (WiFi.status()) {
    case WL_CONNECTED: return "connected";
    case WL_NO_SSID_AVAIL: return "ssid_not_found";
    case WL_CONNECT_FAILED: return "auth_failed";
    case WL_CONNECTION_LOST: return "connection_lost";
    case WL_DISCONNECTED: return "disconnected";
    case WL_SCAN_COMPLETED: return "scan_done";
    case WL_IDLE_STATUS: return "idle";
    default: return "unknown";
  }
}

// The two failures that are almost always the network, not this code.
const char* wifiHint() {
  switch (WiFi.status()) {
    case WL_NO_SSID_AVAIL:
      return " — 2.4 GHz only; a hidden SSID must be typed by hand";
    case WL_CONNECT_FAILED:
      return " — wrong password, or 5 GHz / WPA3 (this chip has neither)";
    default:
      return "";
  }
}

void setMode(uint8_t index, uint8_t mode) {
  pwmFree(PINS[index].pin);
  pwmOn[index] = false;
  pinMode(PINS[index].pin, mode);
  modes[index] = mode;
}

// Applies one pin object. Returns nullptr on success, else a static reason.
const char* applyPin(JsonObject command) {
  int pin = command["pin"] | -1;
  int index = pinIndex(pin);
  if (index < 0) return "pin not on this limb (see status.pins)";
  if (command["mode"].isNull() && command["pwm"].isNull() && command["state"].isNull())
    return "nothing to do: send mode, pwm or state";

  if (!command["mode"].isNull()) {
    String mode = command["mode"].as<String>();
    mode.toLowerCase();
    uint8_t target;
    if (mode == "output") {
      if (!canDrive(pin)) return "GPIO 34-39 are input-only";
      target = OUTPUT;
    } else if (mode == "input") {
      target = INPUT;
    } else if (mode == "input_pullup" || mode == "input_pulldown") {
      if (!canDrive(pin)) return "GPIO 34-39 have no internal pull resistors";
      target = mode == "input_pullup" ? INPUT_PULLUP : INPUT_PULLDOWN;
    } else {
      return "mode must be output, input, input_pullup or input_pulldown";
    }
    setMode(index, target);
  }

  if (!command["pwm"].isNull()) {
    int duty = command["pwm"] | -1;
    if (duty < 0 || duty > 255) return "pwm must be 0..255";
    if (!canDrive(pin)) return "GPIO 34-39 are input-only";
    if (!pwmOn[index]) {
      pwmFree(pin);
      pinMode(pin, OUTPUT);
      if (!pwmAttach(pin)) return "pwm unavailable on this pin";
      pwmOn[index] = true;
    }
    pwmSet(pin, duty);
    pwmDuty[index] = duty;
    modes[index] = OUTPUT;
  }

  if (!command["state"].isNull()) {
    if (!canDrive(pin)) return "GPIO 34-39 are input-only: read them, do not drive them";
    String state = command["state"].as<String>();
    state.toLowerCase();
    if (pwmOn[index] || modes[index] != OUTPUT) setMode(index, OUTPUT);
    if (state == "toggle") {
      digitalWrite(pin, digitalRead(pin) == HIGH ? LOW : HIGH);
    } else if (state == "high" || state == "on" || state == "1") {
      digitalWrite(pin, HIGH);
    } else if (state == "low" || state == "off" || state == "0") {
      digitalWrite(pin, LOW);
    } else {
      return "state must be high, low or toggle";
    }
  }
  return nullptr;
}

void saveMode(const char* next) {
  prefs.begin("limb", false);
  prefs.putString("mode", next);
  prefs.end();
}

const char* saveWifi(JsonObject command) {
  String next = command["ssid"] | "";
  next.trim();
  if (!next.length()) return "ssid must not be empty";
  String secret = command["pass"] | "";
  prefs.begin("limb", false);
  prefs.putString("mode", "http");
  prefs.putString("ssid", next);
  prefs.putString("pass", secret);
  prefs.end();
  runMode = "http";
  ssid = next;
  pass = secret;
  rebootAt = millis() + 900;  // let the full status line reach the host first
  return nullptr;
}

// No stored config -> the limb reboots into its own AP, page ready.
const char* forgetWifi() {
  prefs.begin("limb", false);
  prefs.clear();
  prefs.end();
  runMode = "";
  ssid = "";
  pass = "";
  rebootAt = millis() + 900;  // let the full status line reach the host first
  return nullptr;
}

const char* setSerialMode() {
  saveMode("serial");
  runMode = "serial";
  ssid = "";
  pass = "";
  rebootAt = millis() + 900;  // let the full status line reach the host first
  return nullptr;
}

// The limb's own view of the air: an SSID missing here is a radio/network
// problem, not a credential one.
String scanJson() {
  bool had = runMode == "http" && ssid.length() > 0;
  WiFi.disconnect(false, false);  // a scan is refused while associating
  delay(200);
  if (!portalUp) WiFi.mode(WIFI_STA);  // never drop the AP the phone is on
  radioUp = true;
  WiFi.scanDelete();
  int found = WiFi.scanNetworks(false, true, false, 100);  // blocking, ~1.3 s; hidden included
  JsonDocument doc;
  doc["ok"] = true;
  doc["count"] = found;
  JsonArray nets = doc["networks"].to<JsonArray>();
  for (int i = 0; i < found && i < 20; i++) {
    JsonObject one = nets.add<JsonObject>();
    one["ssid"] = WiFi.SSID(i);
    one["rssi"] = WiFi.RSSI(i);
    one["channel"] = WiFi.channel(i);
    one["secure"] = WiFi.encryptionType(i) != WIFI_AUTH_OPEN;
  }
  WiFi.scanDelete();
  if (had) WiFi.reconnect();
  String out;
  serializeJson(doc, out);
  return out;
}

const char* applyCommand(JsonObject command) {
  if (!command["cmd"].isNull()) {
    String cmd = command["cmd"].as<String>();
    cmd.toLowerCase();
    if (cmd == "status" || cmd == "ping") return nullptr;
    if (cmd == "scan") {
      replyOverride = scanJson();
      return nullptr;
    }
    if (cmd == "wifi") return saveWifi(command);
    if (cmd == "serial") return setSerialMode();
    if (cmd == "forget") return forgetWifi();
    if (cmd == "reboot") {
      rebootAt = millis() + 900;  // let the full status line reach the host first
      return nullptr;
    }
    return "unknown cmd (status, scan, wifi, serial, forget, reboot)";
  }
  if (!command["pins"].isNull()) {
    JsonArray batch = command["pins"].as<JsonArray>();
    for (JsonObject one : batch) {
      const char* reason = applyPin(one);
      if (reason) return reason;
    }
    return nullptr;
  }
  return applyPin(command);
}

String statusJson() {
  bool http = runMode == "http" && ssid.length() > 0;
  bool linked = http && WiFi.status() == WL_CONNECTED;

  JsonDocument doc;
  doc["ok"] = true;
  doc["device"] = LIMB_ID;
  doc["chip"] = ESP.getChipModel();
  doc["mode"] = runMode.length() ? runMode : "config";
  doc["transport"] = http ? "wifi" : "serial";

  char mac[18];
  uint64_t raw = ESP.getEfuseMac();
  snprintf(mac, sizeof(mac), "%02x:%02x:%02x:%02x:%02x:%02x",
           (uint8_t)raw, (uint8_t)(raw >> 8), (uint8_t)(raw >> 16),
           (uint8_t)(raw >> 24), (uint8_t)(raw >> 32), (uint8_t)(raw >> 40));
  doc["mac"] = mac;

  if (portalUp) {
    doc["portal"] = true;
    doc["ap"] = apSsid;
    doc["ip"] = WiFi.softAPIP().toString();
  }
  if (http) {
    doc["ssid"] = ssid;
    doc["wifi"] = rebootAt ? "rebooting" : wifiStateName();
    if (linked) {
      doc["ip"] = WiFi.localIP().toString();
      doc["host"] = String(LIMB_ID) + ".local";
      doc["rssi"] = WiFi.RSSI();
    }
  }
  doc["uptime_ms"] = millis();
  doc["heap"] = ESP.getFreeHeap();

  JsonObject gpio = doc["gpio"].to<JsonObject>();
  JsonArray pins = doc["pins"].to<JsonArray>();
  for (uint8_t i = 0; i < PIN_COUNT; i++) {
    uint8_t pin = PINS[i].pin;
    bool high = digitalRead(pin) == HIGH;
    const char* level = high ? "high" : "low";
    gpio[String(pin)] = level;

    JsonObject entry = pins.add<JsonObject>();
    entry["pin"] = pin;
    entry["mode"] = modeName(modes[i]);
    entry["level"] = level;
    entry["out"] = canDrive(pin);
    if (isStrap(pin)) entry["strap"] = true;
    if (pwmOn[i]) entry["pwm"] = pwmDuty[i];
    if (PINS[i].adc) {
      entry["adc"] = PINS[i].adc == 1 ? "adc1" : "adc2";
      // Sample inputs only: analogRead retunes the pad, so reading a pin we are
      // driving would drop its output or PWM.
      if (modes[i] != OUTPUT && !pwmOn[i] && (PINS[i].adc == 1 || !radioUp))
        entry["mv"] = analogReadMilliVolts(pin);
    }
  }
  doc["reserved"] = RESERVED;
  String out;
  serializeJson(doc, out);
  return out;
}

WebServer server(80);

// The dashboard a phone opens after joining the limb's AP. Kept in one literal:
// no filesystem, no build step. It only talks to /api/{state,scan,mode}.
const char DASHBOARD[] = R"HTML(<!doctype html>
<html lang="en"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>APRIL limb</title>
<style>
:root{color-scheme:dark}
body{margin:0;background:#101014;color:#e9e9f0;font:16px/1.5 -apple-system,system-ui,sans-serif}
main{max-width:520px;margin:0 auto;padding:26px 18px 48px}
h1{font-size:22px;font-weight:600;margin:0 0 2px}
.sub{color:#9a9aa8;font-size:13px;margin:0}
.card{background:#191920;border:1px solid #2a2a34;border-radius:14px;padding:16px;margin:16px 0}
h2{font-size:12px;text-transform:uppercase;letter-spacing:.09em;color:#9a9aa8;margin:0 0 12px}
label{display:block;font-size:13px;color:#b8b8c6;margin:12px 0 5px}
input,select,button{font:inherit;width:100%;box-sizing:border-box;border-radius:10px;border:1px solid #33333f;background:#111116;color:#eee;padding:11px 12px}
button{cursor:pointer;font-weight:600;margin-top:12px;border:0;background:#7b3fa0;color:#fff}
button.ghost{background:#22222b;border:1px solid #33333f;color:#d8d8e4}
.row{display:flex;gap:10px}.row input{flex:1}.row button{width:auto;margin-top:0}
.mode{display:flex;gap:10px}.mode button{flex:1;margin-top:0;background:#22222b;border:1px solid #33333f;color:#d8d8e4}
.mode button.on{background:#7b3fa0;border-color:#7b3fa0;color:#fff}
pre{white-space:pre-wrap;word-break:break-word;font:12px/1.6 ui-monospace,SFMono-Regular,monospace;color:#b9b9c8;margin:0}
#msg{font-size:13px;color:#b98fe8;min-height:20px}
</style></head><body><main>
<h1>APRIL limb</h1><p class="sub" id="sub">reading…</p>
<div class="card"><h2>Runtime</h2>
  <div class="mode">
    <button id="bSerial" onclick="serial()">Serial (USB)</button>
    <button id="bHttp" onclick="wifi()">WiFi (HTTP)</button>
  </div>
  <p class="sub" style="margin-top:12px">Serial: USB only, radio off. WiFi: the limb joins your network and serves the REST API.</p>
</div>
<div class="card"><h2>Network</h2>
  <label for="ssid">SSID</label>
  <div class="row">
    <input id="ssid" list="nets" placeholder="network name" autocomplete="off" autocapitalize="off" spellcheck="false">
    <button class="ghost" onclick="scan()">Scan</button>
  </div>
  <datalist id="nets"></datalist>
  <label for="pass">Password</label>
  <input id="pass" type="password" placeholder="empty for an open network">
  <button onclick="connect()">Save &amp; join</button>
</div>
<div class="card"><h2>Status</h2><pre id="state">…</pre></div>
<p id="msg"></p>
</main>
<script>
const $ = (id) => document.getElementById(id);
let mode = "";
function say(t) { $("msg").textContent = t || ""; }
async function refresh() {
  try {
    const d = await (await fetch("/api/state")).json();
    $("sub").textContent = d.chip + " · " + (d.ip || "no ip");
    $("state").textContent = JSON.stringify(d, null, 1);
    mode = d.mode;
    $("bSerial").className = mode === "serial" ? "on" : "";
    $("bHttp").className = mode === "http" ? "on" : "";
  } catch (e) { $("sub").textContent = "page lost — rejoin the limb's AP"; }
}
async function scan() {
  say("scanning…"); $("nets").innerHTML = "";
  try {
    const d = await (await fetch("/api/scan")).json();
    for (const n of d.networks) {
      const o = document.createElement("option");
      o.value = n.ssid;
      o.label = n.ssid + " (" + n.rssi + " dBm)";
      $("nets").appendChild(o);
    }
    say(d.networks.length ? "" : "nothing visible — type the name by hand");
  } catch (e) { say("scan failed"); }
}
async function post(body, ok) {
  say("saving…");
  try {
    const r = await fetch("/api/mode", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
    const d = await r.json();
    say(d.ok ? ok : "refused: " + (d.error || "?"));
  } catch (e) { say("save failed"); }
}
function serial() { post({ mode: "serial" }, "Serial saved — rebooting to USB only"); }
function wifi() { $("ssid").focus(); say("enter the network, then Save & join"); }
function connect() {
  const ssid = $("ssid").value.trim();
  if (!ssid) { say("pick or type a network name"); return; }
  post({ mode: "http", ssid: ssid, pass: $("pass").value }, "Saved — joining " + ssid);
}
refresh(); scan(); setInterval(refresh, 5000);
</script></body></html>
)HTML";

void sendDashboard() { server.send(200, "text/html", DASHBOARD); }

void sendError(int code, const char* reason) {
  JsonDocument doc;
  doc["ok"] = false;
  doc["error"] = reason;
  String out;
  serializeJson(doc, out);
  server.send(code, "application/json", out);
}

// Token rides the query string so the existing client can use it by registering
// the limb as http://host/?token=… (no header plumbing downstream).
bool authorized() {
  return !LIMB_TOKEN[0] || server.arg("token") == LIMB_TOKEN;
}

// /api/* drives provisioning and mode changes; it is answered only while the
// limb's own AP is up. On the runtime LAN the only surface is `/` + the token.
bool portalOnly() {
  if (portalUp) return true;
  sendError(403, "config API is only served on the limb's own AP");
  return false;
}

void handleRoot() {
  if (portalUp) {
    if (server.method() == HTTP_GET) {
      sendDashboard();
      return;
    }
    sendError(405, "portal is read-only; POST /api/mode");
    return;
  }
  if (!authorized()) {
    sendError(401, "token required: register the limb with ?token=…");
    return;
  }
  if (server.method() == HTTP_GET) {
    server.send(200, "application/json", statusJson());
    return;
  }
  if (server.method() != HTTP_POST) {
    sendError(405, "GET or POST only");
    return;
  }
  JsonDocument command;
  if (deserializeJson(command, server.arg("plain")) || !command.is<JsonObject>()) {
    sendError(400, "bad json: expected one object");
    return;
  }
  const char* reason = applyCommand(command.as<JsonObject>());
  if (reason) {
    sendError(422, reason);
    return;
  }
  String out = replyOverride.length() ? replyOverride : statusJson();
  replyOverride = "";
  server.send(200, "application/json", out);
}

String stateJson() {
  JsonDocument doc;
  doc["ok"] = true;
  doc["chip"] = ESP.getChipModel();
  doc["mode"] = runMode.length() ? runMode : "config";
  doc["portal"] = portalUp;
  doc["ap"] = apSsid;
  doc["ssid"] = ssid;
  doc["wifi"] = wifiStateName();
  if (portalUp) doc["ip"] = WiFi.softAPIP().toString();
  else if (WiFi.status() == WL_CONNECTED) doc["ip"] = WiFi.localIP().toString();
  doc["uptime_ms"] = millis();
  doc["heap"] = ESP.getFreeHeap();
  String out;
  serializeJson(doc, out);
  return out;
}

void handleStateApi() {
  if (!portalOnly()) return;
  server.send(200, "application/json", stateJson());
}

void handleScanApi() {
  if (!portalOnly()) return;
  server.send(200, "application/json", scanJson());
}

void handleModeApi() {
  if (!portalOnly()) return;
  if (server.method() != HTTP_POST) {
    sendError(405, "POST only");
    return;
  }
  JsonDocument body;
  if (deserializeJson(body, server.arg("plain")) || !body.is<JsonObject>()) {
    sendError(400, "bad json: expected one object");
    return;
  }
  String next = body["mode"] | "";
  next.toLowerCase();
  const char* reason = nullptr;
  if (next == "serial") {
    reason = setSerialMode();
  } else if (next == "http") {
    reason = saveWifi(body.as<JsonObject>());
  } else {
    reason = "mode must be serial or http";
  }
  if (reason) {
    sendError(422, reason);
    return;
  }
  JsonDocument doc;
  doc["ok"] = true;
  doc["mode"] = runMode;
  doc["next"] = "rebooting";
  String out;
  serializeJson(doc, out);
  server.send(200, "application/json", out);
}

void handleNotFound() {
  // Captive-portal probes (and any host the DNS spoof sent here) get the page.
  if (portalUp && server.method() == HTTP_GET) {
    sendDashboard();
    return;
  }
  sendError(404, "GET / for status, POST / with a command object");
}

void wifiBegin() {
  WiFi.persistent(false);         // creds live in our own NVS key, not the SDK's
  WiFi.setHostname(LIMB_ID);      // DHCP name: esp32-limb
  WiFi.setSleep(false);           // modem sleep makes the first request of a poll slow
  // Core 3.3 defaults auto-reconnect ON and retries synchronously from inside the
  // disconnect event (disconnect(); connect();), so a rejected AP spins forever in
  // the event handler and the station never settles. Retry from loop() instead.
  WiFi.setAutoReconnect(false);
  WiFi.begin(ssid.c_str(), pass.c_str());
}

// The reason code is the only honest answer to "why is it not on the network":
// 15 = 4-way handshake timeout (wrong password / WPA3-only), 201 = no AP found,
// 205 = connection failed. Everything else is the AP rejecting the station.
void onWifiEvent(WiFiEvent_t event, WiFiEventInfo_t info) {
  if (event == ARDUINO_EVENT_WIFI_STA_DISCONNECTED)
    Serial.printf("limb: wifi rejected, reason %u\n", info.wifi_sta_disconnected.reason);
}

// Config AP. AP+STA so the phone can be served while the limb scans/joins.
void startPortal() {
  if (portalUp) return;
  WiFi.persistent(false);
  WiFi.mode(WIFI_AP_STA);
  radioUp = true;
  char suffix[5];
  snprintf(suffix, sizeof(suffix), "%04x", (unsigned)(uint16_t)ESP.getEfuseMac());
  apSsid = String(AP_SSID) + "-" + suffix;
  bool up = AP_PASS[0] ? WiFi.softAP(apSsid.c_str(), AP_PASS) : WiFi.softAP(apSsid.c_str());
  if (!up) {
    Serial.println("limb: config AP failed to start");
    return;
  }
  dns.start(53, "*", WiFi.softAPIP());  // captive portal: any host resolves here
  portalUp = true;
  Serial.printf("limb: config AP '%s' at http://%s/ (pass %s)\n",
                apSsid.c_str(), WiFi.softAPIP().toString().c_str(),
                AP_PASS[0] ? AP_PASS : "none");
  Serial.println("limb: join it from a phone and open the page to pick Serial or WiFi");
}

void stopPortal() {
  if (!portalUp) return;
  dns.stop();
  WiFi.softAPdisconnect(true);
  portalUp = false;
  WiFi.mode(WIFI_STA);
}

void wifiTick() {
  static bool wasLinked = false;
  static String lastState;
  static uint32_t lastAttempt = 0;
  static uint32_t startedAt = millis();
  bool linked = WiFi.status() == WL_CONNECTED;

  if (linked != wasLinked) {
    wasLinked = linked;
    if (linked) {
      if (portalUp) stopPortal();
      if (!MDNS.begin(LIMB_ID)) Serial.println("limb: mdns unavailable, use the IP");
      MDNS.addService("http", "tcp", 80);
      Serial.printf("limb %s up: http://%s/ or http://%s.local/ (%u pins)\n",
                    LIMB_ID, WiFi.localIP().toString().c_str(), LIMB_ID, PIN_COUNT);
    } else {
      Serial.println("limb: wifi down, retrying");
    }
  }
  if (linked) return;

  String state = wifiStateName();
  if (state != lastState) {
    lastState = state;
    Serial.printf("limb: wifi %s on '%s'%s\n", state.c_str(), ssid.c_str(), wifiHint());
  }
  // A wrong password must be fixable from a phone, not by reflashing.
  if (!portalUp && millis() - startedAt > 25000) {
    Serial.println("limb: no network after 25 s — opening the config AP");
    startPortal();
  }
  if (millis() - lastAttempt < 15000) return;
  lastAttempt = millis();
  // disconnect() clears a stuck "connecting" state; begin() re-applies the creds.
  WiFi.disconnect(false, false);
  WiFi.begin(ssid.c_str(), pass.c_str());
}

// One JSON line in, one JSON line out.
void serialTick() {
  static String line;
  while (Serial.available()) {
    char c = Serial.read();
    if (c == '\r') continue;
    if (c != '\n') {
      if (line.length() < 1024) line += c;
      continue;
    }
    if (line.isEmpty()) continue;
    JsonDocument command;
    const char* reason = "bad json: expected one object";
    if (!deserializeJson(command, line) && command.is<JsonObject>()) {
      reason = applyCommand(command.as<JsonObject>());
    }
    if (reason) {
      Serial.printf("{\"ok\":false,\"error\":\"%s\"}\n", reason);
    } else if (replyOverride.length()) {
      Serial.println(replyOverride);
    } else {
      Serial.println(statusJson());
    }
    replyOverride = "";
    line = "";
  }
}

void loadConfig() {
  prefs.begin("limb", true);
  runMode = prefs.getString("mode", "");
  ssid = prefs.getString("ssid", "");
  pass = prefs.getString("pass", "");
  prefs.end();
  runMode.toLowerCase();
  ssid.trim();
  // A build that stored only creds (no mode) still boots into http.
  if (runMode.isEmpty() && ssid.length()) runMode = "http";
  if (runMode != "http" && runMode != "serial") runMode = "";
}

void setup() {
  Serial.begin(115200);
  delay(200);  // USB-UART needs a beat; never while(!Serial): UART builds never clear it
  loadConfig();

  for (uint8_t i = 0; i < PIN_COUNT; i++) {
    modes[i] = canDrive(PINS[i].pin) ? INPUT_PULLDOWN : INPUT;
    pwmOn[i] = false;
    pwmDuty[i] = 0;
    pinMode(PINS[i].pin, modes[i]);
  }

  Serial.printf("\nlimb %s — %s, mode %s, %u pins\n", LIMB_ID, ESP.getChipModel(),
                runMode.length() ? runMode.c_str() : "config", PIN_COUNT);

  server.on("/", HTTP_ANY, handleRoot);
  server.on("/api/state", HTTP_GET, handleStateApi);
  server.on("/api/scan", HTTP_GET, handleScanApi);
  server.on("/api/mode", HTTP_POST, handleModeApi);
  server.onNotFound(handleNotFound);

  if (runMode == "http" && ssid.length()) {
    WiFi.mode(WIFI_STA);  // joins your wifi; the AP is only up in config/fallback
    radioUp = true;
    WiFi.onEvent(onWifiEvent, ARDUINO_EVENT_WIFI_STA_DISCONNECTED);
    wifiBegin();
    server.begin();
    return;
  }
  if (runMode == "serial") {
    Serial.println("limb: serial mode, radio off — {\"cmd\":\"forget\"} returns to the config AP");
    return;
  }
  startPortal();
  server.begin();
}

void loop() {
  if (rebootAt && (int32_t)(millis() - rebootAt) >= 0) {
    Serial.flush();
    ESP.restart();
  }
  if (portalUp) dns.processNextRequest();
  if (runMode == "http" && ssid.length()) wifiTick();
  if (portalUp || (runMode == "http" && ssid.length())) server.handleClient();
  serialTick();  // USB stays live in every mode, including while the AP is up
  delay(1);
}
