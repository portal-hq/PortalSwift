#!/bin/sh
# Created by Ahmed Ragab
#
# Adds two files to the app at build time.
#
# GoogleService-Info.plist, only if you have one. Without it the app builds and runs, and the
# Firebase backup is not available.
#
# build-info.json: which SDK source this build was made from, and when. Every run record and
# shared report carries these values, so a result can be traced to its code.
set -eu

resources="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
google="$SRCROOT/PortalSwift/GoogleService-Info.plist"
if [ -f "$google" ]; then cp "$google" "$resources/"; fi

repo="$SRCROOT/.."
version=$(sed -n 's/^let SDK_VERSION = "\(.*\)"$/\1/p' "$repo/Sources/PortalSwift/Utils/Version.swift")

if commit=$(git -C "$repo" rev-parse --short=8 HEAD 2>/dev/null); then
  branch=$(git -C "$repo" rev-parse --abbrev-ref HEAD)
  if [ -n "$(git -C "$repo" status --porcelain -- Sources Package.swift)" ]; then changed=true; else changed=false; fi
else
  commit=unknown
  branch=unknown
  changed=false
fi

cat > "$resources/build-info.json" <<JSON
{
  "sdkVersion": "$version",
  "sdkCommit": "$commit",
  "sdkBranch": "$branch",
  "sdkHasUncommittedChanges": $changed,
  "sdkSource": "local",
  "buildType": "$(echo "$CONFIGURATION" | tr '[:upper:]' '[:lower:]')",
  "appBuild": "$(date -u +%Y%m%d%H%M)"
}
JSON
