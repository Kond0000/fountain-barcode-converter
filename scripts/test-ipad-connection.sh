#!/bin/sh
set -eu
TASK_DIR=$(mktemp -d /private/tmp/label-print-connection.XXXXXX)
trap 'rm -rf "$TASK_DIR"' EXIT
swiftc -parse-as-library -module-cache-path "$TASK_DIR/cache" \
  ios/LabelPrint/PrinterConnection.swift ios/LabelPrint/MacPrintProfile.swift scripts/test-ipad-connection.swift \
  -o "$TASK_DIR/test-connection"
"$TASK_DIR/test-connection" "$@"
