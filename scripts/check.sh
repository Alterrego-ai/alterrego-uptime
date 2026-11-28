#!/usr/bin/env bash
#
# check.sh — vérifie chaque cible de targets.txt et gère un ticket GitHub par cible :
#   panne détectée        → ouvre un ticket (mail « panne »)
#   panne qui dure        → commentaire de rappel toutes les REMIND_MINUTES (mail)
#   retour à la normale   → commentaire « rétabli » + fermeture du ticket (mail)
#
# Une cible est « en panne » si ATTEMPTS essais espacés de RETRY_DELAY s échouent tous
# (HTTP différent de 200, délai dépassé, ou corps sans le texte attendu).
#
# Variables : GH_TOKEN, GITHUB_REPOSITORY (fournies par Actions), SIMULATE_DOWN=1 pour tester.
set -uo pipefail

ATTEMPTS="${ATTEMPTS:-3}"
RETRY_DELAY="${RETRY_DELAY:-20}"
TIMEOUT="${TIMEOUT:-15}"
REMIND_MINUTES="${REMIND_MINUTES:-60}"
LABEL="panne"
REPO="$GITHUB_REPOSITORY"
TARGETS_FILE="$(dirname "$0")/../targets.txt"
now_paris() { TZ=Europe/Paris date '+%d/%m/%Y %H:%M'; }

gh label create "$LABEL" --repo "$REPO" --color B60205 --description "Panne détectée par la surveillance" >/dev/null 2>&1 || true

probe() { # $1=url $2=texte attendu → 0 si OK ; écrit le détail dans $DETAIL
  local url="$1" expect="$2" i code body
  for i in $(seq 1 "$ATTEMPTS"); do
    if [ "${SIMULATE_DOWN:-0}" = "1" ]; then
      DETAIL="panne simulée (test manuel)"
    else
      body=$(curl -sS -m "$TIMEOUT" -w '\n%{http_code}' "$url" 2>&1) ; code="${body##*$'\n'}" ; body="${body%$'\n'*}"
      if [ "$code" = "200" ] && { [ -z "$expect" ] || grep -q -- "$expect" <<<"$body"; }; then
        DETAIL="HTTP 200"; return 0
      fi
      DETAIL="HTTP ${code:-000} — $(head -c 200 <<<"$body" | tr '\n' ' ')"
    fi
    [ "$i" -lt "$ATTEMPTS" ] && sleep "$RETRY_DELAY"
  done
  return 1
}

status=0
while IFS='|' read -r name url expect; do
  trim() { sed -E 's/^[[:space:]]+|[[:space:]]+$//g' <<<"$1"; }
  name="$(trim "$name")"; url="$(trim "$url")"; expect="$(trim "${expect:-}")"
  [ -z "$name" ] || [ "${name:0:1}" = "#" ] && continue
  title="🔴 $name injoignable"
  issue=$(gh issue list --repo "$REPO" --state open --label "$LABEL" --search "in:title \"$title\"" --json number,title,createdAt,comments \
           --jq "[.[] | select(.title == \"$title\")][0] // empty")

  if probe "$url" "$expect"; then
    echo "✅ $name : OK ($DETAIL)"
    if [ -n "$issue" ]; then
      n=$(jq -r .number <<<"$issue")
      gh issue comment "$n" --repo "$REPO" --body "🟢 **$name rétabli** le $(now_paris) (heure de Paris) — $DETAIL." >/dev/null
      gh issue close "$n" --repo "$REPO" >/dev/null
      echo "   → ticket #$n fermé (rétabli)"
    fi
  else
    echo "❌ $name : EN PANNE ($DETAIL)"
    status=1
    if [ -z "$issue" ]; then
      gh issue create --repo "$REPO" --label "$LABEL" --title "$title" --body "$(cat <<EOF
**$name ne répond plus** depuis le $(now_paris) (heure de Paris).

- Adresse vérifiée : $url
- Dernier résultat : $DETAIL ($ATTEMPTS essais à ${RETRY_DELAY} s d'intervalle)

Si le backend est arrêté, **aucune alerte push de la conciergerie ne peut partir** (c'est lui qui les envoie).
Rappel ici toutes les ${REMIND_MINUTES} min tant que la panne dure ; ce ticket se ferme tout seul au retour.
EOF
)" >/dev/null
      echo "   → ticket ouvert"
    else
      n=$(jq -r .number <<<"$issue")
      last=$(jq -r '([.comments[].createdAt] + [.createdAt]) | max' <<<"$issue")
      age=$(( ( $(date -u +%s) - $(date -u -d "$last" +%s) ) / 60 ))
      if [ "$age" -ge "$REMIND_MINUTES" ]; then
        gh issue comment "$n" --repo "$REPO" --body "⏰ **Toujours en panne** le $(now_paris) — $DETAIL." >/dev/null
        echo "   → rappel ajouté au ticket #$n"
      else
        echo "   → ticket #$n déjà ouvert (dernier message il y a ${age} min)"
      fi
    fi
  fi
done < "$TARGETS_FILE"

# Le run reste vert : les alertes passent par les tickets (évite un mail GitHub à chaque échec).
[ "$status" = "1" ] && echo "::warning::Au moins une cible est en panne (voir les tickets « $LABEL »)."
exit 0
