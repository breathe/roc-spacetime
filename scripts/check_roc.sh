#!/usr/bin/env bash
# The Roc side alone: its form, its own expects, and that what must not compile does not.
set -euo pipefail
cd "$(dirname "$0")/.."

roc fmt --check platform examples tests
for module in platform/*.roc; do
  [[ $module == platform/main.roc ]] || roc test "$module"
done
for app in examples/*/main.roc; do roc check "$app"; done
for app in tests/grown/*.roc; do roc check "$app"; done

# Each says in its first comment after `Refused:` why; what it is refused with is here.
refused() { # module, message
  local said
  if said=$(roc check "tests/refused/$1.roc" 2>&1); then
    echo "tests/refused/$1.roc compiled, and must not" >&2
    exit 1
  fi
  [[ $said == *"$2"* ]] || { printf '%s\ntests/refused/%s.roc was refused for another reason than: %s\n' "$said" "$1" "$2" >&2; exit 1; }
  echo "ok    refused: $2"
}
refused no_such_column 'person has no column agee'
refused key_of_another_type "the key of person.id is not of the column's type"
refused no_such_type 'parse_dec'
refused column_without_a_place "person.columns does not say where name goes"
refused default_of_another_type "the default of person.age is not of the column's type"
refused union_without_an_order "does not say the order of its tags"
refused no_such_tag "Dune is in the order of a union's tags, and is not one of them"
