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
refused tag_without_a_place 'Table `task`, column `state`: the tag Cancelled is missing from its union'"'"'s order.'
refused no_such_tag 'Table `task`, column `state`: Dune is given a place in a union'"'"'s order, but the union has no such tag.'
refused tag_twice 'Table `task`, column `state`: the tag Open is given two places in its union'"'"'s order.'
refused argument_tag_without_a_place 'Reducer `close_task`, argument `state`: the tag Done is missing from its union'"'"'s order.'
refused table_not_from_ctx "This count! method is being called on a value whose type doesn't have that"
refused table_not_in_db 'This record does not have a field named tallies.'
refused table_not_in_tables 'This record is missing the field: tallies'
refused table_in_two_ways 'table note is defined in two ways'
