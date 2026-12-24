#!/usr/bin/env bash
#
# profile-edit.sh: "benchbar profile edit", a change to a team profile without
# opening its file.
#
#   benchbar profile edit NAME [--as NEW] [--set KEY=VALUE]... [--unset KEY]...
#       [--branch APP=BRANCH]... [--repo APP=URL]... [--add APP=URL#BRANCH]... [--drop APP]...
#       [--plan] [--expect DIGEST] [--yes] [--json]
#
# A file of your own is edited in place. An imported, subscribed, built in or
# BENCHBAR_PROFILE_PATH profile is somebody else's (its next update would undo
# the edit), so it takes --as NEW: a new file of your own with the change.
#
# The file is edited line by line, so the comments stay. The result is parsed
# before anything is written, then shown, asked about, backed up and renamed
# into place like every other profile command (fl_write_reviewed). No bench is
# touched.

FL_PE_KEYS="base description site scheduler frappe_branch erpnext_branch node python"
FL_PE_USAGE="Use: benchbar profile edit NAME [--as NEW] [--set KEY=VALUE]... [--unset KEY]... [--branch APP=BRANCH]... [--repo APP=URL]... [--add APP=URL#BRANCH]... [--drop APP]... [--plan] [--expect DIGEST]"

# fl__pe_refuse ERROR_ID MESSAGE FIX: every refusal of profile edit
fl__pe_refuse() {
  fl__pe_cleanup
  fl_profile_refuse "$1" "$2" "$3" "$PE_NAME"
}

PE_TMP=""
# the values that fl__pe_set and fl__pe_remember write by name (printf -v "PE_NEW_KEY")
PE_NEW_base=""; PE_NEW_frappe_branch=""; PE_NEW_erpnext_branch=""; PE_NEW_node=""; PE_NEW_python=""
fl__pe_cleanup() {
  [[ -n "$PE_TMP" ]] || return 0
  rm -f "${PE_TMP:?}"/*
  rmdir "$PE_TMP" 2>/dev/null || true
  PE_TMP=""
}

# fl_profile_edit_on_exit: the temp folder, however the run ends (the exit trap)
fl_profile_edit_on_exit() { fl__pe_cleanup; }

fl__pe_is_key() { [[ -n "$1" && " ${FL_PE_KEYS} " == *" $1 "* ]]; }

# fl__pe_app_index NAME: PE_I, the index of the app in the profile as it is; 1 when it has none
fl__pe_app_index() {
  local i=0
  while [[ "$i" -lt "${#PA_NAME[@]}" ]]; do
    [[ "${PA_NAME[$i]}" != "$1" ]] || { PE_I="$i"; return 0; }
    i=$((i + 1))
  done
  return 1
}

# fl__pe_ref_ok REF: a branch git can have (fix/#12 is one), never an option and nothing the file cannot hold
fl__pe_ref_ok() { [[ "$1" =~ ^[A-Za-z0-9_#][A-Za-z0-9._/+@#-]*$ && "$1" != *..* && "$1" != */ && "$1" != *@\{* ]]; }

# fl__pe_parse_args ARGS...: PE_NAME, PE_AS, PE_PLAN, PE_EXPECT, and PE_OPS: one KIND\037NAME\037VALUE per change
fl__pe_parse_args() {
  local flag val
  while [[ "$#" -gt 0 ]]; do
    flag="$1"; val=""
    case "$flag" in
      --plan) PE_PLAN=1; shift; continue ;;
      --as=*|--set=*|--unset=*|--branch=*|--repo=*|--add=*|--drop=*|--expect=*) val="${flag#*=}"; flag="${flag%%=*}"; shift ;;
      --as|--set|--unset|--branch|--repo|--add|--drop|--expect)
        [[ "$#" -ge 2 ]] || fl__pe_refuse profile_edit_usage "${flag} needs a value." "$FL_PE_USAGE"
        val="$2"; shift 2 ;;
      -*) fl__pe_refuse profile_edit_usage "Unknown option for profile edit: ${flag}" "$FL_PE_USAGE" ;;
      *)
        [[ -z "$PE_NAME" ]] || fl__pe_refuse profile_edit_usage "One profile at a time: ${PE_NAME}, then ${flag}." "$FL_PE_USAGE"
        PE_NAME="$flag"; shift; continue ;;
    esac
    [[ -n "$val" ]] || fl__pe_refuse profile_edit_usage "${flag} needs a value." "$FL_PE_USAGE"
    # a line break or a control character would write lines of its own into the file
    [[ "$val" != *[[:cntrl:]]* ]] || fl__pe_refuse profile_edit_value "The value of ${flag} holds a line break or a control character." "Write it on one line."
    case "$flag" in
      --as) PE_AS="$val" ;;
      --expect) PE_EXPECT="$val" ;;
      --unset|--drop) PE_OPS+=("${flag#--}"$'\037'"${val}"$'\037') ;;
      *)
        [[ "$val" == ?*=* ]] || fl__pe_refuse profile_edit_usage "${flag} needs NAME=VALUE, got '${val}'." "$FL_PE_USAGE"
        PE_OPS+=("${flag#--}"$'\037'"${val%%=*}"$'\037'"${val#*=}") ;;
    esac
  done
  return 0
}

# fl__pe_source: what is edited. PE_KIND is the profile's source, PE_SRC a copy of its file (a new one
# with the base alone for a built in profile), PE_TARGET the file that is written, PE_CREATES.
fl__pe_source() {
  local udir file why
  udir="$(fl_team_profile_user_dir)"
  fl_team_profile_valid_name "$PE_NAME" || fl__pe_refuse profile_name_invalid "Invalid profile name: '${PE_NAME}'." "Use lower case letters, digits, '.', '_' and '-'."
  PE_TMP="$(mktemp -d "${TMPDIR:-/tmp}/benchbar-edit.XXXXXX")"
  PE_SRC="${PE_TMP}/source"
  if fl_builtin_profile_exists "$PE_NAME"; then
    PE_KIND=builtin; file=""
    why="${PE_NAME} is a built in profile."
  else
    file="$(fl_team_profile_file "$PE_NAME")" || fl__pe_refuse profile_unknown "No profile '${PE_NAME}'." "benchbar profile list shows the profiles."
    PE_KIND="$(fl_profile_kind_of "$file")"
    case "$PE_KIND" in
      imported) why="${PE_NAME} was imported from $(fl_profile_file_source "$file"): the next profile update would overwrite the edit." ;;
      subscribed) why="${PE_NAME} comes from the subscription $(fl_profile_subscription_of "$file" | cut -f2) (${file}): edit it in that repo." ;;
      path) why="${PE_NAME} comes from BENCHBAR_PROFILE_PATH (${file}): edit it in the repo of that folder." ;;
    esac
  fi
  if [[ -n "$PE_AS" ]]; then
    fl_team_profile_valid_name "$PE_AS" || fl__pe_refuse profile_name_invalid "Invalid profile name: '${PE_AS}'." "Use lower case letters, digits, '.', '_' and '-'."
    ! fl_builtin_profile_exists "$PE_AS" || fl__pe_refuse profile_exists "${PE_AS} is a built in profile; a team profile may not shadow it." "Pass another name: --as ${PE_AS}-team"
    # a link that leads nowhere counts too: writing through it would make a file somewhere else
    if [[ -L "${udir}/${PE_AS}.toml" ]] || fl_team_profile_file "$PE_AS" >/dev/null; then
      fl__pe_refuse profile_exists "There is a profile ${PE_AS} already ($(fl_team_profile_file "$PE_AS" || printf '%s' "${udir}/${PE_AS}.toml"))." "Pass another name with --as, or edit that one: benchbar profile edit ${PE_AS}"
    fi
    PE_TARGET="${udir}/${PE_AS}.toml"; PE_CREATES=true
  else
    case "$PE_KIND" in
      user) PE_TARGET="$file"; PE_CREATES=false ;;
      builtin) fl__pe_refuse profile_edit_built_in "$why" "Write your own on top of it: benchbar profile edit ${PE_NAME} --as ${PE_NAME}-team ..." ;;
      *) fl__pe_refuse "profile_edit_${PE_KIND}" "$why" "Or write a copy of your own: benchbar profile edit ${PE_NAME} --as ${PE_NAME}-own ..." ;;
    esac
  fi
  if [[ "$PE_KIND" == "builtin" ]]; then
    printf '# Team profile %s, made from %s by benchbar profile edit.\n# Use it with: benchbar install --profile %s\nschema = 1\nbase = "%s"\n' \
      "$PE_AS" "$PE_NAME" "$PE_AS" "$PE_NAME" >"$PE_SRC"
    FL_TEAM_READ_OWN=1 fl_team_profile_read "$PE_SRC" || fl__pe_refuse profile_invalid "$FL_TEAM_ERROR" "This is a mistake in benchbar: benchbar report"
  else
    fl_team_profile_read "$file" || fl__pe_refuse profile_invalid "Team profile ${PE_NAME} (${file}) is invalid: ${FL_TEAM_ERROR}" "Fix that line in the file first, then edit it again."
    # the one read counts: a file that changes from here on is what --expect and the backup are for
    cat "$file" >"$PE_SRC"
  fi
  return 0
}

# fl__pe_remember: the parsed profile as it is, in PE_OLD_KEY and the PA_* arrays
fl__pe_remember() {
  local spec n b r c i=0 k
  PE_OLD_base="$FL_TEAM_BASE"; PE_OLD_description="$FL_TEAM_DESCRIPTION"; PE_OLD_site="$FL_TEAM_SITE"; PE_OLD_scheduler="$FL_TEAM_SCHEDULER"
  PE_OLD_frappe_branch="$FL_TEAM_FRAPPE_BRANCH"; PE_OLD_erpnext_branch="$FL_TEAM_ERPNEXT_BRANCH"; PE_OLD_node="$FL_TEAM_NODE"; PE_OLD_python="$FL_TEAM_PYTHON"
  PE_OLD_SCHEMA="${FL_TEAM_SCHEMA:-1}"; PE_BUNDLE="$FL_TEAM_BUNDLE"; PE_FRAPPE_COMMIT="$FL_TEAM_FRAPPE_COMMIT"; PE_ERPNEXT_COMMIT="$FL_TEAM_ERPNEXT_COMMIT"
  for k in $FL_PE_KEYS; do n="PE_OLD_${k}"; printf -v "PE_NEW_${k}" '%s' "${!n}"; done
  PA_NAME=(); PA_REPO=(); PA_BRANCH=(); PA_COMMIT=(); PA_ACCESS=(); PA_REQ=(); PA_NREPO=(); PA_NBRANCH=(); PA_CHANGE=()
  for spec in ${FL_TEAM_APPS[@]+"${FL_TEAM_APPS[@]}"}; do
    IFS='|' read -r n b r c <<<"$spec"
    PA_NAME+=("$n"); PA_REPO+=("$r"); PA_BRANCH+=("$b"); PA_COMMIT+=("$c"); PA_ACCESS+=("${FL_TEAM_APP_ACCESS[$i]}"); PA_REQ+=("${FL_TEAM_APP_REQUIRES[$i]}")
    PA_NREPO+=("$r"); PA_NBRANCH+=("$b"); PA_CHANGE+=(unchanged)
    i=$((i + 1))
  done
  PE_OLD_APPS="${#PA_NAME[@]}"
  fl__pe_refs_v PE_OLD_REFS
}

# fl__pe_refs_v VAR: "FRAPPE_BRANCH ERPNEXT_REPO#BRANCH", what frappe_commit and erpnext_commit pin with
# the values (PE_NEW_KEY) and apps (PA_*) as they are now. frappe is always the top level branch. erpnext
# is the one of [[apps]] when it is listed there, since install clones that and puts the pin on it; none
# when other apps are listed without it; else the top level branch of the repo config/apps.tsv names.
fl__pe_refs_v() {
  local __b __i=0 __apps=0 __erp="" __repo
  FL_TEAM_BASE="$PE_NEW_base"; FL_TEAM_FRAPPE_BRANCH="$PE_NEW_frappe_branch"; FL_TEAM_ERPNEXT_BRANCH="$PE_NEW_erpnext_branch"
  __b="$(fl_load_profile "$FL_TEAM_BASE"; fl_team_apply_branches; printf '%s %s' "$FL_FRAPPE_BRANCH" "$FL_ERPNEXT_BRANCH")"
  while [[ "$__i" -lt "${#PA_NAME[@]}" ]]; do
    if [[ "${PA_CHANGE[$__i]}" != "dropped" ]]; then
      __apps=1
      [[ "${PA_NAME[$__i]}" != "erpnext" ]] || __erp="${PA_NREPO[$__i]%.git}#${PA_NBRANCH[$__i]}"
    fi
    __i=$((__i + 1))
  done
  if [[ -z "$__erp" && "$__apps" == "1" ]]; then __erp=none; fi
  if [[ -z "$__erp" ]]; then
    __repo="$(fl__apps_tsv_row "$(fl_config_file apps.tsv)" erpnext)"; __repo="${__repo%%|*}"
    # an empty repo there is one of frappe's own
    __repo="${__repo:-https://github.com/frappe/erpnext}"
    __erp="${__repo%.git}#${__b#* }"
  fi
  printf -v "$1" '%s %s' "${__b% *}" "$__erp"
}

# fl__pe_set KEY VALUE: one --set, checked
fl__pe_set() {
  local key="$1" val="$2" bad=""
  fl__pe_is_key "$key" || fl__pe_refuse profile_edit_key "profile edit cannot set '${key}'." "The keys are: ${FL_PE_KEYS// /, }. Anything else is in the file itself."
  [[ -n "$val" ]] || fl__pe_refuse profile_edit_value "--set ${key}= has no value." "To take the key out: --unset ${key}"
  case "$val" in *\"*|*\\*) bad="may not hold a double quote or a backslash" ;; esac
  if [[ -z "$bad" ]]; then
    case "$key" in
      base) fl_builtin_profile_exists "$val" || bad="is not a built in profile (benchbar profile list)" ;;
      site) fl_site_name_ok "$val" || bad="is not a site name (lower case letters, digits, '-' and '.')" ;;
      scheduler) [[ "$val" == "true" || "$val" == "false" ]] || bad="is not true or false" ;;
      frappe_branch|erpnext_branch) fl__pe_ref_ok "$val" || bad="is not a branch name" ;;
      node) fl_team_node_ok "$val" || bad="is not a Node major of 18 or newer, like 24" ;;
      python) fl_team_python_ok "$val" || bad="is not a Python of 3.10 or newer, like 3.12" ;;
    esac
  fi
  [[ -z "$bad" ]] || fl__pe_refuse profile_edit_value "${key} '${val}' ${bad}." "$FL_PE_USAGE"
  printf -v "PE_NEW_${key}" '%s' "$val"
}

# fl__pe_app_op KIND APP VALUE: one --branch, --repo, --add or --drop, checked
fl__pe_app_op() {
  local kind="$1" app="$2" val="$3" repo
  fl_team_profile_valid_app "$app" || fl__pe_refuse profile_edit_app "'${app}' is not an app name." "$FL_PE_USAGE"
  if [[ "$kind" == "add" ]]; then
    ! fl__pe_app_index "$app" || fl__pe_refuse profile_edit_app "${PE_NAME} has the app ${app} already." "Change it: --repo ${app}=URL, --branch ${app}=BRANCH"
    [[ "$app" != "frappe" ]] || fl__pe_refuse profile_edit_app "frappe is not listed as an app: every bench has it." "Its branch is --set frappe_branch=BRANCH"
    [[ -z "$PE_BUNDLE" ]] || fl__pe_refuse profile_edit_bundle "${PE_NAME} installs the bundle ${PE_BUNDLE}, and a file has a bundle or its own apps, never both." "Replace the bundle line in the file with an [[apps]] entry per app ($(fl_bundle_apps "$PE_BUNDLE")), then add ${app}."
    # the first # ends the URL: a repo URL never holds one, a branch may (fix/#12)
    repo="${val%%#*}"
    [[ "$val" == *#* && -n "$repo" ]] || fl__pe_refuse profile_edit_app "--add ${app} needs URL#BRANCH." "Example: --add ${app}=https://github.com/OWNER/${app}#main"
    val="${val#*#}"
    fl__pe_ref_ok "$val" || fl__pe_refuse profile_edit_value "branch '${val}' of ${app} is not a branch name." "$FL_PE_USAGE"
    fl__pe_repo_ok "$app" "$repo"
    PA_NAME+=("$app"); PA_REPO+=(""); PA_BRANCH+=(""); PA_COMMIT+=(""); PA_ACCESS+=(""); PA_REQ+=(""); PA_NREPO+=("$repo"); PA_NBRANCH+=("$val"); PA_CHANGE+=(added)
    return 0
  fi
  fl__pe_app_index "$app" || fl__pe_refuse profile_edit_app "${PE_NAME} does not list the app ${app}." "Add it with --add ${app}=URL#BRANCH. Without [[apps]] the branches are --set frappe_branch=BRANCH and --set erpnext_branch=BRANCH."
  [[ "${PA_CHANGE[$PE_I]}" == "unchanged" || ( "$kind" != "drop" && "${PA_CHANGE[$PE_I]}" == "changed" ) ]] \
    || fl__pe_refuse profile_edit_usage "${app} is ${PA_CHANGE[$PE_I]} and changed in one edit." "Pass one of them."
  case "$kind" in
    drop) PA_CHANGE[PE_I]=dropped ;;
    branch)
      fl__pe_ref_ok "$val" || fl__pe_refuse profile_edit_value "branch '${val}' of ${app} is not a branch name." "$FL_PE_USAGE"
      PA_NBRANCH[PE_I]="$val"; PA_CHANGE[PE_I]=changed ;;
    repo) fl__pe_repo_ok "$app" "$val"; PA_NREPO[PE_I]="$val"; PA_CHANGE[PE_I]=changed ;;
  esac
}

# fl__pe_repo_ok APP URL: only what the file format can hold; whether the URL is an accepted repo is
# the parser's answer for the whole result (toml.sh)
fl__pe_repo_ok() {
  case "$2" in ""|*[[:space:]]*|*\"*|*\\*|*'|'*|*'#'*) fl__pe_refuse profile_edit_value "The repo of $1 is not a git URL." "Use https://host/owner/repo or git@host:owner/repo.git" ;; esac
}

# fl__pe_apply_ops: PE_OPS in order into PE_NEW_KEY and the PA_* arrays, then what follows from them:
# a commit pin (and the access an export found) of another repo or branch means nothing, a pin of
# frappe or erpnext neither once its branch moves, and node and python need schema 3.
fl__pe_apply_ops() {
  local op kind name val i j r
  for op in ${PE_OPS[@]+"${PE_OPS[@]}"}; do
    IFS=$'\037' read -r kind name val <<<"$op"
    case "$kind" in
      set) fl__pe_set "$name" "$val" ;;
      unset)
        fl__pe_is_key "$name" || fl__pe_refuse profile_edit_key "profile edit cannot take out '${name}'." "The keys are: ${FL_PE_KEYS// /, }."
        [[ "$name" != "base" ]] || fl__pe_refuse profile_edit_key "Every team profile has a base." "Set another one: --set base=NAME"
        printf -v "PE_NEW_${name}" '%s' "" ;;
      *) fl__pe_app_op "$kind" "$name" "$val" ;;
    esac
  done
  i=0
  while [[ "$i" -lt "$PE_OLD_APPS" ]]; do
    if [[ "${PA_CHANGE[$i]}" == "changed" && "${PA_NREPO[$i]}" == "${PA_REPO[$i]}" && "${PA_NBRANCH[$i]}" == "${PA_BRANCH[$i]}" ]]; then PA_CHANGE[i]=unchanged; fi
    if [[ "${PA_CHANGE[$i]}" == "dropped" ]]; then
      j=0; r=""
      while [[ "$j" -lt "${#PA_NAME[@]}" ]]; do
        [[ "${PA_CHANGE[$j]}" == "dropped" || " ${PA_REQ[$j]} " != *" ${PA_NAME[$i]} "* ]] || r="${r}${r:+, }${PA_NAME[$j]}"
        j=$((j + 1))
      done
      [[ -z "$r" ]] || fl__pe_refuse profile_edit_required "${PA_NAME[$i]} cannot be dropped: ${r} requires it." "Keep it, or drop the apps that require it too."
    fi
    i=$((i + 1))
  done
  return 0
}

fl__pe_change() { PE_CHANGES="${PE_CHANGES}${1}"$'\037'"${2}"$'\037'"${3}"$'\n'; }
fl__pe_edit() { printf '%s\037%s\037%s\037%s\n' "$1" "$2" "$3" "$4" >>"${PE_TMP}/ops"; }

# fl__pe_render: the edited file in PE_NEW. The lines to change go to awk as SECTION KEY ACTION VALUE;
# what it does not name stays byte for byte, comments and order included.
fl__pe_render() {
  local k o n v i text
  PE_CHANGES=""; PE_RAISED=0; : >"${PE_TMP}/ops"
  for k in $FL_PE_KEYS; do
    o="PE_OLD_${k}"; n="PE_NEW_${k}"
    [[ "${!o}" != "${!n}" ]] || continue
    fl__pe_change "$k" "${!o}" "${!n}"
    v="\"${!n}\""; [[ "$k" != "scheduler" ]] || v="${!n}"
    if [[ -z "${!n}" ]]; then fl__pe_edit top "$k" unset ""; else fl__pe_edit top "$k" set "$v"; fi
  done
  # a pin of a branch that is not installed any more stops every install
  if [[ -n "${PE_FRAPPE_COMMIT}${PE_ERPNEXT_COMMIT}" ]]; then
    fl__pe_refs_v v
    if [[ -n "$PE_FRAPPE_COMMIT" && "${v% *}" != "${PE_OLD_REFS% *}" ]]; then fl__pe_change frappe_commit "$PE_FRAPPE_COMMIT" ""; fl__pe_edit top frappe_commit unset ""; fi
    if [[ -n "$PE_ERPNEXT_COMMIT" && "${v#* }" != "${PE_OLD_REFS#* }" ]]; then fl__pe_change erpnext_commit "$PE_ERPNEXT_COMMIT" ""; fl__pe_edit top erpnext_commit unset ""; fi
  fi
  if [[ -n "${PE_NEW_node}${PE_NEW_python}" && "$PE_OLD_SCHEMA" -lt 3 ]]; then
    PE_RAISED=1; fl__pe_edit top schema set 3
    [[ "$PE_KIND" == "builtin" ]] || fl__pe_change schema "$PE_OLD_SCHEMA" 3
  fi
  # a copy is a file of your own: with its source line, profile update would overwrite it
  if [[ "$PE_CREATES" == "true" && "$PE_KIND" != "builtin" ]]; then fl__pe_edit top source quiet ""; fl__pe_edit top exported_from quiet ""; fi
  i=0
  while [[ "$i" -lt "$PE_OLD_APPS" ]]; do
    n="${PA_NAME[$i]}"
    case "${PA_CHANGE[$i]}" in
      dropped) fl__pe_edit "app:${n}" "" drop "" ;;
      changed)
        [[ "${PA_NREPO[$i]}" == "${PA_REPO[$i]}" ]] || fl__pe_edit "app:${n}" repo set "\"${PA_NREPO[$i]}\""
        [[ "${PA_NBRANCH[$i]}" == "${PA_BRANCH[$i]}" ]] || fl__pe_edit "app:${n}" branch set "\"${PA_NBRANCH[$i]}\""
        if [[ -n "${PA_COMMIT[$i]}" ]]; then fl__pe_change "apps.${n}.commit" "${PA_COMMIT[$i]}" ""; fl__pe_edit "app:${n}" commit unset ""; fi
        if [[ -n "${PA_ACCESS[$i]}" && "${PA_NREPO[$i]}" != "${PA_REPO[$i]}" ]]; then fl__pe_change "apps.${n}.access" "${PA_ACCESS[$i]}" ""; fl__pe_edit "app:${n}" access unset ""; fi ;;
    esac
    i=$((i + 1))
  done
  if [[ ! -s "${PE_TMP}/ops" ]]; then cat "$PE_SRC" >"$PE_NEW"
  else fl__pe_awk "${PE_TMP}/ops" "$PE_SRC" >"$PE_NEW" 2>"${PE_TMP}/dropped"; fi
  while [[ "$i" -lt "${#PA_NAME[@]}" ]]; do
    text="$(printf '\n[[apps]]\nname = "%s"\nrepo = "%s"\nbranch = "%s"' "${PA_NAME[$i]}" "${PA_NREPO[$i]}" "${PA_NBRANCH[$i]}")"
    # a last line without its line break gets one first
    [[ -z "$(tail -c 1 "$PE_NEW")" ]] || printf '\n' >>"$PE_NEW"
    printf '%s\n' "$text" >>"$PE_NEW"
    i=$((i + 1))
  done
  PE_COMMENTS_DROPPED=false
  [[ ! -s "${PE_TMP}/dropped" ]] || PE_COMMENTS_DROPPED=true
  return 0
}

# fl__pe_awk OPS FILE: FILE with the edits of OPS, on stdout. A line on stderr per comment that goes:
# the one behind a value that is taken out, and those of a dropped app (inside its entry, and right
# above it with no blank line between). The file has passed the parser, so every line is a comment, a
# header or one key = value.
fl__pe_awk() {
  LC_ALL=C awk -F '\037' '
    function gone() { print "comment" > "/dev/stderr" }
    function key_of(l) { if (l !~ /^[ \t]*[a-z_]+[ \t]*=/) return ""; sub(/=.*$/, "", l); gsub(/[ \t]/, "", l); return l }
    function is_comment(l) { return l ~ /^[ \t]*#/ }
    function is_blank(l) { return l ~ /^[ \t]*$/ }
    # the text behind the value of a key line, its comment included
    function tail_of(l) {
      match(l, /^[ \t]*[a-z_]+[ \t]*=[ \t]*/); l = substr(l, RLENGTH + 1)
      if (match(l, /^"[^"]*"/) || match(l, /^\[[^]]*\]/) || match(l, /^[^ \t#]+/)) return substr(l, RLENGTH + 1)
      return ""
    }
    function put(l) { printf "%s%s\n", l, cr }
    function put_new(   i) { for (i = 1; i <= nk; i++) if ((order[i] in want) && !(order[i] in done)) { put(order[i] " = " want[order[i]]); done[order[i]] = 1 } }
    FNR == NR {
      if ($3 == "drop") drop[$1] = 1
      else if ($3 == "set") { act[$1, $2] = "set"; val[$1, $2] = $4; if ($1 == "top") { want[$2] = $4; if ($2 != "schema") order[++nk] = $2 } }
      else act[$1, $2] = $3
      next
    }
    {
      line[++n] = $0
      if (sub(/\r$/, "", line[n]) && n == 1) cr = "\r"
      if (n == 1 && substr(line[1], 1, 3) == "\357\273\277") { bom = "\357\273\277"; line[1] = substr(line[1], 4) }
    }
    END {
      # which entry each line is in, its name, and its last key line
      b = 0; first = 0
      for (i = 1; i <= n; i++) {
        if (line[i] ~ /^[ \t]*\[\[/) { b++; head[b] = i; last[b] = i }
        k = key_of(line[i]); key[i] = k; blk[i] = b
        if (k != "") { last[b] = i; if (!first) first = i }
        if (k == "name" && b > 0) { v = line[i]; sub(/^[^"]*"/, "", v); sub(/".*$/, "", v); sec[b] = "app:" v }
      }
      sec[0] = "top"
      for (j = 1; j <= b; j++) if (sec[j] in drop) {
        for (i = head[j]; i <= last[j]; i++) { out[i] = 1; if (is_comment(line[i]) || (key[i] != "" && tail_of(line[i]) ~ /#/) || (i == head[j] && line[i] ~ /#/)) gone() }
        for (i = head[j] - 1; i > 0 && !out[i] && is_comment(line[i]); i--) { out[i] = 1; gone() }
        for (; i > 0 && !out[i] && is_blank(line[i]); i--) out[i] = 1
      }
      printf "%s", bom
      for (i = 1; i <= n; i++) {
        if (i == first && ("schema" in want)) { has = 0; for (j = 1; j <= n; j++) if (blk[j] == 0 && key[j] == "schema") has = 1; if (!has) put("schema = " want["schema"]) }
        s = sec[blk[i]]; k = key[i]
        if (out[i]) continue
        a = (k == "") ? "" : act[s, k]
        if (a == "set") {
          match(line[i], /^[ \t]*[a-z_]+[ \t]*=[ \t]*/)
          put(substr(line[i], 1, RLENGTH) val[s, k] tail_of(line[i]))
          if (s == "top") done[k] = 1
        } else if (a == "unset" || a == "quiet") { if (tail_of(line[i]) ~ /#/) gone() }
        else put(line[i])
        if (i == last[0]) put_new()
      }
    }' "$1" "$2"
}

# fl__pe_warnings: what a person should know before they say yes, into PE_WARN
fl__pe_warnings() {
  local i=0 left=0 added=0
  PE_WARN=()
  while [[ "$i" -lt "${#PA_NAME[@]}" ]]; do
    case "${PA_CHANGE[$i]}" in
      dropped) ;;
      added) added=1; left=$((left + 1)) ;;
      *) left=$((left + 1)) ;;
    esac
    case "${PA_CHANGE[$i]}" in added|changed)
      fl_repo_shareable "${PA_NREPO[$i]}" || PE_WARN+=("${PA_NAME[$i]}: ${PA_NREPO[$i]} is a local path or a plain http or git URL; teammates cannot clone this repo") ;;
    esac
    i=$((i + 1))
  done
  if [[ "$PE_OLD_APPS" == "0" && "$added" == "1" ]]; then
    PE_WARN+=("the profile lists its own apps from now on: install sets up these alone, and no longer erpnext unless you add it")
  elif [[ "$PE_OLD_APPS" != "0" && "$left" == "0" ]]; then
    PE_WARN+=("the profile lists no apps any more: install takes its default bundle (erpnext)")
  fi
  [[ "$PE_RAISED" != "1" ]] || PE_WARN+=("node and python make this a schema 3 file: a benchbar before 0.9.1 refuses it, so update benchbar on every computer that shares it")
  [[ "$PE_COMMENTS_DROPPED" != "true" ]] || PE_WARN+=("a comment that belongs to a line that goes is dropped with it")
  return 0
}

# fl__pe_digest: sha256 over what the plan showed: the profile it starts from, the file it would
# replace (or its absence) and the file it would write
fl__pe_digest() {
  {
    printf 'profile edit\n%s\n%s\n' "$PE_NAME" "$PE_TARGET"
    fl_profile_file_digest "$PE_SRC"
    if [[ -f "$PE_TARGET" ]]; then fl_profile_file_digest "$PE_TARGET"; else printf 'absent\n'; fi
    fl_profile_file_digest "$PE_NEW"
  } | shasum -a 256 | awk '{print $1}'
}

# fl__pe_json [APPLIED]: the plan, and with APPLIED the answer of the run
fl__pe_json() {
  local sep="" k a b i=0 repo branch from_repo from_branch
  printf '{"schema_version":%d,"cli_version":"%s","name":%s,"target":%s,"file":%s,"creates":%s,"base":%s,"changes":[' \
    "$FL_SCHEMA_VERSION" "${FL_VERSION:-0}" "$(fl_json_str "$PE_NAME")" "$(fl_json_str "${PE_AS:-$PE_NAME}")" "$(fl_json_str "$PE_TARGET")" "$PE_CREATES" "$(fl_json_str "$PE_NEW_base")"
  while IFS=$'\037' read -r k a b; do
    [[ -n "$k" ]] || continue
    printf '%s{"key":%s,"from":%s,"to":%s}' "$sep" "$(fl_json_str "$k")" "$(fl_json_text "$a")" "$(fl_json_text "$b")"; sep=","
  done <<<"$PE_CHANGES"
  printf '],"apps":['
  sep=""
  while [[ "$i" -lt "${#PA_NAME[@]}" ]]; do
    repo="${PA_NREPO[$i]}"; branch="${PA_NBRANCH[$i]}"; from_repo=""; from_branch=""
    if [[ "${PA_CHANGE[$i]}" == "changed" ]]; then
      [[ "$repo" == "${PA_REPO[$i]}" ]] || from_repo="${PA_REPO[$i]}"
      [[ "$branch" == "${PA_BRANCH[$i]}" ]] || from_branch="${PA_BRANCH[$i]}"
    fi
    printf '%s{"name":%s,"repo":%s,"branch":%s,"change":"%s","from_repo":%s,"from_branch":%s}' "$sep" "$(fl_json_str "${PA_NAME[$i]}")" "$(fl_json_str "$repo")" \
      "$(fl_json_str "$branch")" "${PA_CHANGE[$i]}" "$(fl_json_str "$from_repo")" "$(fl_json_str "$from_branch")"
    sep=","; i=$((i + 1))
  done
  printf '],"runs_code_from":%s,"new_owners":%s,"comments_dropped":%s,"warnings":%s,"unchanged":%s,"digest":"%s"%s}\n' \
    "$(fl_profile_json_list ${FL_TRUST_ALL:+$FL_TRUST_ALL})" "$(fl_profile_json_list ${FL_TRUST_NEW:+$FL_TRUST_NEW})" "$PE_COMMENTS_DROPPED" \
    "$(fl_profile_json_list ${PE_WARN[@]+"${PE_WARN[@]}"})" "$PE_UNCHANGED" "$PE_DIGEST" "${1:+,\"applied\":$1}"
}

# fl__pe_print: the plan for a person
fl__pe_print() {
  local rows=() k a b i=0 line
  if [[ "$PE_CREATES" == "true" ]]; then fl_info "${PE_AS}: a new team profile on ${PE_NEW_base}, from ${PE_NAME} (${PE_TARGET})"; else fl_info "${PE_NAME}: ${PE_TARGET}"; fi
  while IFS=$'\037' read -r k a b; do [[ -z "$k" ]] || rows+=("${k}|${a:--}|${b:--}"); done <<<"$PE_CHANGES"
  [[ "${#rows[@]}" -eq 0 ]] || fl_table "Setting|Now|New" "${rows[@]}"
  rows=()
  while [[ "$i" -lt "${#PA_NAME[@]}" ]]; do
    if [[ "${PA_CHANGE[$i]}" != "unchanged" ]]; then
      a="${PA_NBRANCH[$i]}"; [[ "${PA_CHANGE[$i]}" != "changed" || "$a" == "${PA_BRANCH[$i]}" ]] || a="${PA_BRANCH[$i]} -> ${a}"
      b="${PA_NREPO[$i]}"; [[ "${PA_CHANGE[$i]}" != "changed" || "$b" == "${PA_REPO[$i]}" ]] || b="${PA_REPO[$i]} -> ${b}"
      rows+=("${PA_NAME[$i]}|${PA_CHANGE[$i]}|${a}|${b}")
    fi
    i=$((i + 1))
  done
  [[ "${#rows[@]}" -eq 0 ]] || fl_table "App|Change|Branch|Repo" "${rows[@]}"
  for line in ${PE_WARN[@]+"${PE_WARN[@]}"}; do fl_warn "$line"; done
  [[ "${#PE_REPOS[@]}" -eq 0 ]] || fl_repo_trust_print "install" "${PE_REPOS[@]}"
  return 0
}

fl_cmd_profile_edit() {
  local i=0 applied=true code=0
  PE_NAME=""; PE_AS=""; PE_PLAN=0; PE_EXPECT=""; PE_OPS=(); PE_TMP=""; PE_REPOS=()
  # shellcheck disable=SC2034  # read by the done line (ui.sh): a profile is no bench
  FL_DONE_NO_BENCH=1
  fl_profile_json_begin
  fl__pe_parse_args "$@"
  [[ -n "$PE_NAME" ]] || fl__pe_refuse profile_edit_usage "Which profile?" "$FL_PE_USAGE"
  fl__pe_source
  fl__pe_remember
  fl__pe_apply_ops
  # the parser names the file in its messages: the result has the target's name while it is read
  PE_NEW="${PE_TMP}/${PE_TARGET##*/}"
  fl__pe_render
  FL_TEAM_READ_OWN=1 fl_team_profile_read "$PE_NEW" || fl__pe_refuse profile_edit_invalid "The edited profile would not parse, so nothing was written: ${FL_TEAM_ERROR}" "Change the values, then try again."
  while [[ "$i" -lt "${#PA_NAME[@]}" ]]; do
    case "${PA_CHANGE[$i]}" in added|changed) PE_REPOS+=("${PA_NREPO[$i]}") ;; esac
    i=$((i + 1))
  done
  fl_repo_trust_compute ${PE_REPOS[@]+"${PE_REPOS[@]}"}
  fl__pe_warnings
  PE_UNCHANGED=false
  [[ "$PE_CREATES" == "true" ]] || ! cmp -s "$PE_SRC" "$PE_NEW" || PE_UNCHANGED=true
  PE_DIGEST="$(fl__pe_digest)"
  if [[ -n "$PE_EXPECT" && "$PE_EXPECT" != "$PE_DIGEST" ]]; then
    fl__pe_refuse profile_changed "The edit of ${PE_NAME} is not the one that was reviewed (the file changed since, or the flags did). Nothing was written." "Review it again: the same command with --plan"
  fi
  if [[ "$PE_UNCHANGED" == "true" ]]; then fl_ok "unchanged: ${PE_TARGET} already says this"; else fl__pe_print; fi
  if [[ "$PE_PLAN" == "1" ]]; then
    if [[ "${OPT_JSON:-0}" == "1" ]]; then fl__pe_json >&3; fi
    fl__pe_cleanup
    return 0
  fi
  if [[ "$PE_UNCHANGED" != "true" ]]; then fl_write_reviewed "$PE_TARGET" "$PE_NEW" "team profile ${PE_AS:-$PE_NAME}" || { applied=false; code=1; }; fi
  [[ "${FL_DRY_RUN:-0}" != "1" ]] || applied=false
  if [[ "${OPT_JSON:-0}" == "1" ]]; then fl__pe_json "$applied" >&3; fi
  fl__pe_cleanup
  [[ "$code" == "0" ]] || exit 1
  if [[ "$applied" == "true" && "$PE_UNCHANGED" != "true" ]]; then
    fl_info "no bench was changed. On a bench that follows ${PE_AS:-$PE_NAME}: benchbar doctor shows what differs, benchbar repair applies Node or Python, benchbar app add adds an app"
  fi
  return 0
}
