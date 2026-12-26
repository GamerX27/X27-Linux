#!/usr/bin/env bash
# Updates the GitHub Release after a finished build (build.yml's release job), with notes on
# what changed since the previous build: key versions, repo commits, and per-image package
# changes. Package lists are attached to the release so the next build can diff against them.
#
# There is one release, on the tag "current", and every build rewrites it. The Forgejo mirror
# deletes tags on GitHub that Forgejo doesn't have, and a release whose tag is gone turns back
# into a draft. So the tag has to exist on Forgejo, and nothing here makes new ones.
#
# Versioning, in the title: the weekly scheduled build is YYYY.MM.DD; every other build (push,
# dispatch), and a second one on the same day, is YYYY.MM.DD.N.
#
# Env: EVENT (github.event_name), GITHUB_REPOSITORY, GITHUB_SHA, GH_TOKEN.
# DRY_RUN=1 prints the tag and notes instead of publishing. PREV_DIR=<dir> uses package
# lists from <dir> instead of downloading them from the previous release. PACKAGES_DIR=<dir>
# takes this build's lists (packages-<name>.txt, from build-image.yml) from <dir>; images
# without one there are pulled and listed here.
set -euo pipefail

REGISTRY="ghcr.io/gamerx27"
FEDORA=45
EVENT="${EVENT:-push}"
REPO="${GITHUB_REPOSITORY:-GamerX27/X27-Linux}"
SHA="${GITHUB_SHA:-$(git rev-parse HEAD)}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# name:image pairs, in the order they appear in the notes.
IMAGES=("tv:x27-htpc")

# name:package pairs for the Highlights table, each read from that image's package list.
HIGHLIGHTS=(
  "tv:fedora-release-common" "tv:kernel-core" "tv:mesa-dri-drivers" "tv:libavcodec"
  "tv:gamescope" "tv:mpv-libs" "tv:chromium" "tv:systemd"
)

# The commit of the interface this image was built from.
HTPC="$(sed -n 's/.*ENV HTPC_COMMIT=//p' recipes/recipe.yml)"

# --- Previous build ------------------------------------------------------------------
TAG="current"
PREV_JSON="$(gh release view "$TAG" -R "$REPO" --json name,body 2>/dev/null || echo '{}')"
PREV_VERSION="$(jq -r '.name // "" | sub("^X27-HTPC "; "")' <<<"$PREV_JSON")"
# The commit it was built from, out of the "Images" part of its notes.
PREV_SHA="$(jq -r '.body // ""' <<<"$PREV_JSON" | sed -n 's/.*this build: `\([0-9a-f]\{7,40\}\)-.*/\1/p' | tail -n1)"
PREV_DIR="${PREV_DIR:-}"
if [[ -z "$PREV_DIR" && -n "$PREV_VERSION" ]]; then
  PREV_DIR="${WORK}/prev"
  mkdir -p "$PREV_DIR"
  gh release download "$TAG" -R "$REPO" -p 'packages-*.txt' -D "$PREV_DIR" 2>/dev/null || true
fi

# --- Version -------------------------------------------------------------------------
DAY="$(date -u +%Y.%m.%d)"
LAST_N=0
if [[ "$PREV_VERSION" =~ ^"$DAY"\.([0-9]+)$ ]]; then LAST_N="${BASH_REMATCH[1]}"; fi
if [[ "$EVENT" == schedule && "$PREV_VERSION" != "$DAY"* ]]; then
  VERSION="$DAY"
else
  VERSION="${DAY}.$(( LAST_N + 1 ))"
fi
TITLE="X27-HTPC ${VERSION}"

# --- Package lists of this build -----------------------------------------------------
mkdir -p "${WORK}/new"
for entry in "${IMAGES[@]}"; do
  name="${entry%%:*}"
  image="${entry#*:}"
  if [[ -n "${PACKAGES_DIR:-}" && -s "${PACKAGES_DIR}/packages-${name}.txt" ]]; then
    cp "${PACKAGES_DIR}/packages-${name}.txt" "${WORK}/new/packages-${name}.txt"
    echo "packages-${name}.txt: from the build job" >&2
    continue
  fi
  # This commit's build; falls back to :45 when the image was skipped (single-recipe dispatch).
  ref="${REGISTRY}/${image}:${SHA::7}-${FEDORA}"
  docker pull -q "$ref" >/dev/null 2>&1 || ref="${REGISTRY}/${image}:${FEDORA}"
  docker run --rm --entrypoint rpm "$ref" -qa --qf '%{NAME} %{EVR}\n' \
    | grep -v '^gpg-pubkey ' | sort -u >"${WORK}/new/packages-${name}.txt"
done

# "name old new" per changed package: updated / added (old "-") / removed (new "-").
# Names with several installed versions (e.g. kernels) are compared as one joined list.
diff_packages() {
  awk '
    NR == FNR { old[$1] = ($1 in old) ? old[$1] "," $2 : $2; next }
              { new[$1] = ($1 in new) ? new[$1] "," $2 : $2 }
    END {
      for (n in new) if (!(n in old)) print "added", n, "-", new[n]
                     else if (old[n] != new[n]) print "updated", n, old[n], new[n]
      for (n in old) if (!(n in new)) print "removed", n, old[n], "-"
    }' "$1" "$2" | sort -k2
}

version_of() {
  awk -v p="$1" '$1 == p { v = (v ? v "," : "") $2 } END { print v }' "$2"
}

# --- Notes ---------------------------------------------------------------------------
# write_notes 1 includes each image's changed-package table; write_notes 0 leaves the
# tables out (the counts stay) for when they don't fit in a release body.
write_notes() {
  local tables="$1"
  {
  if [[ "$EVENT" == schedule ]]; then
    echo "Weekly rebuild: picks up the latest Fedora ${FEDORA}, kernel, graphics, codec and Chromium updates."
  else
    echo "Minor release: repo changes since the last build."
  fi
  echo

  echo "## Highlights"
  echo
  echo "| | Version |"
  echo "|---|---|"
  for entry in "${HIGHLIGHTS[@]}"; do
    name="${entry%%:*}"
    pkg="${entry#*:}"
    new="$(version_of "$pkg" "${WORK}/new/packages-${name}.txt")"
    [[ -n "$new" ]] || continue
    old=""
    [[ -n "$PREV_DIR" && -f "${PREV_DIR}/packages-${name}.txt" ]] && old="$(version_of "$pkg" "${PREV_DIR}/packages-${name}.txt")"
    if [[ -n "$old" && "$old" != "$new" ]]; then
      echo "| \`${pkg}\` | ${old} → **${new}** |"
    else
      echo "| \`${pkg}\` | ${new} |"
    fi
  done
  echo

  echo "TV interface: [X27-HTPC \`${HTPC::7}\`](https://git.xlabsx27.com/XlabsX27/X27-HTPC/commit/${HTPC})"
  echo
  echo "## Repo changes"
  echo
  if [[ -n "$PREV_SHA" ]] && git rev-parse -q --verify "${PREV_SHA}^{commit}" >/dev/null; then
    range="${PREV_SHA}..${SHA}"
  else
    range="$SHA"
  fi
  commits="$(git log --no-merges --format="- [\`%h\`](https://github.com/${REPO}/commit/%H) %s" "$range")"
  echo "${commits:-No repo changes; package updates only.}"
  echo

  echo "## Package changes"
  echo
  for entry in "${IMAGES[@]}"; do
    name="${entry%%:*}"
    image="${entry#*:}"
    new="${WORK}/new/packages-${name}.txt"
    old="${PREV_DIR:+${PREV_DIR}/packages-${name}.txt}"
    echo "### ${name} (\`${image}\`)"
    echo
    if [[ -z "$old" || ! -f "$old" ]]; then
      echo "$(wc -l <"$new") packages. No previous build to compare with."
      echo
      continue
    fi
    changes="$(diff_packages "$old" "$new")"
    updated="$(grep -c '^updated ' <<<"$changes" || true)"
    added="$(grep -c '^added ' <<<"$changes" || true)"
    removed="$(grep -c '^removed ' <<<"$changes" || true)"
    echo "${updated} updated, ${added} added, ${removed} removed ($(wc -l <"$new") packages)."
    echo
    if [[ -n "$changes" && "$tables" == 1 ]]; then
      echo "<details><summary>Package list</summary>"
      echo
      echo "| Package | Change |"
      echo "|---|---|"
      while read -r kind pkg from to; do
        case "$kind" in
          updated) echo "| \`${pkg}\` | ${from} → ${to} |" ;;
          added)   echo "| \`${pkg}\` | added ${to} |" ;;
          removed) echo "| \`${pkg}\` | removed (was ${from}) |" ;;
        esac
      done <<<"$changes"
      echo
      echo "</details>"
      echo
    fi
  done

  echo "## Images"
  echo
  for entry in "${IMAGES[@]}"; do
    echo "- \`${REGISTRY}/${entry#*:}:${FEDORA}\` (this build: \`${SHA::7}-${FEDORA}\`)"
  done
  echo
  echo "Installed PCs download this by themselves and use it from the next restart."
  }
}

NOTES="${WORK}/notes.md"
write_notes 1 >"$NOTES"
# GitHub rejects release bodies over 125000 characters. A big jump (e.g. a new Fedora
# version, where nearly every package changes) overflows it, so drop the tables then;
# the full package lists are attached to the release.
if (( $(wc -m <"$NOTES") > 120000 )); then
  write_notes 0 >"$NOTES"
  printf '\nToo many package changes to list here; compare the attached `packages-*.txt` with the previous build'"'"'s.\n' >>"$NOTES"
fi

if [[ "${DRY_RUN:-0}" == 1 ]]; then
  echo "VERSION=${VERSION}"
  echo "TITLE=${TITLE}"
  echo "PREVIOUS=${PREV_VERSION:-<none>} ${PREV_SHA}"
  echo "-----"
  cat "$NOTES"
  exit 0
fi

if [[ "$PREV_JSON" == '{}' ]]; then
  # --verify-tag: stop if the tag is missing, rather than make one the mirror would delete.
  gh release create "$TAG" -R "$REPO" --verify-tag --title "$TITLE" --notes-file "$NOTES" --latest \
    "${WORK}"/new/packages-*.txt
else
  gh release upload "$TAG" -R "$REPO" --clobber "${WORK}"/new/packages-*.txt
  gh release edit "$TAG" -R "$REPO" --verify-tag --title "$TITLE" --notes-file "$NOTES" --draft=false --latest
fi
if [[ "$(gh release view "$TAG" -R "$REPO" --json isDraft --jq .isDraft)" != false ]]; then
  echo "The release is still a draft. Does the tag \"${TAG}\" exist on Forgejo?" >&2
  exit 1
fi
echo "Published ${VERSION}"
