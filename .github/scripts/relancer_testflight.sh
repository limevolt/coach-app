#!/bin/bash
# Relance l'envoi TestFlight quand GitHub n'avait aucune machine Mac libre : sans cela, la demande est perdue.
# Un échec du code ou de la signature n'est pas relancé : il donnerait le même résultat.
# Variables : GH_TOKEN, GH_REPO, RUN_ID, RUN_ATTEMPT, RUN_NUMBER, BRANCH, ESSAI ; ATTENTE en secondes ; SIMULER=1 pour essayer.
set -euo pipefail

ESSAIS_MAX=16
ESSAI="${ESSAI:-1}"

job=$(gh api "repos/$GH_REPO/actions/runs/$RUN_ID/attempts/$RUN_ATTEMPT/jobs" \
  --jq '[.jobs[] | select(.name == "testflight")][0].id')
notes=$(gh api "repos/$GH_REPO/check-runs/$job/annotations" --jq '.[].message')

if ! grep -q "not acquired by Runner" <<<"$notes"; then
  echo "L'envoi s'est arrêté pour une autre raison : pas de relance."
  exit 0
fi
if [ "$ESSAI" -ge "$ESSAIS_MAX" ]; then
  echo "::error::Aucune machine Mac libre après $ESSAI essais : relancer l'envoi à la main."
  exit 1
fi

echo "Aucune machine Mac libre (essai $ESSAI sur $ESSAIS_MAX) : nouvel essai après l'attente."
sleep "${ATTENTE:-900}"

# Une demande plus récente de la même branche contient déjà ce travail.
recentes=$(gh api "repos/$GH_REPO/actions/workflows/testflight.yml/runs?branch=$BRANCH&per_page=20" \
  --jq "[.workflow_runs[] | select(.run_number > $RUN_NUMBER)] | length")
if [ "$recentes" -gt 0 ]; then
  echo "Un envoi plus récent de $BRANCH existe déjà : pas de relance."
  exit 0
fi

if [ "${SIMULER:-}" = 1 ]; then
  echo "Simulation : relance de $BRANCH, essai $((ESSAI + 1))."
  exit 0
fi
gh workflow run testflight.yml --ref "$BRANCH" -f essai="$((ESSAI + 1))"
