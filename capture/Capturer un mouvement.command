#!/bin/bash
# Capturer un mouvement — double-clique ce fichier dans le Finder (issue #217).
# 1. pose une ou plusieurs vidéos d'exercice dans le dossier perso/capture/ du dépôt
#    (corps entier dans l'image, de profil, bonne lumière, une seule personne, 2–3 répétitions) ;
# 2. ce fichier en tire le squelette 3D avec Vision (sur ton Mac, rien n'est envoyé) ;
# 3. les fichiers .json sortent dans perso/capture/sortie/ et l'aperçu s'ouvre dans le navigateur.
# perso/ n'est jamais envoyé sur GitHub (.gitignore).

cd "$(dirname "$0")" || exit 1
DEPOT="$(cd .. && pwd)"
ENTREE="$DEPOT/perso/capture"
SORTIE="$ENTREE/sortie"
mkdir -p "$ENTREE" "$SORTIE"

shopt -s nullglob nocaseglob
VIDEOS=("$ENTREE"/*.mov "$ENTREE"/*.mp4 "$ENTREE"/*.m4v)
if [ ${#VIDEOS[@]} -eq 0 ]; then
  echo "Pose une vidéo dans ce dossier, puis relance ce fichier :"
  echo "  $ENTREE"
  open "$ENTREE"
  read -r -p "Appuie sur Entrée pour fermer."
  exit 0
fi

for VIDEO in "${VIDEOS[@]}"; do
  NOM="$(basename "${VIDEO%.*}")"
  xcrun swift CaptureMouvement.swift "$VIDEO" "$SORTIE/$NOM.json" \
    || echo "  (échec pour $NOM : copie le message ci-dessus à Claude)"
done

open "$SORTIE"
open apercu.html
echo
echo "Glisse un fichier .json de « sortie » dans la page d'aperçu qui vient de s'ouvrir."
read -r -p "Appuie sur Entrée pour fermer."
