#!/usr/bin/env bash
# Create a Zenodo deposition, upload the staged files, and RESERVE a DOI.
#
#     export ZENODO_TOKEN=...                       # zenodo.org > Applications > tokens
#     deposit/upload.sh --sandbox /scratch/zenodo/upload    # rehearsal, throwaway DOI
#     deposit/upload.sh           /scratch/zenodo/upload    # the real draft
#     deposit/upload.sh --deposition 1234567 /scratch/zenodo/upload   # add to an existing draft
#
# It reserves a DOI. It does not publish. Those are different acts and only one of them
# can be undone:
#
#   RESERVE  the DOI string exists and is final, the record is a private draft, and the
#            draft can be edited or deleted. The DOI does not resolve yet. This is what
#            you put in a manuscript that is still in review.
#   PUBLISH  the record becomes public and PERMANENT. Zenodo does not delete published
#            records -- you can only issue new versions. There is no undo.
#
# So publishing is left to a human in the browser, deliberately. When the paper is
# accepted, open the draft and press Publish. A script that can publish is a script that
# can publish by accident.
#
# Rehearse on sandbox first. sandbox.zenodo.org is a full copy of Zenodo with its own
# tokens and throwaway DOIs. A 1.2 GB upload is worth doing once where mistakes are free.
# Sandbox tokens are not valid on the real site and vice versa.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
HOST=https://zenodo.org
DEP=""
NEWVER=""
CLEAR=0
while [ $# -gt 0 ]; do
  case "$1" in
    --sandbox)    HOST=https://sandbox.zenodo.org; shift ;;
    --deposition) DEP=$2; shift 2 ;;
    --newversion) NEWVER=$2; shift 2 ;;
    --clear-files) CLEAR=1; shift ;;
    -h|--help)    sed -n '2,25p' "${BASH_SOURCE[0]}" | sed 's/^# \?//'; exit 0 ;;
    -*)           echo "unknown option: $1" >&2; exit 2 ;;
    *)            DIR=$1; shift ;;
  esac
done
[ -n "${DIR:-}" ] || { sed -n '2,8p' "${BASH_SOURCE[0]}" | sed 's/^# \?//'; exit 2; }
[ -d "$DIR" ] || { echo "no such directory: $DIR" >&2; exit 1; }
[ -n "${ZENODO_TOKEN:-}" ] || { echo "set ZENODO_TOKEN (see --help)" >&2; exit 1; }
command -v jq >/dev/null || { echo "jq is required" >&2; exit 1; }

API=$HOST/api/deposit/depositions
auth=(-H "Authorization: Bearer $ZENODO_TOKEN")

## Upload what stage.sh --zip produced, and nothing else. CHECKSUMS is uploaded too: it
## is how a downloader verifies the rest, and it is 556 bytes.
mapfile -t FILES < <(find "$DIR" -maxdepth 1 -type f | sort)
[ ${#FILES[@]} -gt 0 ] || { echo "no files in $DIR" >&2; exit 1; }
echo "[upload] $HOST"
echo "[upload] ${#FILES[@]} files, $(du -sh "$DIR" | cut -f1)"

## ---- new version of a published record ------------------------------------------
## A published record cannot be edited; Zenodo makes a fresh draft that keeps the
## concept DOI and gets its own version DOI. This is the only correct route once a
## record exists -- creating a second record would mint an unrelated DOI, and a paper
## citing one while the data sat in the other is the failure this guards against.
##
## The new draft inherits every file of the previous version. Same-named files are
## replaced by the upload below, but a file the old version had and this one does not
## would survive and ship in the new version. --clear-files removes them first; without
## it the script refuses to guess, and prints what it found.
if [ -n "$NEWVER" ]; then
  [ -z "$DEP" ] || { echo "--newversion and --deposition are alternatives" >&2; exit 2; }
  echo "[upload] opening a new version of record $NEWVER"
  resp=$(curl -sf "${auth[@]}" -X POST "$API/$NEWVER/actions/newversion") \
    || { echo "could not open a new version of $NEWVER (is it yours, and published?)" >&2; exit 1; }
  draft=$(echo "$resp" | jq -r '.links.latest_draft // empty')
  [ -n "$draft" ] || { echo "no draft link in the response: $resp" >&2; exit 1; }
  DEP=${draft##*/}
  resp=$(curl -sf "${auth[@]}" "$API/$DEP")
  mapfile -t inherited < <(echo "$resp" | jq -r '.files[]?.filename')
  if [ ${#inherited[@]} -gt 0 ]; then
    echo "[upload] the new draft inherited ${#inherited[@]} files from the previous version:"
    printf '           %s\n' "${inherited[@]}"
    if [ $CLEAR -eq 1 ]; then
      echo "[upload] --clear-files: deleting them"
      for fid in $(echo "$resp" | jq -r '.files[]?.id'); do
        curl -sf "${auth[@]}" -X DELETE "$API/$DEP/files/$fid" >/dev/null \
          || { echo "could not delete file $fid" >&2; exit 1; }
      done
      resp=$(curl -sf "${auth[@]}" "$API/$DEP")
    else
      echo "[upload] STOPPING. Same-named files would be replaced, but any other"
      echo "         inherited file would ship in this version too. Re-run with"
      echo "         --clear-files to start from an empty draft, or --deposition $DEP"
      echo "         to add to it as it stands. Draft: $HOST/deposit/$DEP"
      exit 3
    fi
  fi
fi

## ---- the deposition -------------------------------------------------------------
if [ -z "$DEP" ]; then
  echo "[upload] creating a new draft"
  resp=$(curl -sf "${auth[@]}" -H "Content-Type: application/json" -X POST "$API" -d '{}')
  DEP=$(echo "$resp" | jq -r .id)
  [ -n "$DEP" ] && [ "$DEP" != null ] || { echo "could not create a deposition: $resp" >&2; exit 1; }
else
  echo "[upload] adding to existing draft $DEP"
  resp=$(curl -sf "${auth[@]}" "$API/$DEP")
fi
BUCKET=$(echo "$resp" | jq -r '.links.bucket')
echo "[upload] deposition $DEP"

## ---- files ----------------------------------------------------------------------
## The bucket API (PUT one file per URL) rather than the old multipart form: it streams,
## it handles files past 100 MB, and it is the one Zenodo documents for large uploads.
for f in "${FILES[@]}"; do
  n=$(basename "$f")
  printf '  %-42s %8s ' "$n" "$(du -h "$f" | cut -f1)"
  code=$(curl -s -o /dev/null -w '%{http_code}' "${auth[@]}" \
           --upload-file "$f" "$BUCKET/$n")
  case "$code" in 200|201) echo "ok" ;; *) echo "FAILED (HTTP $code)"; exit 1 ;; esac
done

## ---- reserve the DOI -------------------------------------------------------------
## prereserve_doi is set through the metadata endpoint; the DOI comes back in the
## response and is the one the published record will carry.
## The metadata is deposit/metadata.json, not a heredoc here: it is the record's public
## face, it is the part most likely to need another pass, and a JSON file can be diffed
## and reviewed. The title matches the manuscript's and the creators are the author list
## in order. AFFILIATIONS AND ORCIDs ARE ABSENT, deliberately -- they are not recorded
## anywhere in the tree, and a guessed affiliation on a permanent record is worse than a
## missing one. Add them in the web form, with the licence, before publishing.
echo "[upload] reserving the DOI"
META_FILE=${META_FILE:-$HERE/metadata.json}
[ -f "$META_FILE" ] || { echo "no metadata file: $META_FILE" >&2; exit 1; }
jq -e . "$META_FILE" >/dev/null || { echo "metadata is not valid JSON: $META_FILE" >&2; exit 1; }
meta=$(cat "$META_FILE")
resp=$(curl -sf "${auth[@]}" -H "Content-Type: application/json" \
         -X PUT "$API/$DEP" -d "$meta")
DOI=$(echo "$resp" | jq -r '.metadata.prereserve_doi.doi // .doi // empty')

echo
echo "[upload] deposition : $DEP"
echo "[upload] reserved DOI: ${DOI:-<none returned>}"
echo "[upload] draft       : $HOST/uploads/$DEP"
echo
echo "NOT PUBLISHED. The draft is private and editable. Title, authors, description and"
echo "keywords come from deposit/metadata.json; AFFILIATIONS AND ORCIDs ARE NOT SET, and"
echo "the licence (CC-BY-4.0) is this script's choice, not a decision anyone recorded."
echo "Check all four in the web form. Publish from the browser when the paper is"
echo "accepted; this script will not do it."
