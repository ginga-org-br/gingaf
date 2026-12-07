#!/usr/bin/env bash
set -e

ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/Sdk}"
CMDLINE_DIR="$ANDROID_HOME/cmdline-tools/latest"

if [ -d "$ANDROID_HOME/cmdline-tools/latest-2" ]; then
    rm -rf "$ANDROID_HOME/cmdline-tools/latest-2"
fi

if [ ! -d "$CMDLINE_DIR" ]; then
    echo "Setting up Android cmdline-tools in $CMDLINE_DIR..."
    mkdir -p "$CMDLINE_DIR"
    TEMP_ZIP=$(mktemp)
    OS_NAME=$(uname -s | tr '[:upper:]' '[:lower:]')
    if [ "$OS_NAME" = "darwin" ]; then
        URL="https://dl.google.com/android/repository/commandlinetools-mac-15859902_latest.zip"
    else
        URL="https://dl.google.com/android/repository/commandlinetools-linux-15859902_latest.zip"
    fi
    echo "Downloading Android command-line tools..."
    curl -fsSL "$URL" -o "$TEMP_ZIP"
    TEMP_EXTRACT=$(mktemp -d)
    unzip -q "$TEMP_ZIP" -d "$TEMP_EXTRACT"
    mv "$TEMP_EXTRACT/cmdline-tools/"* "$CMDLINE_DIR/"
    rm -rf "$TEMP_ZIP" "$TEMP_EXTRACT"
fi

echo "Configuring ANDROID_HOME and PATH..."
PLATFORM_TOOLS_DIR="$ANDROID_HOME/platform-tools"
export ANDROID_HOME
export PATH="$CMDLINE_DIR/bin:$PLATFORM_TOOLS_DIR:$PATH"

PROFILE_FILES=()
for rc in "$HOME/.bashrc" "$HOME/.zshrc" "$HOME/.profile"; do
    if [ -f "$rc" ]; then
        PROFILE_FILES+=("$rc")
    fi
done
if [ "${#PROFILE_FILES[@]}" -eq 0 ]; then
    if [ "$(uname -s)" = "Darwin" ]; then
        PROFILE_FILES=("$HOME/.zshrc")
    else
        PROFILE_FILES=("$HOME/.bashrc")
    fi
fi

for rc in "${PROFILE_FILES[@]}"; do
    touch "$rc"
    if ! grep -Fq "export ANDROID_HOME=" "$rc"; then
        printf '\nexport ANDROID_HOME="%s"\n' "$ANDROID_HOME" >> "$rc"
    fi
    if ! grep -Fq "$CMDLINE_DIR/bin" "$rc" && ! grep -Fq '$ANDROID_HOME/cmdline-tools/latest/bin' "$rc"; then
        printf 'export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"\n' >> "$rc"
    fi
    if ! grep -Fq "$PLATFORM_TOOLS_DIR" "$rc" && ! grep -Fq '$ANDROID_HOME/platform-tools' "$rc"; then
        printf 'export PATH="$ANDROID_HOME/platform-tools:$PATH"\n' >> "$rc"
    fi
done

SDKMANAGER="$CMDLINE_DIR/bin/sdkmanager"
AVDMANAGER="$CMDLINE_DIR/bin/avdmanager"

if [ -x "$SDKMANAGER" ]; then
    echo "Accepting Android SDK licenses..."
    yes | "$SDKMANAGER" --sdk_root="$ANDROID_HOME" --licenses >/dev/null 2>&1 || true

    echo "Installing Android platform-tools, platform 34, and emulator system image..."
    yes | "$SDKMANAGER" --sdk_root="$ANDROID_HOME" "platform-tools" "platforms;android-34" "system-images;android-34;google_apis;x86_64" >/dev/null 2>&1 || true

    if [ -x "$AVDMANAGER" ]; then
        echo "Creating Android virtual device 'flutter_dev'..."
        "$AVDMANAGER" create avd -n flutter_dev -k "system-images;android-34;google_apis;x86_64" --device "pixel" --force >/dev/null 2>&1 || true
    fi
fi

echo "Android SDK and emulator 'flutter_dev' configured successfully in $ANDROID_HOME."
