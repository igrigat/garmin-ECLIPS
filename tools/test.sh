#!/bin/zsh
# Unit-Tests im Simulator: tools/test.sh [gerät]   (Standard edge1040)
set -e
cd "${0:A:h}/.."
DEVICE=${1:-edge1040}
source /Volumes/Data/Garmin/env.sh

mkdir -p bin
cat > bin/test.jungle <<EOF
project.manifest = ../manifest.xml
base.sourcePath = ../source
base.resourcePath = ../resources
base.lang.deu = ../resources-deu
base.excludeAnnotations = strategySecure
EOF

monkeyc -f bin/test.jungle -d "$DEVICE" -y "$CIQ_KEY" -o bin/test.prg --unit-test
pgrep -f "ConnectIQ.app" >/dev/null || { open "$CIQ_HOME/bin/ConnectIQ.app"; sleep 6; }
monkeydo bin/test.prg "$DEVICE" -t
