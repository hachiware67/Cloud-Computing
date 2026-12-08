#!/usr/bin/env bash
# Builds the single deployable jar: React storefront bundled into the Spring Boot app.
# The jar is packaged from a staging copy whose src/main/resources/static/ holds
# frontend/dist, so the repository itself never contains build output.
#
# Usage: scripts/build-artifact.sh            -> dist/diy-shop.jar
# Needs Node 20+, and either JDK 17 or Docker (falls back to a Maven container).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

echo "==> Building frontend"
(cd "$ROOT/frontend" && npm ci --no-audit --no-fund && npm run build)

echo "==> Staging backend sources in $STAGE"
cp -R "$ROOT/pom.xml" "$ROOT/mvnw" "$ROOT/.mvn" "$ROOT/src" "$STAGE/"
rm -rf "$STAGE/src/main/resources/static"
mkdir -p "$STAGE/src/main/resources/static"
cp -R "$ROOT/frontend/dist/." "$STAGE/src/main/resources/static/"

echo "==> Packaging jar (tests run separately in CI)"
if java -version >/dev/null 2>&1; then
  (cd "$STAGE" && ./mvnw -q -B -DskipTests package)
else
  docker run --rm -v "$STAGE":/app -v diyshop-m2:/root/.m2 -w /app \
    maven:3.9-eclipse-temurin-17 mvn -q -B -DskipTests package
fi

mkdir -p "$ROOT/dist"
cp "$STAGE"/target/diy-shop-*.jar "$ROOT/dist/diy-shop.jar"
echo "==> Built $ROOT/dist/diy-shop.jar"
