# shellcheck shell=bash
# File steps of install.sh: messages, links, JSON merges and the copy that stays.
# Reads HERE, ROOT, DRY_RUN, CLAUDE_DIR and OPENCODE_DIR from it.

say() { printf '==> %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}
# note TEXT: something the user should know; shown with the plan, not a second time.
note() { if [[ $DRY_RUN == 1 ]]; then printf 'note: %s\n' "$*"; fi; }
run() {
    if [[ $DRY_RUN == 1 ]]; then printf '+ %s\n' "$*"; else "$@"; fi
}
has() { command -v "$1" >/dev/null; }

package_version() { jq -r .version "$HERE/package.json"; }

# is_own_link LINK: LINK was made by this installer, or by the dotfiles it comes from.
is_own_link() {
    local target
    target=$(readlink "$1")
    [[ $target == "$OPENCODE_DIR/AGENTS.md" || $target == "$CLAUDE_DIR/CLAUDE.md" ||
        $target =~ harness[^/]*/(AGENTS\.md|skills/commit-style)$ ]]
}

# set_aside DEST: free the path DEST. What was there is kept once as DEST.pre-harness.
# A link holds no content, so one of ours, or one with the backup taken, is only removed.
set_aside() {
    local dest=$1 kept=$1.pre-harness has_backup=0
    if [[ ! -e $dest && ! -L $dest ]]; then return 0; fi
    if [[ -e $kept || -L $kept ]]; then has_backup=1; fi
    if [[ -L $dest ]] && { [[ $has_backup == 1 ]] || is_own_link "$dest"; }; then
        note "$dest pointed to $(readlink "$dest")"
        run rm "$dest"
        return 0
    fi
    if [[ $has_backup == 1 ]]; then
        die "$dest is in the way and $kept already exists; move one of them by hand"
    fi
    run mv "$dest" "$kept"
}

# link SRC DEST: point DEST at SRC.
link() {
    local src=$1 dest=$2
    if [[ -L $dest && $(readlink "$dest") == "$src" ]]; then return 0; fi
    if [[ ! -L $dest && $dest -ef $src ]]; then return 0; fi # SRC is the file already in place
    set_aside "$dest"
    if [[ ! -d $(dirname "$dest") ]]; then run mkdir -p "$(dirname "$dest")"; fi
    run ln -s "$src" "$dest"
}

# json_lines: the JSON on stdin as sorted lines, one per value or list entry.
json_lines() {
    # shellcheck disable=SC2016 # $p and $k are jq's
    jq -r 'def lines($p):
            if type == "object" then to_entries[] | .key as $k | .value | lines($p + [$k])
            elif type == "array" then .[] | "\($p | join(".")): \(tojson)"
            else "\($p | join(".")) = \(tojson)" end;
        lines([])' | sort
}

# json_changes OLD NEW: only the values that differ, so no other setting is printed.
json_changes() {
    diff <(json_lines <<<"$1") <(json_lines <<<"$2") | sed -n 's/^< /    - /p; s/^> /    + /p' || true
}

# backup_once FILE: keep a copy as FILE.pre-harness, unless there is one already.
backup_once() {
    if [[ -e $1 && ! -e $1.pre-harness ]]; then cp -pL "$1" "$1.pre-harness"; fi
}

# replace_content FILE TEXT: write FILE in one move. Its permissions stay, and when FILE is
# a link (settings kept in some dotfiles) the file it points to is the one written.
replace_content() {
    local target
    mkdir -p "$(dirname "$1")"
    target=$(readlink -f "$1")
    if [[ -e $target ]]; then cp -p "$target" "$target.tmp"; fi
    printf '%s\n' "$2" >"$target.tmp"
    mv "$target.tmp" "$target"
}

# merge_json FILE WHAT JQ_ARGS...: run a jq filter over FILE ({} when absent or empty) and
# write the result only when it differs. The old FILE is kept once as FILE.pre-harness.
merge_json() {
    local file=$1 what=$2 current='{}' new
    shift 2
    if [[ -s $file ]]; then current=$(cat "$file"); fi
    new=$(jq "$@" <<<"$current") || die "cannot edit $file: expected a plain JSON object of settings"
    # quoted: unquoted, the right side of == is a glob and JSON brackets never match
    if [[ "$(jq -S . <<<"$current")" == "$(jq -S . <<<"$new")" ]]; then return 0; fi
    if [[ $DRY_RUN == 1 ]]; then
        printf '+ %s in %s\n' "$what" "$file"
        json_changes "$current" "$new"
        return 0
    fi
    backup_once "$file"
    replace_content "$file" "$new"
}

ECO=token-eco # the crate

# same_files A B: both folders hold the same files, token-eco's build output aside.
same_files() {
    [[ -d $2 ]] && diff -rq -x bin -x target -x .crates.toml -x .crates2.json "$1" "$2" >/dev/null
}

# same_program A B: token-eco's Rust source is the same in both folders.
same_program() {
    local part
    for part in src Cargo.toml Cargo.lock; do
        diff -rq "$1/$ECO/$part" "$2/$ECO/$part" >/dev/null 2>&1 || return 1
    done
}

# drop_stale_program: in a clone, a pull can change token-eco's source after its program was
# built. The plugin builds only a missing program, so an outdated one is removed.
drop_stale_program() {
    local program=$ROOT/$ECO/bin/token-eco
    if [[ ! -e $HERE/.git || ! -e $program ]]; then return 0; fi
    if [[ -z $(find "$ROOT/$ECO/src" "$ROOT/$ECO"/Cargo.* -newer "$program") ]]; then return 0; fi
    run rm "$program"
}

# copy_files: put HERE's files in ROOT in one move, with token-eco's built program when
# its source did not change (else the plugin builds it again).
copy_files() {
    rm -rf "$ROOT.new" "$ROOT.old"
    mkdir -p "$(dirname "$ROOT")"
    cp -R "$HERE" "$ROOT.new"
    if [[ -d $ROOT/$ECO/bin ]] && same_program "$HERE" "$ROOT"; then
        cp -Rp "$ROOT/$ECO/bin" "$ROOT.new/$ECO/bin"
    fi
    if [[ -e $ROOT ]]; then mv "$ROOT" "$ROOT.old"; fi
    mv "$ROOT.new" "$ROOT"
    rm -rf "$ROOT.old"
}

# place_files: make ROOT hold the files every link and setting will point to.
place_files() {
    if [[ $ROOT == "$HERE" ]]; then
        drop_stale_program
        return 0
    fi
    if same_files "$HERE" "$ROOT"; then return 0; fi
    if [[ -e $ROOT && $(jq -r .name "$ROOT/package.json" 2>/dev/null) != klock-harness ]]; then
        die "$ROOT exists and is not a copy of klock-harness; move it and run again"
    fi
    if [[ $DRY_RUN == 1 ]]; then
        printf '+ copy klock-harness %s to %s\n' "$(package_version)" "$ROOT"
        return 0
    fi
    copy_files
}
