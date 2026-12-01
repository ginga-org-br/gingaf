#ifndef RUNNER_USAGE_H_
#define RUNNER_USAGE_H_

constexpr const char* kUsageMessage =
    "Usage: gingaf [options] [APP_OR_DIR] [CONFIG_FILE]\n\n"
    "Options:\n"
    "  -h, --help                         Show this help message\n"
    "  -c, --config <path|json>           Path, URL, or inline JSON config\n"
    "  -a, --app <path|dir>               Application file, URL, or folder\n"
    "  -p, --playground[=<true|false>]    Enable or disable playground mode\n"
    "      --ccws[=<true|false>]          Enable or disable CCWS server\n"
    "  -b, --breakpoints <n,n>            Comma-separated line breakpoints\n"
    "      --bounds <l,t,w,h>             Graphic plane bounds\n"
    "      --variables <json|k=v>         System/user variables (JSON or k=v)\n"
    "  -D <k=v>                           Define a single variable\n"
    "      --users <path|json>            Users JSON file, URL, or inline JSON\n"
    "      --mainAv <path>                Main AV stream URL or file path\n"
    "      --startMainAv[=<true|false>]   Start main AV automatically\n"
    "      --remoteDevices <c,c>          Comma-separated remote device classes\n\n"
    "Environment / --dart-define keys (strict camelCase or GINGA_<key>):\n"
    "  GINGA_config, GINGA_app, GINGA_playground, GINGA_ccws,\n"
    "  GINGA_breakpoints, GINGA_bounds, GINGA_variables, GINGA_users,\n"
    "  GINGA_mainAv, GINGA_startMainAv, GINGA_remoteDevices\n";

constexpr const char* kGingaLaunchEnvVars[] = {
    "GINGA_config",
    "GINGA_CONFIG",
    "GINGA_app",
    "GINGA_APP",
    "GINGA_playground",
    "GINGA_PLAYGROUND",
    "GINGA_ccws",
    "GINGA_CCWS",
    "GINGA_breakpoints",
    "GINGA_BREAKPOINTS",
    "GINGA_bounds",
    "GINGA_BOUNDS",
    "GINGA_variables",
    "GINGA_VARIABLES",
    "GINGA_users",
    "GINGA_USERS",
    "GINGA_mainAv",
    "GINGA_MAINAV",
    "GINGA_startMainAv",
    "GINGA_STARTMAINAV",
    "GINGA_remoteDevices",
    "GINGA_REMOTEDEVICES",
    "FLUTTER_ENGINE_SWITCHES",
};

#endif
