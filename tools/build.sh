#!/bin/zsh
# Baut das Test-Datenfeld als .prg für ein Edge-Modell.
#   tools/build.sh <geraet> [A|B]      z. B. tools/build.sh edge1040 A
# A = requestBond nach Verbindung (Standard), B = SECURE_PAIR_BOND (CIQ 5.1+)
# Ergebnis: bin/ECLIPS_A.prg bzw. bin/ECLIPS_B.prg
#   → auf den Edge nach GARMIN/APPS/ kopieren; Log: GARMIN/APPS/LOGS/ECLIPS_A.TXT (leer anlegen)
set -e
cd "${0:A:h}/.."

DEVICE=${1:?Gerät angeben, z. B. edge1040}
VARIANT=${2:-A}

source /Volumes/Data/Garmin/env.sh

case $VARIANT in
  A) EXCLUDE=strategySecure ;;
  B) EXCLUDE=strategyDefault ;;
  *) echo "Variante A oder B"; exit 1 ;;
esac

mkdir -p bin
cat > bin/build.jungle <<EOF
project.manifest = ../manifest.xml
base.sourcePath = ../source
base.resourcePath = ../resources
base.lang.deu = ../resources-deu
base.excludeAnnotations = $EXCLUDE
EOF

monkeyc -f bin/build.jungle -d "$DEVICE" -y "$CIQ_KEY" -o "bin/ECLIPS_$VARIANT.prg" -w
echo "→ bin/ECLIPS_$VARIANT.prg"
