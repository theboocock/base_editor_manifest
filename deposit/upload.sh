#!/usr/bin/env bash
# Create a Zenodo deposition, upload the staged files, and RESERVE a DOI.
#
#     export ZENODO_TOKEN=...                       # zenodo.org > Applications > tokens
#     deposit/upload.sh --sandbox /scratch/zenodo/upload    # rehearsal, throwaway DOI
#     deposit/upload.sh           /scratch/zenodo/upload    # the real draft
#     deposit/upload.sh --deposition 1234567 /scratch/zenodo/upload   # add to an existing draft
#
# IT RESERVES A DOI. IT DOES NOT PUBLISH. Those are different acts and only one of them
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
# REHEARSE ON SANDBOX FIRST. sandbox.zenodo.org is a full copy of Zenodo with its own
# tokens and throwaway DOIs. A 1.2 GB upload is worth doing once where mistakes are free.
# Sandbox tokens are NOT valid on the real site and vice versa.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
HOST=https://zenodo.org
DEP=""
while [ $# -gt 0 ]; do
  case "$1" in
    --sandbox)    HOST=https://sandbox.zenodo.org; shift ;;
    --deposition) DEP=$2; shift 2 ;;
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
echo "[upload] reserving the DOI"
meta=$(cat <<'JSON'
{"metadata":{
  "upload_type":"dataset",
  "title":"Data for: a genome-wide base-editing screen in Saccharomyces cerevisiae",
  "description":"Processed data for the base-editor manuscript: the frozen analysis tables, the external wet-lab and published-source inputs, and the per-sample guide and barcode count tables. Raw reads are in the NCBI SRA under BioProject PRJNA1560237. See CHECKSUMS for SHA-256 of every file. TITLE, DESCRIPTION, CREATORS AND LICENCE ARE PLACEHOLDERS -- set them in the Zenodo web form before publishing.",
  "access_right":"open",
  "license":"cc-by-4.0",
  "prereserve_doi":true
}}
JSON
)
resp=$(curl -sf "${auth[@]}" -H "Content-Type: application/json" \
         -X PUT "$API/$DEP" -d "$meta")
DOI=$(echo "$resp" | jq -r '.metadata.prereserve_doi.doi // .doi // empty')

echo
echo "[upload] deposition : $DEP"
echo "[upload] reserved DOI: ${DOI:-<none returned>}"
echo "[upload] draft       : $HOST/uploads/$DEP"
echo
echo "NOT PUBLISHED. The draft is private and editable. Before publishing, set the real"
echo "title, authors and licence in the web form -- the ones above are placeholders."
echo "Publish from the browser when the paper is accepted; this script will not do it."
