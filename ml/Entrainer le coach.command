#!/bin/bash
# Entraîne le modèle « risque de blessure » sur le Mac (voir ml/README.md).
# Double-clic dans le Finder. Il faut Xcode et le fichier de données dans ml/donnees/.
cd "$(dirname "$0")" || exit 1
DONNEES="donnees/week_approach_maskedID_timeseries.csv"
if [ ! -f "$DONNEES" ]; then
  echo "❌ Fichier manquant : ml/$DONNEES"
  echo "   Télécharge-le depuis https://doi.org/10.34894/UWU9PV (voir ml/README.md)."
  read -r -p "Appuie sur Entrée pour fermer."
  exit 1
fi
xcrun swift EntrainerRisqueBlessure.swift "$DONNEES" "modeles/RisqueBlessure.mlmodel"
read -r -p "Appuie sur Entrée pour fermer."
