#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TV30_DIR="${TV30_DIR:-$(cd "$ROOT_DIR/../TV30" 2>/dev/null && pwd || echo "$ROOT_DIR/../TV30")}"

ACTION="${1:-up}"
shift || true

if [ ! -d "$TV30_DIR" ]; then
  echo "TV30 directory not found at $TV30_DIR" >&2
  exit 1
fi

export PATH="/snap/bin:$PATH"

REAL_DOCKER="$(command -v docker || true)"
if [ -n "$REAL_DOCKER" ] && ! "$REAL_DOCKER" info >/dev/null 2>&1; then
  if getent group docker >/dev/null 2>&1; then
    sudo usermod -aG docker "${SUDO_USER:-$USER}"
  fi
  DOCKER_SHIM_DIR="$(mktemp -d)"
  trap 'rm -rf "$DOCKER_SHIM_DIR"' EXIT
  printf '#!/usr/bin/env bash\nexec sudo -E "%s" "$@"\n' "$REAL_DOCKER" > "$DOCKER_SHIM_DIR/docker"
  chmod +x "$DOCKER_SHIM_DIR/docker"
  export PATH="$DOCKER_SHIM_DIR:$PATH"
fi

GINGAF_BIN="$ROOT_DIR/build/linux/x64/release/bundle/gingaf"
CCWS_PID_FILE="/tmp/gingaf-ccws.pid"
DISCOVERY_PID_FILE="/tmp/gingaf-discovery.pid"

start_gingaf_services() {
  if [ ! -x "$GINGAF_BIN" ]; then
    make -C "$ROOT_DIR" build
  fi

  if [ -f "$CCWS_PID_FILE" ]; then
    old_pid="$(cat "$CCWS_PID_FILE" 2>/dev/null || true)"
    if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
      echo "gingaf ccwsOnly already running (PID $old_pid)"
    else
      rm -f "$CCWS_PID_FILE"
    fi
  fi
  if [ ! -f "$CCWS_PID_FILE" ]; then
    pkill -f "[g]ingaf.*ccwsOnly" 2>/dev/null || true
    nohup "$GINGAF_BIN" '{mode:"ccwsOnly",port:44642,ssdpPort:1900,testbedMqtt:true}' >/tmp/gingaf-ccws.log 2>&1 &
    echo $! > "$CCWS_PID_FILE"
    echo "Started gingaf ccwsOnly (PID $(cat "$CCWS_PID_FILE"), http://0.0.0.0:44642, SSDP ANNOUNCE UDP 1900, testbed MQTT mqtt://localhost:1883)"
  fi

  if [ -f "$DISCOVERY_PID_FILE" ]; then
    old_pid="$(cat "$DISCOVERY_PID_FILE" 2>/dev/null || true)"
    if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
      echo "gingaf discoveryOnly already running (PID $old_pid)"
    else
      rm -f "$DISCOVERY_PID_FILE"
    fi
  fi
  if [ ! -f "$DISCOVERY_PID_FILE" ]; then
    pkill -f "[g]ingaf.*discoveryOnly" 2>/dev/null || true
    nohup "$GINGAF_BIN" '{mode:"discoveryOnly",port:44643,ssdpPort:1900}' >/tmp/gingaf-discovery.log 2>&1 &
    echo $! > "$DISCOVERY_PID_FILE"
    echo "Started gingaf discoveryOnly (PID $(cat "$DISCOVERY_PID_FILE"), http://0.0.0.0:44643, SSDP M-SEARCH UDP 1900)"
  fi
}

stop_gingaf_services() {
  for pid_file in "$CCWS_PID_FILE" "$DISCOVERY_PID_FILE"; do
    if [ -f "$pid_file" ]; then
      pid="$(cat "$pid_file" 2>/dev/null || true)"
      if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
        kill "$pid" 2>/dev/null || true
        echo "Stopped process from $pid_file (PID $pid)"
      fi
      rm -f "$pid_file"
    fi
  done
  pkill -f "[g]ingaf.*ccwsOnly" 2>/dev/null || true
  pkill -f "[g]ingaf.*discoveryOnly" 2>/dev/null || true
}

release_tv30() {
  make -C "$ROOT_DIR" build
  make -C "$ROOT_DIR" release-web
  mkdir -p "$TV30_DIR/bcast/public/gingaf-web"
  cp -r "$ROOT_DIR/build/web/"* "$TV30_DIR/bcast/public/gingaf-web/"
  mkdir -p "$TV30_DIR/bcast/public/media/video360"
  mkdir -p "$TV30_DIR/bcast/public/media/multidevice"
  mkdir -p "$TV30_DIR/bcast/public/media/multiuser_profile"
  cp "$ROOT_DIR/examples/video.ncl" \
     "$ROOT_DIR/examples/lua_canvas.ncl" \
     "$ROOT_DIR/examples/lua_canvas.lua" \
     "$ROOT_DIR/examples/logo.png" \
     "$ROOT_DIR/examples/current_service.html" \
     "$ROOT_DIR/examples/emb_html.ncl" \
     "$ROOT_DIR/examples/emb_ncl.ncl" \
     "$TV30_DIR/bcast/public/media/"
  cp -r "$ROOT_DIR/examples/video360/"* "$TV30_DIR/bcast/public/media/video360/"
  cp -r "$ROOT_DIR/examples/multidevice/"* "$TV30_DIR/bcast/public/media/multidevice/"
  cp -r "$ROOT_DIR/examples/multiuser_profile/"* "$TV30_DIR/bcast/public/media/multiuser_profile/"
  mkdir -p "$TV30_DIR/bcast/public/examples"
  cp -r "$ROOT_DIR/examples/"* "$TV30_DIR/bcast/public/examples/"
  printf "%s\n" "gingaf-web successfully exported to $TV30_DIR/bcast/public/gingaf-web"
}

case "$ACTION" in
  up|start)
    if [ ! -f "$TV30_DIR/.env" ]; then
      cp "$TV30_DIR/.env.example" "$TV30_DIR/.env"
    fi
    sed -i 's/^#BCAST_PUBLISH=8081:8081/BCAST_PUBLISH=8081:8081/' "$TV30_DIR/.env" || true

    release_tv30

    (
      cd "$TV30_DIR"
      ./tv30 down >/dev/null 2>&1 || true
      docker compose build bcast aop
      docker compose up -d redis mosquitto userfiles-seed bcast aop
    )

    start_gingaf_services

    echo "TV 3.0 stack started with gingaf-web"
    echo "AoP UI: http://localhost:8080"
    echo "AoP Test Cases & Latency Inspector: http://localhost:8080/testcases"
    echo "Broadcaster Service: http://localhost:8081"
    echo "CCWS Service (ccwsOnly): http://localhost:44642"
    echo "Discovery Service (discoveryOnly): http://localhost:44643/discover"
    echo "Browser Remote Device (ncl-360-vr): http://localhost:8081/gingaf-web/index.html?config={mode:'remoteDevice',remoteDevice:'ncl-360-vr',discoveryUrl:'http://localhost:44643',testbedMqtt:'ws://localhost:8080/mqtt'}"
    echo "Browser Remote Device (html-accessibility): http://localhost:8081/gingaf-web/index.html?config={mode:'remoteDevice',remoteDevice:'html-accessibility',discoveryUrl:'http://localhost:44643',testbedMqtt:'ws://localhost:8080/mqtt'}"
    ;;
  down|stop)
    stop_gingaf_services
    (
      cd "$TV30_DIR"
      ./tv30 down "$@"
    )
    ;;
  status)
    (
      cd "$TV30_DIR"
      ./tv30 status "$@"
    )
    ;;
  logs)
    (
      cd "$TV30_DIR"
      docker compose logs "$@"
    )
    ;;
  release)
    release_tv30
    ;;
  build)
    release_tv30
    (
      cd "$TV30_DIR"
      docker compose build bcast aop
    )
    ;;
  *)
    echo "Usage: $0 [up|down|status|logs|release|build]" >&2
    exit 2
    ;;
esac
