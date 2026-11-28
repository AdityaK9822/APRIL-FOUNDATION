// Tier-1 limb firmware — full GPIO surface (spec: docs/spec/limb-transports.md §2).
// Two modes: wifi (WebServer: GET / = status, POST / = command JSON) when
// WIFI_SSID is set; serial NDJSON when empty (one JSON line in, one out).
// Wifi is STATION ONLY: the limb joins your network like a printer and never
// hosts one, so the host keeps its own route to the internet (the LLM API does
// not travel through the limb). An AP would take the host's wifi away; it is
// not built — the trigger would be a bench with no network at all, and then the
// host needs a second uplink (ethernet/tether) or a local model.
// The PINS table below is the device-side trust boundary: a pin not listed is
// never driven, whatever the command says. Requires ArduinoJson 7.
//
// Command vocabulary (one object, or {"pins":[...]} to apply several in order —
// a failure stops the batch and names the cause, earlier pins stay applied):
//   {"pin":2,"state":"high"|"low"|"toggle"}       drive (sets mode output)
//   {"pin":2,"mode":"output"|"input"|"input_pullup"|"input_pulldown"}
//   {"pin":2,"pwm":0..255}                        LEDC 5 kHz / 8-bit
//   {"cmd":"status"}                              read only (serial read uses it)
// Status carries "gpio":{pin:high|low} (legacy) plus "pins":[{pin,mode,level,
// out,adc,mv,pwm,strap}] and "reserved", so the caller learns the whole surface
// in one read. Modes are runtime state, not persisted — durable desired state is
// Tier-2 §3.4, trigger: a limb whose wrong command is expensive.

#include <WiFi.h>
#include <WebServer.h>
#include <ArduinoJson.h>

const char* WIFI_SSID = "iPhone 17";              // empty -> serial mode
const char* WIFI_PASS = "1234567890";
const char* LIMB_TOKEN = "";             // empty -> open LAN access; else ?token=…
const char* LIMB_ID = "esp32-limb";

const uint32_t PWM_FREQ = 5000;
const uint8_t PWM_BITS = 8;

// adc: 0 = none, 1 = ADC1 (readable on wifi), 2 = ADC2 (dead while wifi is up).
struct PinSpec {
  uint8_t pin;
  uint8_t adc;
};
const PinSpec PINS[] = {
  {2, 2},   {4, 2},   {5, 0},   {12, 2},  {13, 2},  {14, 2},
  {15, 2},  {16, 0},  {17, 0},  {18, 0},  {19, 0},  {21, 0},
  {22, 0},  {23, 0},  {25, 2},  {26, 2},  {27, 2},  {32, 1},
  {33, 1},  {34, 1},  {35, 1},  {36, 1},  {39, 1},
};
const uint8_t PIN_COUNT = sizeof(PINS) / sizeof(PINS[0]);

uint8_t modes[PIN_COUNT];
bool pwmOn[PIN_COUNT];
uint8_t pwmDuty[PIN_COUNT];

int pinIndex(int pin) {
  for (uint8_t i = 0; i < PIN_COUNT; i++) {
    if (PINS[i].pin == pin) return i;
  }
  return -1;
}

bool canDrive(uint8_t pin) { return pin < 34; }  // 34-39 are input-only

// Core 3 attaches LEDC by pin; core 2 needs an explicit channel (table index).
#if ESP_ARDUINO_VERSION_MAJOR >= 3
bool pwmAttach(uint8_t pin) { return ledcAttach(pin, PWM_FREQ, PWM_BITS); }
void pwmSet(uint8_t pin, uint8_t duty) { ledcWrite(pin, duty); }
void pwmFree(uint8_t pin) { ledcDetach(pin); }
#else
bool pwmAttach(uint8_t pin) {
  ledcSetup(pinIndex(pin), PWM_FREQ, PWM_BITS);
  ledcAttachPin(pin, pinIndex(pin));
  return true;
}
void pwmSet(uint8_t pin, uint8_t duty) { ledcWrite(pinIndex(pin), duty); }
void pwmFree(uint8_t pin) { ledcDetachPin(pin); }
#endif

const char* modeName(uint8_t mode) {
  if (mode == OUTPUT) return "output";
  if (mode == INPUT_PULLUP) return "input_pullup";
  if (mode == INPUT_PULLDOWN) return "input_pulldown";
  return "input";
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

const char* applyCommand(JsonObject command) {
  if (!command["cmd"].isNull()) {
    String cmd = command["cmd"].as<String>();
    return (cmd == "status" || cmd == "ping") ? nullptr : "unknown cmd (status)";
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
  bool wifi = WIFI_SSID[0] != '\0';
  bool linked = wifi && WiFi.status() == WL_CONNECTED;

  JsonDocument doc;
  doc["ok"] = true;
  doc["device"] = LIMB_ID;
  doc["transport"] = wifi ? "wifi" : "serial";
  if (wifi) {
    doc["wifi"] = linked ? "connected" : "connecting";
    if (linked) {
      doc["ip"] = WiFi.localIP().toString();
      doc["rssi"] = WiFi.RSSI();
    }
  }
  doc["uptime_ms"] = millis();
  doc["heap"] = ESP.getFreeHeap();

  JsonObject gpio = doc["gpio"].to<JsonObject>();
  JsonArray pins = doc["pins"].to<JsonArray>();
  for (uint8_t i = 0; i < PIN_COUNT; i++) {
    uint8_t pin = PINS[i].pin;
    const char* level = digitalRead(pin) == HIGH ? "high" : "low";
    gpio[String(pin)] = level;

    JsonObject entry = pins.add<JsonObject>();
    entry["pin"] = pin;
    entry["mode"] = modeName(modes[i]);
    entry["level"] = level;
    entry["out"] = canDrive(pin);
    if (pin == 2 || pin == 5 || pin == 12 || pin == 15) entry["strap"] = true;
    if (pwmOn[i]) entry["pwm"] = pwmDuty[i];
    if (PINS[i].adc) {
      entry["adc"] = PINS[i].adc == 1 ? "adc1" : "adc2";
      if (PINS[i].adc == 1 || !linked) entry["mv"] = analogReadMilliVolts(pin);
    }
  }
  doc["reserved"] = "1,3 uart0; 6-11 flash; 20,24 absent; adc2 unusable while wifi is up";
  String out;
  serializeJson(doc, out);
  return out;
}

WebServer server(80);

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

void handleRoot() {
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
  server.send(200, "application/json", statusJson());
}

void wifiTick() {
  static bool wasLinked = false;
  static unsigned long lastAttempt = 0;
  bool linked = WiFi.status() == WL_CONNECTED;
  if (linked != wasLinked) {
    wasLinked = linked;
    if (linked) {
      Serial.printf("limb %s up at http://%s/ (station, %u pins) - keep your own wifi\n",
                    LIMB_ID, WiFi.localIP().toString().c_str(), PIN_COUNT);
    } else {
      Serial.println("limb wifi down, retrying");
    }
  }
  if (linked || millis() - lastAttempt < 10000) return;
  lastAttempt = millis();
  WiFi.begin(WIFI_SSID, WIFI_PASS);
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
    } else {
      Serial.println(statusJson());
    }
    line = "";
  }
}

void setup() {
  Serial.begin(115200);
  for (uint8_t i = 0; i < PIN_COUNT; i++) {
    modes[i] = canDrive(PINS[i].pin) ? INPUT_PULLDOWN : INPUT;
    pwmOn[i] = false;
    pinMode(PINS[i].pin, modes[i]);
  }
  if (!WIFI_SSID[0]) {
    Serial.println("limb: serial mode (no WIFI_SSID) - hosts no network");
    return;
  }
  WiFi.mode(WIFI_STA);  // joins your wifi; no softAP, so the host's uplink is untouched
  Serial.printf("limb: joining wifi '%s' as a station (no AP)\n", WIFI_SSID);
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  server.on("/", HTTP_ANY, handleRoot);
  server.begin();
}

void loop() {
  if (WIFI_SSID[0]) {
    wifiTick();
    server.handleClient();
  }
  serialTick();  // USB stays live in both modes, so the limb is reachable over serial during wifi setup
}
