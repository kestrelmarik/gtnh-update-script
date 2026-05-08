#!/usr/bin/env bash

set -euo pipefail

REPO="GTNewHorizons/DreamAssemblerXXL"
ZIP_BASE="$HOME/zips"
BACKUP_DIR="$HOME/gtnh_upd_bak"

echo "========================================"
echo "GTNH Server Update Script"
echo "Repository: $REPO"
echo "========================================"

echo "[INFO] Verifying sudo access..."
sudo -v

# --------------------------------------------------
# Prompt user input
# --------------------------------------------------

read -rp "Enter GitHub Actions Run ID: " RUN_ID
RUN_ID="$(echo "$RUN_ID" | xargs)"

read -rp "Enter artifact name: " ARTIFACT_NAME
ARTIFACT_NAME="$(echo "$ARTIFACT_NAME" | xargs)"

read -rp "Enter folder name to save artifact files in: " FOLDER_NAME
FOLDER_NAME="$(echo "$FOLDER_NAME" | xargs)"

ARTIFACT_DIR="$ZIP_BASE/$FOLDER_NAME"

echo
echo "[INFO] Creating artifact directory..."
mkdir -p "$ARTIFACT_DIR"

# --------------------------------------------------
# Download artifact
# --------------------------------------------------

echo
echo "[INFO] Downloading artifact..."
gh run download "$RUN_ID" \
    --repo "$REPO" \
    --name "$ARTIFACT_NAME" \
    --dir "$ARTIFACT_DIR"

echo "[INFO] Artifact downloaded to:"
echo "       $ARTIFACT_DIR"

# --------------------------------------------------
# Detect nested zip packaging
# --------------------------------------------------

echo
echo "[INFO] Checking artifact contents..."

ZIP_COUNT=$(find "$ARTIFACT_DIR" -maxdepth 1 -type f -name "*.zip" | wc -l)
ITEM_COUNT=$(find "$ARTIFACT_DIR" -mindepth 1 -maxdepth 1 | wc -l)

if [[ "$ZIP_COUNT" -eq 1 && "$ITEM_COUNT" -eq 1 ]]; then
    echo "[INFO] Detected single internal zip package."

    INNER_ZIP=$(find "$ARTIFACT_DIR" -maxdepth 1 -type f -name "*.zip")

    echo "[INFO] Extracting:"
    echo "       $INNER_ZIP"

    unzip -o "$INNER_ZIP" -d "$ARTIFACT_DIR"

    echo "[INFO] Moving zip to zips archive..."
    mv "$INNER_ZIP" "$ZIP_BASE/"

    echo "[INFO] Nested zip extracted."
else
    echo "[INFO] Artifact already extracted normally."
fi

# --------------------------------------------------
# Permissions
# --------------------------------------------------

echo
echo "[INFO] Setting ownership and permissions..."

sudo chown -R opc:opc "$ARTIFACT_DIR"
chmod -R u=rwx "$ARTIFACT_DIR"

# --------------------------------------------------
# Copy artifact folder to ~/
# --------------------------------------------------

echo
echo "[INFO] Copying artifact folder to home directory..."

cp -r "$ARTIFACT_DIR" "$HOME/"

COPIED_ARTIFACT_DIR="$HOME/$FOLDER_NAME"

echo "[INFO] Copied artifact folder:"
echo "       $COPIED_ARTIFACT_DIR"

# --------------------------------------------------
# Locate existing server directory
# --------------------------------------------------

echo
echo "[INFO] Locating GTNH server directory..."

SERVER_DIR=$(find "$HOME" -maxdepth 1 -type d -name "gtnh_srv*" | head -n 1)

if [[ -z "$SERVER_DIR" ]]; then
    echo "[ERROR] Could not find a folder matching ~/gtnh_srv*"
    exit 1
fi

echo "[INFO] Found server directory:"
echo "       $SERVER_DIR"

# --------------------------------------------------
# Create backup BEFORE deleting anything
# --------------------------------------------------

echo
echo "[INFO] Creating backup..."

rm -rf "$BACKUP_DIR"

cp -r "$SERVER_DIR" "$BACKUP_DIR"

echo "[INFO] Backup created:"
echo "       $BACKUP_DIR"

# --------------------------------------------------
# Delete old files/folders
# --------------------------------------------------

echo
echo "[INFO] Removing old server files..."

rm -rf "$SERVER_DIR/config"
rm -rf "$SERVER_DIR/libraries"
rm -rf "$SERVER_DIR/mods"
rm -rf "$SERVER_DIR/scripts"

rm -f "$SERVER_DIR/lwjgl3ify-forgePatches.jar"
rm -f "$SERVER_DIR/java9args.txt"
rm -f "$SERVER_DIR/startserver-java9.bat"
rm -f "$SERVER_DIR/startserver-java9.sh"

echo "[INFO] Old files removed."

# --------------------------------------------------
# Copy new files/folders from artifact
# --------------------------------------------------

echo
echo "[INFO] Copying updated files from artifact..."

cp -r "$COPIED_ARTIFACT_DIR/config" "$SERVER_DIR/"
cp -r "$COPIED_ARTIFACT_DIR/libraries" "$SERVER_DIR/"
cp -r "$COPIED_ARTIFACT_DIR/mods" "$SERVER_DIR/"

if [[ -d "$COPIED_ARTIFACT_DIR/scripts" ]]; then
    echo "[INFO] Copying scripts directory..."
    cp -r "$COPIED_ARTIFACT_DIR/scripts" "$SERVER_DIR/"
else
    echo "[INFO] No scripts directory found in artifact. Skipping."
fi

cp "$COPIED_ARTIFACT_DIR/lwjgl3ify-forgePatches.jar" "$SERVER_DIR/"
cp "$COPIED_ARTIFACT_DIR/java9args.txt" "$SERVER_DIR/"
cp "$COPIED_ARTIFACT_DIR/startserver-java9.bat" "$SERVER_DIR/"
cp "$COPIED_ARTIFACT_DIR/startserver-java9.sh" "$SERVER_DIR/"

echo "[INFO] Updated files copied."

# --------------------------------------------------
# Restore JourneyMapServer from backup
# --------------------------------------------------

echo
echo "[INFO] Restoring JourneyMapServer config from backup..."

if [[ ! -d "$SERVER_DIR/config" ]]; then
    echo "[ERROR] Server config directory missing after artifact copy."
    exit 1
fi

cp -r \
    "$BACKUP_DIR/config/JourneyMapServer" \
    "$SERVER_DIR/config/"

echo "[INFO] JourneyMapServer restored."

# --------------------------------------------------
# Add JVM args to top of java9args.txt
# --------------------------------------------------

JAVA_ARGS_FILE="$SERVER_DIR/java9args.txt"

echo
echo "[INFO] Updating java9args.txt..."

TMP_FILE=$(mktemp)

{
    echo "-XX:+UseZGC"
    echo "-XX:+UseCompactObjectHeaders"
    cat "$JAVA_ARGS_FILE"
} > "$TMP_FILE"

mv "$TMP_FILE" "$JAVA_ARGS_FILE"

echo "[INFO] java9args.txt updated."

# --------------------------------------------------
# Final permissions
# --------------------------------------------------

echo
echo "[INFO] Reapplying ownership and permissions..."

sudo chown -R opc:opc "$SERVER_DIR"
chmod -R u=rwx "$SERVER_DIR"

# --------------------------------------------------
# Done
# --------------------------------------------------

echo
echo "========================================"
echo "[SUCCESS] Server update completed."
echo "Server Dir : $SERVER_DIR"
echo "Backup Dir : $BACKUP_DIR"
echo "Artifact   : $COPIED_ARTIFACT_DIR"
echo "========================================"