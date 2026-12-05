#!/usr/bin/env bash
# Builds the signed release APK for the tag being released, into
# dist/cork-<version>.apk. Shared by the Forgejo and GitHub release
# workflows so both forges publish byte-for-byte the same version.
#
# Usage: build_release_apk.sh [TAG], TAG defaulting to the pushed tag.
# Needs: that vX.Y.Z tag checked out with full history, and the secrets
# CORK_KEYSTORE_BASE64 and CORK_KEYSTORE_PASSWORD in the environment. The
# keystore is PKCS12, where the key password must equal the store password,
# and its one key is aliased "cork", so neither is a separate secret.
set -euo pipefail

tag="${1:-${GITHUB_REF_NAME:?pass the tag or run from a tag push}}"
case "$tag" in
  v[0-9]*) ;;
  *) echo "tag '$tag' is not vX.Y.Z" >&2; exit 1 ;;
esac
version="${tag#v}"
# Commit count is identical on both forges, so versionCode always matches.
build_number="$(git rev-list --count HEAD)"

# Tags come from `dart tool/release.dart cut`, which sets the pubspec version
# and the changelog in the tagged commit. A hand-made tag fails here.
pubspec_version="$(sed -nE 's/^version: ([^+]*).*/\1/p' android/pubspec.yaml)"
if [ "$pubspec_version" != "$version" ]; then
  echo "tag $tag but android/pubspec.yaml says $pubspec_version; cut releases with dart tool/release.dart cut" >&2
  exit 1
fi

for name in CORK_KEYSTORE_BASE64 CORK_KEYSTORE_PASSWORD; do
  if [ -z "${!name:-}" ]; then
    echo "missing secret $name" >&2
    exit 1
  fi
done

keystore="${RUNNER_TEMP:-/tmp}/cork-release.jks"
printf '%s' "$CORK_KEYSTORE_BASE64" | base64 -d > "$keystore"
trap 'rm -f "$keystore"' EXIT
export CORK_KEYSTORE="$keystore"
export CORK_KEY_ALIAS=cork
export CORK_KEY_PASSWORD="$CORK_KEYSTORE_PASSWORD"

# Fail fast, before the slow build, if the secrets don't open the key.
# The fingerprint and length identify a bad paste without revealing it.
echo "keystore sha256 $(sha256sum < "$keystore" | cut -c1-16), $(wc -c < "$keystore") bytes; password ${#CORK_KEYSTORE_PASSWORD} chars"
if ! keytool -list -keystore "$keystore" -storepass:env CORK_KEYSTORE_PASSWORD \
    -alias "$CORK_KEY_ALIAS" > /dev/null; then
  echo "CORK_KEYSTORE_BASE64 / CORK_KEYSTORE_PASSWORD do not open key '$CORK_KEY_ALIAS'" >&2
  exit 1
fi

(
  cd android
  flutter config --no-analytics
  flutter pub get
  # Current Android phones are 64-bit ARM, so the release carries only that
  # native code: a universal APK would be three times the size. Fail if any
  # other ABI slips in.
  flutter build apk --release \
    --target-platform android-arm64 \
    --build-name="$version" \
    --build-number="$build_number"
)
apk_path="android/build/app/outputs/flutter-apk/app-release.apk"
abis="$(jar tf "$apk_path" \
  | sed -n 's#^lib/\([^/]*\)/.*#\1#p' | sort -u | tr '\n' ' ')"
if [ "$abis" != "arm64-v8a " ]; then
  echo "APK has native code for: ${abis:-none}; expected only arm64-v8a" >&2
  exit 1
fi

mkdir -p dist
cp "$apk_path" "dist/cork-$version.apk"
dart tool/release.dart notes "$version" > dist/notes.md
echo "Built dist/cork-$version.apk (versionCode $build_number)"
