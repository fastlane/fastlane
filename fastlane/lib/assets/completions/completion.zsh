#!/bin/zsh

_fastlane_complete() {
  local word completions dir file
  local -a imported_files
  word="$1"

  # look for Fastfile either in this directory or fastlane/ then grab the lane names
  if [[ -e "Fastfile" ]] then
    dir="."
  elif [[ -e "fastlane/Fastfile" ]] then
    dir="fastlane"
  elif [[ -e ".fastlane/Fastfile" ]] then
    dir=".fastlane"
  else
    return 1
  fi
  # add the files the Fastfile imports with import("...") or import('...')
  imported_files=("Fastfile" ${(f)"$(sed -En "s/^[ 	]*import\([\"']([^\"']+)[\"']\)[ 	]*$/\1/p" "$dir/Fastfile")"})
  for file in "${imported_files[@]}"; do
    if [[ -f "$dir/$file" ]] then
      # parse 'beta' out of 'lane :beta do', etc
      completions="${completions:+$completions }$(sed -En 's/^[ 	]*lane +:([^ 	]+).*$/\1/p' "$dir/$file")"
    fi
  done
  completions="$completions update_fastlane"

  reply=( "${=completions}" )
}

