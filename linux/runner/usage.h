#ifndef RUNNER_USAGE_H_
#define RUNNER_USAGE_H_

#include <fstream>
#include <sstream>
#include <string>

constexpr const char* kUsageMessage =
    "Usage: gingaf [options] <APP_OR_CONFIG>\n\n"
    "Pass a single target: either an application path/URL or a JSON5 config\n"
    "(inline {...}, .json/.json5 file, URL, or data: URI). When using config,\n"
    "set \"app\" inside the JSON5 object.\n\n"
    "Options:\n"
    "  -h, --help                Show this help message\n"
    "  -a, --app <path|url|dir>  Application file, URL, or directory\n"
    "  -c, --config <json5|path> Self-contained JSON5 config, file path, or URL\n"
    "      --print-config        Print resolved GingaConfig JSON and exit\n\n"
    "Compile-time --dart-define keys (mutually exclusive):\n"
    "  GINGA_CONFIG              Self-contained JSON5 config, file path, or URL\n"
    "  GINGA_APP                 Application file, URL, or directory\n\n"
    "Examples:\n"
    "  gingaf examples/video.ncl\n"
    "  gingaf examples/multiuser_profile/ginga_config.json\n"
    "  gingaf '{mode:\"ccwsOnly\",port:44642,ssdpPort:1900,testbedMqtt:true}'\n"
    "  gingaf '{playground:true,app:\"examples/video.ncl\"}'\n";

inline bool containsHeadlessMode(const std::string& text) {
  return text.find("ccwsOnly") != std::string::npos ||
         text.find("discoveryOnly") != std::string::npos;
}

inline bool isHeadlessConfigToken(const std::string& raw) {
  if (raw.empty()) return false;
  if (containsHeadlessMode(raw)) return true;
  if (raw.size() >= 5) {
    const bool isJson =
        (raw.size() >= 5 && raw.compare(raw.size() - 5, 5, ".json") == 0) ||
        (raw.size() >= 6 && raw.compare(raw.size() - 6, 6, ".json5") == 0);
    if (isJson) {
      std::ifstream file(raw);
      if (file.is_open()) {
        std::ostringstream buf;
        buf << file.rdbuf();
        return containsHeadlessMode(buf.str());
      }
    }
  }
  return false;
}

#endif
