// Tier-1 limb firmware (spec: docs/spec/limb-transports.md §2).
// Two modes: wifi (WebServer GET=status / POST=command JSON) when WIFI_SSID is
// set; serial line-JSON mode when empty (one JSON line in, one out).
// Requires the ArduinoJson library. ALLOWED_PINS is the device-side trust
// boundary: a pin not on this list is never driven, whatever the command says.

#include <WiFi.h>
#include <WebServer.h>
#include <ArduinoJson.h>

const char* WIFI_SSID = "";  // empty -> serial mode
const char* WIFI_PASS = "";

const uint8_t ALLOWED_PINS[] = {2, 4, 5};  // pins this limb may drive

String gpioState(uint8_t pin) {
  return digitalRead(pin) == HIGH ? "high" : "low";
}

String statusJson() {
  String out = "{\"gpio\":{";
  bool first = true;
  for (uint8_t pin : ALLOWED_PINS) {
    if (!first) out += ",";
    first = false;
    out += "\"" + String(pin) + "\":\"" + gpioState(pin) + "\"";
  }
  out += "},\"uptime_ms\":" + String(millis()) + "}";
  return out;
}

// Returns true when the command touched a pin; state is "high"/"low"/"toggle".
bool applyCommand(const JsonObject& command) {
  if (!command["pin"].is<int>() || command["state"].isNull()) return false;
  int pin = command["pin"];
  bool allowed = false;
  for (uint8_t candidate : ALLOWED_PINS) {
    if (pin == candidate) allowed = true;
  }
  if (!allowed) return false;
  String state = command["state"].as<String>();
  if (state == "toggle") {
    digitalWrite(pin, digitalRead(pin) == HIGH ? LOW : HIGH);
  } else {
    digitalWrite(pin, state == "high" ? HIGH : LOW);
  }
  return true;
}

WebServer server(80);

void handleRoot() {
  if (server.method() == HTTP_GET) {
    server.send(200, "application/json", statusJson());
    return;
  }
  if (server.method() != HTTP_POST) {
    server.send(405, "application/json", "{\"error\":\"GET or POST only\"}");
    return;
  }
  JsonDocument command;
  if (deserializeJson(command, server.arg("plain")) != ArduinoJson::Ok) {
    server.send(400, "application/json", "{\"error\":\"bad json\"}");
    return;
  }
  if (!applyCommand(command.as<JsonObject>())) {
    server.send(422, "application/json", "{\"error\":\"pin not allowed or bad command\"}");
    return;
  }
  server.send(200, "application/json", statusJson());
}

void setup() {
  Serial.begin(115200);
  for (uint8_t pin : ALLOWED_PINS) pinMode(pin, OUTPUT);
  if (!WIFI_SSID[0]) return;  // serial mode
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  while (WiFi.status() != WL_CONNECTED) delay(100);
  Serial.printf("limb ready at http://%s/\n", WiFi.localIP().toString().c_str());
  server.on("/", HTTP_ANY, handleRoot);
  server.begin();
}

void loop() {
  if (WIFI_SSID[0]) {
    server.handleClient();
    return;
  }
  // Serial mode: one JSON line in, one JSON line out.
  static String line = "";
  while (Serial.available()) {
    char c = Serial.read();
    if (c != '\n') {
      if (c != '\r') line += c;
      continue;
    }
    JsonDocument command;
    if (deserializeJson(command, line) == ArduinoJson::Ok) {
      applyCommand(command.as<JsonObject>());
    }
    Serial.println(statusJson());
    line = "";
  }
}
