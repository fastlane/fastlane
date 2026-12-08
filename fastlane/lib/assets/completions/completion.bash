#!/bin/bash

_fastlane_complete() {
  COMPREPLY=()
  local word="${COMP_WORDS[COMP_CWORD]}"
  local completions=""
  local dir file imported_file completion
  local imported_files=("Fastfile")

  # look for Fastfile either in this directory or fastlane/ then grab the lane names
  if [[ -e "Fastfile" ]]; then
    dir="."
  elif [[ -e "fastlane/Fastfile" ]]; then
    dir="fastlane"
  elif [[ -e ".fastlane/Fastfile" ]]; then
    dir=".fastlane"
  else
    return 1
  fi
  # add the files the Fastfile imports with import("...") or import('...')
  while IFS= read -r imported_file; do imported_files+=("$imported_file"); done < <(sed -En "s/^[ 	]*import\([\"']([^\"']+)[\"']\)[ 	]*$/\1/p" "$dir/Fastfile")
  for file in "${imported_files[@]}"; do
    if [[ -f "$dir/$file" ]]; then
      # parse 'beta' out of 'lane :beta do', etc
      completions="${completions:+$completions }$(sed -En 's/^[ 	]*lane +:([^ 	]+).*$/\1/p' "$dir/$file")"
    fi
  done
  completions="$completions update_fastlane"

  # mapfile is bash 4+; macOS ships bash 3.2
  while IFS= read -r completion; do COMPREPLY+=("$completion"); done < <(compgen -W "$completions" -- "$word")
}

