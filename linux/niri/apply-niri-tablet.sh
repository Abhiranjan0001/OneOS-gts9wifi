#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# OneOS Linux: put a niri checkout back to its release tag and apply the niri-tablet patch series
# (github.com/GGEZUS/niri-tablet, GPL-3.0-only, the same license as niri): touchscreen swipes, taps,
# flicks, hold-swipes, edge and corner swipes, gesture ownership. niri then accepts a gestures {} block,
# which linux/session/dux.sh writes. Used by build-niri.sh and cross-build-niri.sh.
# Usage: sh apply-niri-tablet.sh <niri checkout> <work dir>     NIRI_TABLET=0 skips the series.
set -eu
N=$1; W=$2
NIRI_TABLET_REF=${NIRI_TABLET_REF:-v26.12.25}
git -C "$N" reset -q --hard
git -C "$N" clean -qfd
[ "${NIRI_TABLET:-1}" = 0 ] && { echo "niri-tablet: skipped (NIRI_TABLET=0)"; exit 0; }
T="$W/niri-tablet"
if [ ! -d "$T/.git" ] || [ "$(git -C "$T" describe --tags --exact-match 2>/dev/null)" != "$NIRI_TABLET_REF" ]; then
  rm -rf "$T"
  git -c advice.detachedHead=false clone -q --depth 1 --branch "$NIRI_TABLET_REF" https://github.com/GGEZUS/niri-tablet.git "$T"
fi
n=0
for p in "$T"/pkg/*.patch; do
  patch -d "$N" -Np1 -s < "$p" || { echo "ERROR: niri-tablet patch failed: $(basename "$p")" >&2; exit 1; }
  n=$((n + 1))
done
echo "niri-tablet $NIRI_TABLET_REF: $n patches applied"
