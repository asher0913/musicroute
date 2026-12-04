#!/bin/bash
set -euo pipefail
[[ $# == 3 && $EUID == 0 ]] || exit 2
operation="$1"
app="$2"
team="$3"
[[ "$team" =~ ^[A-Z0-9]{10}$ ]] || exit 2
driver_name=MusicRouteOutput.driver
driver_id=dev.asher0913.MusicRoute.Output
driver_root=/Library/Audio/Plug-Ins
installed="$driver_root/HAL/$driver_name"
source="$app/Contents/PlugIns/$driver_name"
requirement="=anchor apple generic and identifier \"$driver_id\" and certificate leaf[subject.OU] = \"$team\""
check_driver() {
  [[ ! -L "$1" ]] && /usr/bin/codesign --verify --deep --strict --test-requirement="$requirement" "$1"
}

if [[ -L "$installed" ]]; then
  printf '%s\n' 'The virtual audio driver path is a symbolic link.' >&2
  exit 1
fi

if [[ "$operation" == install ]]; then
  check_driver "$source"
  [[ ! -e "$installed" ]] || check_driver "$installed"
  scratch=$(/usr/bin/mktemp -d "$driver_root/.musicroute.XXXXXX")
  /usr/bin/ditto "$source" "$scratch/$driver_name"
  /usr/sbin/chown -hR root:wheel "$scratch/$driver_name"
  check_driver "$scratch/$driver_name"
  if [[ -d "$installed" ]]; then /bin/mv "$installed" "$scratch/previous.driver"; fi
  if ! /bin/mv "$scratch/$driver_name" "$installed"; then
    if [[ -d "$scratch/previous.driver" ]]; then /bin/mv "$scratch/previous.driver" "$installed"; fi
    exit 1
  fi
  if [[ -d "$scratch/previous.driver" ]]; then /bin/rm -r -- "$scratch/previous.driver"; fi
  /bin/rmdir "$scratch"
elif [[ "$operation" == remove ]]; then
  if [[ -e "$installed" ]]; then
    check_driver "$installed"
    /bin/rm -r -- "$installed"
  fi
else
  exit 2
fi
/usr/bin/killall -TERM coreaudiod 2>/dev/null || true
