#!/usr/bin/env bash
# Optional installer for Rakuen's VS Code keybindings (settings/vscode/keybindings.json).
#
# Shows a checkbox list of the installed VS Code based editors, all unchecked.
# Up/Down (or k/j) move, Space toggles, Enter confirms, q skips. Nothing is
# installed unless the user checks at least one editor.
#
# Run it alone to test it, or let bin/install.sh source it:
#   bin/utils/vscode-keybindings.sh [--dry-run] [--list] [--editors "Cursor,VS Code"]
#
# An existing keybindings.json is copied to keybindings.json.rakuen.bak first
# (the first backup is never overwritten).
#
# Test hooks (environment): RAKUEN_VSCODE_SUPPORT_DIR (replaces
# ~/Library/Application Support), RAKUEN_MENU_INPUT (file read for key presses
# instead of /dev/tty), RAKUEN_VSCODE_KEYBINDINGS (file to install).

# Known VS Code based editors: "label|Application Support folder".
readonly VSCODE_EDITORS=(
  "VS Code|Code"
  "VS Code Insiders|Code - Insiders"
  "VSCodium|VSCodium"
  "Cursor|Cursor"
  "Windsurf|Windsurf"
  "Trae|Trae"
  "Kiro|Kiro"
  "Antigravity|Antigravity"
  "Positron|Positron"
)

VSCODE_UTILS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly VSCODE_UTILS_DIR
readonly VSCODE_SOURCE_FILE="${RAKUEN_VSCODE_KEYBINDINGS:-${VSCODE_UTILS_DIR}/../../settings/vscode/keybindings.json}"
readonly VSCODE_BACKUP_SUFFIX=".rakuen.bak"

# Parallel lists, one entry per detected editor.
EDITOR_LABELS=()
EDITOR_DIRS=()
EDITOR_SELECTED=()

vscode_support_dir() {
  printf '%s' "${RAKUEN_VSCODE_SUPPORT_DIR:-${HOME}/Library/Application Support}"
}

# Path of an editor's user keybindings file.
vscode_keybindings_path() {
  printf '%s/%s/User/keybindings.json' "$(vscode_support_dir)" "$1"
}

# Fills the editor lists with the editors that have a user settings folder.
detect_editors() {
  local entry
  local label
  local dir

  EDITOR_LABELS=()
  EDITOR_DIRS=()
  EDITOR_SELECTED=()

  for entry in "${VSCODE_EDITORS[@]}"; do
    label="${entry%%|*}"
    dir="${entry#*|}"

    if [[ -d "$(vscode_support_dir)/${dir}/User" ]]; then
      EDITOR_LABELS+=("$label")
      EDITOR_DIRS+=("$dir")
      EDITOR_SELECTED+=(0)
    fi
  done
}

# Draws the hint line and one row per editor.
render_menu() {
  local cursor="$1"
  local i
  local mark
  local pointer
  local color

  box_row "$C_DIM" "↑/↓ move · space select · enter confirm · q skip" "$BORDER"

  for ((i = 0; i < ${#EDITOR_LABELS[@]}; i++)); do
    mark=" "
    pointer=" "
    color=""

    if [[ "${EDITOR_SELECTED[$i]}" == "1" ]]; then
      mark="x"
    fi

    if ((i == cursor)); then
      pointer="›"
      color="$C_CYAN"
    fi

    box_row "$color" "${pointer} [${mark}] ${EDITOR_LABELS[$i]}" "$BORDER"
  done
}

# Interactive checkbox list. Returns 0 on Enter, 1 when skipped or the input
# ends, 2 when there is no keyboard to read.
menu_select() {
  local input="${RAKUEN_MENU_INPUT:-/dev/tty}"
  local count="${#EDITOR_LABELS[@]}"
  local cursor=0
  local key
  local seq
  local status=1

  if ! exec 3< "$input" 2> /dev/null; then
    return 2
  fi

  printf '\033[?25l'
  render_menu "$cursor"

  while IFS= read -rsn1 key <&3; do
    case "$key" in
      $'\033')
        seq=""
        IFS= read -rsn2 -t 1 seq <&3 || true

        case "$seq" in
          "[A")
            key="k"
            ;;
          "[B")
            key="j"
            ;;
        esac
        ;;
    esac

    case "$key" in
      k)
        cursor=$(((cursor + count - 1) % count))
        ;;
      j)
        cursor=$(((cursor + 1) % count))
        ;;
      " ")
        if [[ "${EDITOR_SELECTED[$cursor]}" == "1" ]]; then
          EDITOR_SELECTED[cursor]=0
        else
          EDITOR_SELECTED[cursor]=1
        fi
        ;;
      "")
        status=0
        break
        ;;
      q)
        break
        ;;
    esac

    printf '\033[%dA' "$((count + 1))"
    render_menu "$cursor"
  done

  printf '\033[?25h'
  exec 3<&-

  return "$status"
}

# Marks editors from a comma separated list of labels. Names that match no
# detected editor are left in UNKNOWN_EDITORS (no subshell, so the marks stay).
UNKNOWN_EDITORS=""

select_editors_by_name() {
  local names="$1"
  local name
  local i
  local found

  UNKNOWN_EDITORS=""

  while IFS= read -r name; do
    found=0

    for ((i = 0; i < ${#EDITOR_LABELS[@]}; i++)); do
      if [[ "${EDITOR_LABELS[$i]}" == "$name" ]]; then
        EDITOR_SELECTED[i]=1
        found=1
      fi
    done

    if ((!found)); then
      UNKNOWN_EDITORS+="${UNKNOWN_EDITORS:+, }${name}"
    fi
  done < <(printf '%s\n' "${names//,/$'\n'}")
}

# Copies the keybindings into one editor, backing up what is there.
install_keybindings_into() {
  local label="$1"
  local dir="$2"
  local dry_run="$3"
  local target
  local backup

  target="$(vscode_keybindings_path "$dir")"
  backup="${target}${VSCODE_BACKUP_SUFFIX}"

  if [[ -f "$target" ]] && cmp -s "$VSCODE_SOURCE_FILE" "$target"; then
    box_row "$C_DIM" "${label}: already up to date" "$BORDER"

    return 0
  fi

  if [[ "$dry_run" == "1" ]]; then
    box_row "$C_YELLOW" "› ${label}: would install keybindings" "$BORDER"

    return 0
  fi

  if [[ -f "$target" && ! -f "$backup" ]]; then
    if ! cp "$target" "$backup"; then
      box_row "$C_RED" "✗ ${label}: could not back up the existing file" "$BORDER"

      return 1
    fi

    box_row "$C_DIM" "${label}: backed up to keybindings.json${VSCODE_BACKUP_SUFFIX}" "$BORDER"
  fi

  if cp "$VSCODE_SOURCE_FILE" "$target"; then
    box_row "$C_GREEN" "✓ ${label}: keybindings installed" "$BORDER"
  else
    box_row "$C_RED" "✗ ${label}: could not write ${target}" "$BORDER"

    return 1
  fi
}

# Whole optional step. Arguments: dry_run (0/1) and an optional comma separated
# editor list that skips the menu. Expects a box section to be open.
vscode_keybindings_run() {
  local dry_run="${1:-0}"
  local names="${2:-}"
  local status=0
  local installed=0
  local i

  if [[ ! -f "$VSCODE_SOURCE_FILE" ]]; then
    box_row "$C_RED" "✗ Missing ${VSCODE_SOURCE_FILE}" "$BORDER"

    return 1
  fi

  detect_editors

  if ((${#EDITOR_LABELS[@]} == 0)); then
    box_row "$C_DIM" "No VS Code based editor found, skipping" "$BORDER"

    return 0
  fi

  if [[ -n "$names" ]]; then
    select_editors_by_name "$names"

    if [[ -n "$UNKNOWN_EDITORS" ]]; then
      box_row "$C_YELLOW" "› Not found: ${UNKNOWN_EDITORS}" "$BORDER"
    fi
  else
    menu_select || status=$?

    if ((status == 2)); then
      box_row "$C_DIM" "No terminal to ask on, skipping VS Code keybindings" "$BORDER"

      return 0
    fi

    if ((status != 0)); then
      box_row "$C_DIM" "Skipped VS Code keybindings" "$BORDER"

      return 0
    fi
  fi

  for ((i = 0; i < ${#EDITOR_LABELS[@]}; i++)); do
    if [[ "${EDITOR_SELECTED[$i]}" == "1" ]]; then
      installed=1
      install_keybindings_into "${EDITOR_LABELS[$i]}" "${EDITOR_DIRS[$i]}" "$dry_run" || status=1
    fi
  done

  if ((!installed)); then
    box_row "$C_DIM" "Nothing selected, skipped VS Code keybindings" "$BORDER"
  fi

  return "$status"
}

vscode_keybindings_usage() {
  printf 'Usage: vscode-keybindings.sh [--dry-run] [--list] [--editors "Cursor,VS Code"]\n'
}

vscode_keybindings_main() {
  local dry_run=0
  local names=""
  local list=0

  while (($# > 0)); do
    case "$1" in
      -n | --dry-run)
        dry_run=1
        ;;
      --list)
        list=1
        ;;
      --editors)
        names="${2:-}"
        shift
        ;;
      -h | --help)
        vscode_keybindings_usage
        exit 0
        ;;
      *)
        vscode_keybindings_usage >&2
        exit 1
        ;;
    esac
    shift
  done

  choose_box_width 68
  section_open "VS Code Keybindings" "$C_CYAN"

  if ((list)); then
    local i

    detect_editors

    for ((i = 0; i < ${#EDITOR_LABELS[@]}; i++)); do
      box_row "" "${EDITOR_LABELS[$i]}" "$BORDER"
    done

    section_close
    exit 0
  fi

  vscode_keybindings_run "$dry_run" "$names" || {
    section_close
    exit 1
  }

  section_close
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  set -euo pipefail

  # shellcheck source-path=SCRIPTDIR
  # shellcheck source=box-ui.sh
  source "${VSCODE_UTILS_DIR}/box-ui.sh"

  vscode_keybindings_main "$@"
fi
