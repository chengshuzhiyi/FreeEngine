#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Compatibility entry point for older release scripts.
exec sh "$(dirname "$0")/qt-addons.sh" apk "$1"
