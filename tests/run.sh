#!/usr/bin/env bash
# Scenario driver: applies a change on a throwaway branch of the sandbox repos,
# waits for CI on GitHub and/or GitLab and checks which jobs ran.
# See docs/testing.md.
#
#   tests/run.sh list
#   tests/run.sh sync                       # push HEAD to sandbox main on both
#   tests/run.sh run <scenario> <github|gitlab>
#   tests/run.sh all [github|gitlab]        # every scenario, default both
#
# Env: SANDBOX_GITHUB=owner/repo  SANDBOX_GITLAB=group/project  TIMEOUT=1800
set -euo pipefail
cd "$(dirname "$0")/.."
source tests/lib.sh

# Public hosts, whatever the default gh/glab context is (e.g. a corporate host).
export GH_HOST=github.com GITLAB_HOST=gitlab.com

POLL=${POLL:-20}

die() { echo "error: $*" >&2; exit 2; }

# Append a harmless, unique line so the file differs (creates it if missing).
bump() {
	mkdir -p "$(dirname "$1")"
	case "$1" in
	*.md) echo "<!-- $RUN_ID -->" >>"$1" ;;
	*) echo "# $RUN_ID" >>"$1" ;;
	esac
}

repo_for() {
	case "$1" in
	github) echo "${SANDBOX_GITHUB:?set SANDBOX_GITHUB=owner/repo}" ;;
	gitlab) echo "${SANDBOX_GITLAB:?set SANDBOX_GITLAB=group/project}" ;;
	*) die "platform must be github or gitlab" ;;
	esac
}

ensure_remote() {
	local platform=$1 url
	case "$platform" in
	github) url="https://github.com/$(repo_for github).git" ;;
	gitlab) url="https://gitlab.com/$(repo_for gitlab).git" ;;
	esac
	git remote get-url "sandbox-$platform" >/dev/null 2>&1 || git remote add "sandbox-$platform" "$url"
}

# Push over https using the gh/glab credential helpers (no SSH key needed).
sandbox_push() { # platform git-push-args...
	local platform=$1 helper
	shift
	case "$platform" in
	github) helper="!gh auth git-credential" ;;
	gitlab) helper="!glab auth git-credential" ;;
	esac
	git -c "credential.helper=" -c "credential.helper=$helper" push "sandbox-$platform" "$@"
}

# ---- GitHub ----

github_open_pr() { # branch title body
	gh pr create -R "$(repo_for github)" --head "$1" --base main --title "$2" --body "$3" >/dev/null
}

github_find_run() { # sha -> run id or empty
	gh run list -R "$(repo_for github)" --commit "$1" --json databaseId,workflowName \
		-q '[.[] | select(.workflowName == "CI")][0].databaseId // empty'
}

github_wait_done() { # run id
	until [ "$(gh run view "$1" -R "$(repo_for github)" --json status -q .status)" = completed ]; do
		sleep "$POLL"
	done
}

github_results() { # run id
	gh run view "$1" -R "$(repo_for github)" --json jobs --jq '
		.jobs[] | [.name, .conclusion,
			([.steps[]? | select((.name | startswith("Run echo running check")) and .conclusion == "skipped")] | length > 0)
		] | @tsv' |
		while IFS=$'\t' read -r name conclusion variant_skipped; do
			[ "$conclusion" = success ] && [ "$variant_skipped" = true ] && conclusion=variant-skipped
			printf '%s %s\n' "$(normalize_name <<<"$name")" "$conclusion"
		done
}

github_delete_branch() { gh api -X DELETE "repos/$(repo_for github)/git/refs/heads/$1" >/dev/null 2>&1 || true; }

# ---- GitLab ----

gitlab_project() { local p; p=$(repo_for gitlab); echo "${p//\//%2F}"; }

gitlab_open_mr() { # branch title body
	glab mr create -R "$(repo_for gitlab)" --source-branch "$1" --target-branch main \
		--title "$2" --description "$3" --yes >/dev/null
}

gitlab_find_run() { # sha -> pipeline id or empty
	glab api "projects/$(gitlab_project)/pipelines?sha=$1&order_by=id&sort=desc&per_page=1" |
		jaq -r '.[0].id // empty'
}

gitlab_wait_done() { # pipeline id
	local s
	while :; do
		s=$(glab api "projects/$(gitlab_project)/pipelines/$1" | jaq -r .status)
		case "$s" in created | waiting_for_resource | preparing | pending | running) sleep "$POLL" ;; *) return 0 ;; esac
	done
}

gitlab_results() { # pipeline id
	glab api --paginate "projects/$(gitlab_project)/pipelines/$1/jobs?per_page=100" |
		jaq -r '.[] | [.id, .name, .status] | @tsv' |
		while IFS=$'\t' read -r id name status; do
			case "$status" in success) r=success ;; failed) r=failure ;; *) r=skipped ;; esac
			if [ "$r" = success ] && [[ "$name" == checks:* ]] &&
				glab api "projects/$(gitlab_project)/jobs/$id/trace" | grep -q 'No changes for variant'; then
				r=variant-skipped
			fi
			printf '%s %s\n' "$(normalize_name <<<"$name")" "$r"
		done
}

gitlab_delete_branch() { glab api -X DELETE "projects/$(gitlab_project)/repository/branches/${1//\//%2F}" >/dev/null 2>&1 || true; }

# ---- driver ----

wait_for_run() { # platform sha -> run id (empty if none appeared)
	local platform=$1 sha=$2 id deadline=$((SECONDS + ${START_TIMEOUT:-300}))
	while [ $SECONDS -lt $deadline ]; do
		id=$("${platform}_find_run" "$sha")
		[ -n "$id" ] && { echo "$id"; return 0; }
		sleep "$POLL"
	done
}

cmd_sync() {
	local platform
	for platform in github gitlab; do
		ensure_remote "$platform"
		sandbox_push "$platform" --force HEAD:refs/heads/main
	done
}

run_scenario() { # scenario platform
	local name=$1 platform=$2 file
	file=tests/scenarios/$name.sh
	[ -f "$file" ] || die "no scenario $name"
	ensure_remote "$platform"

	# Scenario files define: desc, event, change(), expect=().
	local desc event expect
	# shellcheck disable=SC1090
	source "$file"

	RUN_ID="$(date +%s)-$RANDOM"
	local work branch sha results id rc=0
	work=$(mktemp -d)
	git worktree add -q --detach "$work" HEAD
	(
		cd "$work"
		change
		git add -A
		git -c commit.gpgsign=false -c user.name=scenario -c user.email=scenario@example.invalid commit -qm "test: $name $RUN_ID"
	)
	sha=$(git -C "$work" rev-parse HEAD)
	branch="scenario/$name-$RUN_ID"

	echo "== $name [$platform] $desc"
	case "$event" in
	push)
		cmd_sync
		sandbox_push "$platform" "$sha:refs/heads/main"
		;;
	pr)
		sandbox_push "$platform" "$sha:refs/heads/$branch"
		if [ "$platform" = github ]; then github_open_pr "$branch" "$name" "$desc"; else gitlab_open_mr "$branch" "$name" "$desc"; fi
		;;
	branch-push)
		sandbox_push "$platform" "$sha:refs/heads/$branch"
		;;
	*) die "unknown event '$event'" ;;
	esac

	if [ ${#expect[@]} -eq 0 ]; then
		START_TIMEOUT=${NO_RUN_WAIT:-120} id=$(wait_for_run "$platform" "$sha")
		if [ -n "$id" ]; then echo "FAIL expected no pipeline, got $id"; rc=1; else echo "ok (no pipeline)"; fi
	else
		id=$(wait_for_run "$platform" "$sha")
		[ -n "$id" ] || { echo "FAIL no pipeline appeared for $sha"; rc=1; }
		if [ $rc -eq 0 ]; then
			"${platform}_wait_done" "$id"
			results=$(mktemp)
			"${platform}_results" "$id" | sort >"$results"
			check_expectations "$results" "${expect[@]}" || { rc=1; echo "-- results:"; cat "$results"; }
			[ $rc -eq 0 ] && echo "ok"
		fi
	fi
	git worktree remove --force "$work" 2>/dev/null || true
	[ "$event" = push ] || "${platform}_delete_branch" "$branch"
	return $rc
}

cmd_all() {
	local platforms=${1:-"github gitlab"} failed=0 s p
	for s in tests/scenarios/*.sh; do
		for p in $platforms; do
			run_scenario "$(basename "$s" .sh)" "$p" || failed=$((failed + 1))
		done
	done
	echo "failed: $failed"
	[ "$failed" -eq 0 ]
}

case "${1:-}" in
list) for s in tests/scenarios/*.sh; do (source "$s"; printf '%s\t%s\t%s\n' "$(basename "$s" .sh)" "$event" "$desc"); done ;;
sync) cmd_sync ;;
run) run_scenario "${2:?scenario}" "${3:?github|gitlab}" ;;
all) cmd_all "${2:-}" ;;
*) sed -n '2,12p' "$0"; exit 2 ;;
esac
