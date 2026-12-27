#!/usr/bin/env bash
# Builds the examples, publishes them to a server of their own, calls them, and holds what
# they did to what they should have. The server's data, keys and login are in a folder that
# is removed at the end. The host must be built: `scripts/build_host.sh`, or HOST names it.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ -n ${HOST:-} ]]; then
  install -d platform/targets/wasm32
  install -m644 "$HOST/lib/libhost.a" platform/targets/wasm32/libhost.a
fi
home=$(mktemp -d)
pid=
trap '[[ -z $pid ]] || { kill $pid 2>/dev/null || true; wait $pid 2>/dev/null || true; }; rm -rf "$home"' EXIT

port=${PORT:-$((20000 + RANDOM % 20000))}
server=http://127.0.0.1:$port
stdb() { spacetime --root-dir "$home/root" --config-path "$home/cli.toml" "$@"; }

for app in people chat; do
  roc build --target=wasm32 --opt=size --output="$home/$app.wasm" "examples/$app/main.roc"
done
for app in before after out_of_order tag_out_of_order; do
  roc build --target=wasm32 --opt=size --output="$home/$app.wasm" "tests/grown/$app.roc"
done

# Not by `spacetime start`, which leaves the server running when it is stopped itself.
spacetimedb-standalone start --data-dir "$home/data" --jwt-key-dir "$home/keys" --listen-addr "127.0.0.1:$port" --non-interactive >"$home/server.log" 2>&1 &
pid=$!
for _ in $(seq 100); do
  (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null && break
  kill -0 $pid 2>/dev/null || { tail -5 "$home/server.log" >&2; echo "the server did not start" >&2; exit 1; }
  sleep 0.1
done
stdb login --server-issued-login "$server" >/dev/null 2>&1

failed=0
is() { # what, wanted, got
  if [[ $3 == *"$2"* ]]; then echo "ok    $1"; else
    printf 'FAIL  %s\n  wanted: %s\n  got:    %s\n' "$1" "$2" "$3"
    failed=1
  fi
}
publish() { app=$1; stdb publish --server "$server" --bin-path "$home/$app.wasm" --yes "$app" >"$home/publish.log" 2>&1 || { cat "$home/publish.log" >&2; exit 1; }; }
sql() { stdb sql --server "$server" "$app" "$1" 2>&1; }
call() { stdb call --server "$server" "$app" "$@" 2>&1 || true; }
stranger() { stdb call --anonymous --server "$server" "$app" "$@" 2>&1 || true; }
logs() { stdb logs --server "$server" "$app" --num-lines 200 2>&1; }

publish people
# Arguments are in the alphabetical order of their names: age, then name.
call add 36 '"Ada"' >/dev/null
call add 41 '"Grace"' >/dev/null
is "rows are stored, and numbered by auto_inc" ' 36  | 1  | "Ada"' "$(sql 'SELECT age, id, name FROM person')"
is "the second has the next number" ' 41  | 2  | "Grace"' "$(sql 'SELECT age, id, name FROM person')"
call birthday 1 >/dev/null
is "a row found by its key is replaced" '37' "$(sql 'SELECT age FROM person WHERE id = 1')"
is "an Err reaches the caller" 'a person needs a name' "$(call add 1 '""')"
is "and so does one with a number in it" 'there is no person 9' "$(call birthday 9)"
call remove 2 >/dev/null
rows=$(sql 'SELECT name FROM person')
is "a row is deleted" 'only Ada' "$([[ $rows == *Ada* && $rows != *Grace* ]] && echo 'only Ada' || echo "$rows")"
is "the inserted row comes back with its number" 'added Ada as 1' "$(logs)"
call ban 1 '"spam"' >/dev/null
is "a tag and what it holds are stored" 'no birthday for who is banned: spam' "$(call birthday 1)"
call add 17 '"Bea"' >/dev/null
call add 40 '"BOT"' >/dev/null
call add 18 '"Cy"' >/dev/null
rows=$(sql 'SELECT name FROM adult')
is "a view has the rows its function is true of" 'Ada and Cy' "$([[ $rows == *Ada* && $rows == *Cy* && $rows != *Bea* && $rows != *BOT* ]] && echo 'Ada and Cy' || echo "$rows")"
call birthday 3 >/dev/null
is "and follows a row that changes" 'Bea' "$(sql 'SELECT name FROM adult')"

publish chat
is "init runs when a module is published" 'the chat is open' "$(logs)"
call set_name '"ada"' >/dev/null
# A query is a connection too, so another asks: who asks is online while asking.
is "a caller connects before it calls, and disconnects after" '(some = "ada")' "$(stdb sql --anonymous --server "$server" chat 'SELECT name FROM user WHERE online = false' 2>&1)"
is "a unique column refuses a second" 'that name is taken' "$(stranger set_name '"ada"')"
call send '["a", "b"]' '"hello"' >/dev/null
is "records and lists are stored in a row" 'text = "hello"' "$(sql 'SELECT body FROM message')"
is "an index on an identity finds its rows" 'message 1 has 2 tags; 1 by its sender, 1 in all' "$(logs)"
is "a crash is an error to the caller" 'rror' "$(call send_then_crash '"never"')"
rows=$(sql 'SELECT body FROM message')
is "and nothing it did is kept" 'undone' "$([[ $rows == *hello* && $rows != *never* ]] && echo undone || echo "$rows")"
is "a crash says why in the log" 'crashed after sending' "$(logs)"
call send '[]' '"again"' >/dev/null
is "a module works on after a crash" '2 by its sender, 2 in all' "$(logs)"
call forget_me >/dev/null
is "rows are deleted by an index" 'forgot 2 messages' "$(logs)"

# A module with rows is published again with more columns and tags.
regrow() { stdb publish --server "$server" --bin-path "$home/$1.wasm" --yes grown 2>&1 || true; }
app=grown
first=$(regrow before)
is "a module with a union in its rows is published" 'Created new database' "$first"
# The command line's JSON has a tag as `waiting`; generated clients have it as `Waiting`.
call put 1 '{"waiting": 7}' >/dev/null
call put 2 '{"open": []}' >/dev/null
call say >/dev/null
is "clients name a tag, and it is read" '1 waits 7 days' "$(logs)"
is "a tag that holds nothing too" '2 is open' "$(logs)"
is "a union in a union in a list is stored" 'moves: to wait 7, to open' "$(logs | grep moves: | sed "s/to open, to wait 7/to wait 7, to open/")"
is "rows are found by a tag" 'features: 1' "$(logs)"
is "a column that is not last is refused" 'Reordering table task' "$(regrow out_of_order)"
is "a tag that is not last is refused" 'renamed variant' "$(regrow tag_out_of_order)"
is "columns and tags at the end are not" 'Updated database' "$(regrow after)"
call put 3 '{"closed": "done"}' >/dev/null
call say >/dev/null
is "rows from before have the defaults" '1 is waiting 7 days, effort 3, asked by nobody' "$(logs)"
is "and keep the tags they had" '2 is open, effort 3, asked by nobody' "$(logs)"
is "new rows have the new tag and columns" '3 is closed as done, effort 5, asked by Ada' "$(logs)"
is "a tag deeper in a row grows as well" 'to closed as done' "$(logs | grep moves: | tail -1)"
is "and those from before are read" 'to wait 7' "$(logs | grep moves: | tail -1)"
is "rows are still found by a tag" 'features: 1' "$(logs | grep features: | tail -1)"

if ((failed)); then logs; exit 1; fi
