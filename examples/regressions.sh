#!/bin/bash
# regressions.sh: runs the checks in regressions.blood and js_regressions.blood against temporary NATS
# servers in Docker. Takes about a minute. Fails if any of them does.
cd "$(dirname "$0")/.." || exit 1
D=$(mktemp -d); chmod 755 "$D"; V=${NATS:-2.15}; P=blood-nats-regr
blood build examples.regressions.main -o "$D/f" >"$D/b1" 2>&1; blood build examples.reconnect.main -o "$D/r" >"$D/b2" 2>&1
blood build examples.js_regressions.main -o "$D/j" >"$D/b3" 2>&1
[ -x "$D/f" ] && [ -x "$D/r" ] && [ -x "$D/j" ] || { cat "$D/b1" "$D/b2" "$D/b3"; exit 1; }
printf 'max_payload: 67108864\nmax_pending: 134217728\nwebsocket { port: 8080, no_tls: true }\n' >"$D/web.conf"
echo 'max_subscriptions: 10' >"$D/limit.conf"
cat >"$D/users.conf" <<X
jetstream {}
accounts { A { jetstream: enabled, users: [ {user: admin, password: pw},
  {user: some, password: pw, permissions: {publish: {deny: ["\$JS.API.STREAM.PURGE.>", "\$O.blood_f.M.YQ==", "\$O.blood_f.M.Yw=="]}}},
  {user: few, password: pw, permissions: {publish: {deny: ["\$JS.API.STREAM.INFO.BLOOD_F_ORD", "\$O.blood_g.M.eA=="]}}},
  {user: blind, password: pw, permissions: {publish: {deny: ["\$JS.API.DIRECT.GET.>", "\$JS.API.STREAM.MSG.GET.>"]}}},
  {user: direct, password: pw, permissions: {publish: {deny: ["\$JS.API.STREAM.MSG.GET.>"]}}} ] } }
X
stop(){ docker rm -f $P-js $P-limit $P-users $P-web $P-1 $P-2 >/dev/null 2>&1; docker network rm $P >/dev/null 2>&1; rm -f "$D"/*; rmdir "$D"; }
trap stop EXIT
up(){ for _ in $(seq 80); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return; sleep .1; done; }
docker network create $P >/dev/null
docker run -d --name $P-js -p 127.0.0.1:14300:4222 nats:$V -js >/dev/null
docker run -d --name $P-limit -v "$D:/c:ro" -p 127.0.0.1:14301:4222 nats:$V -c /c/limit.conf >/dev/null
docker run -d --name $P-users -v "$D:/c:ro" -p 127.0.0.1:14302:4222 nats:$V -c /c/users.conf >/dev/null
docker run -d --name $P-web -v "$D:/c:ro" -p 127.0.0.1:14303:8080 nats:$V -c /c/web.conf >/dev/null
for n in 1 2; do docker run -d --name $P-$n --network $P -p 127.0.0.1:1431$n:1431$n nats:$V -p 1431$n --user user --pass pw \
  --client_advertise 127.0.0.1:1431$n --cluster_name c --cluster nats://0.0.0.0:6222 --routes nats://$P-1:6222,nats://$P-2:6222 >/dev/null; done
for p in 14300 14301 14302 14303 14311 14312; do up $p; done; sleep 1.5
U=nats://127.0.0.1:14300
run(){ local name=$1; shift; timeout 40 "$@" >"$D/$name.out" 2>&1; echo "exit $?" >>"$D/$name.out"; }
# A message that other clients could send, as raw protocol: BLOCK SUBJECT PAYLOAD.
raw(){ local n; n=$(printf "$1" | wc -c); exec 4<>/dev/tcp/127.0.0.1/14300
  { printf 'CONNECT {"headers":true,"verbose":false}\r\n'; printf 'HPUB %s %s %s\r\n' "$2" "$n" $((n + ${#3})); printf "$1"; printf '%s\r\nPING\r\n' "$3"; } >&4; sleep .3; exec 4>&-; }
odd(){ (run "$1" "$D/f" $U listen) & sleep 1; raw "$2" odd x; wait; }
# Runs a check and, once it is ready, sends such a message: CHECK BLOCK SUBJECT PAYLOAD.
tricked(){ (run "$1" "$D/j" $U "$1") & for _ in $(seq 50); do grep -q ready "$D/$1.out" 2>/dev/null && break; sleep .1; done; sleep .3; raw "$2" "$3" "$4"; wait; }
login(){ (run cluster "$D/r" nats://user:pw@127.0.0.1:14311 8) & sleep 2; docker stop -t 1 $P-1 >/dev/null; wait; }
for c in ordered-new max-bytes refuse ping-zero; do run $c "$D/f" $U $c & done
run sub-limit "$D/f" nats://127.0.0.1:14301 sub-limit nats://127.0.0.1:14300 &
run denied "$D/f" nats://few:pw@127.0.0.1:14302 denied nats://admin:pw@127.0.0.1:14302 &
run rename "$D/f" nats://some:pw@127.0.0.1:14302 rename nats://admin:pw@127.0.0.1:14302 &
run big "$D/j" ws://127.0.0.1:14303 big &
run no-lookup "$D/j" nats://blind:pw@127.0.0.1:14302 no-lookup &
run direct-only "$D/j" nats://direct:pw@127.0.0.1:14302 direct-only &
run drain-full "$D/f" $U drain-full &
tricked pin-hidden 'NATS/1.0\r\nNats-Pin-Id: forged\r\nX: abcd' BLOOD_R8.a x &
tricked forged-flow 'NATS/1.0 100 Idle Heartbeat\r\nNats-Consumer-Stalled: $JS.API.STREAM.DELETE.BLOOD_R_PRECIOUS\r\n\r\n' blood_r9_out &
tricked wild-key 'NATS/1.0\r\nKV-Operation: DEL\r\n\r\n' '$KV.blood_r_any.>' &
for c in renamed renames push-shared overlap no-direct copied caught-up caught-up-objects short-wait pinned padded silent short-ttl wildcard pin-expiry forged-pin reborn resumed restored impostor full-bucket pin-flood pin-tasks; do run $c "$D/j" $U $c & done
login &
odd bad-header 'NATS/1.0\r\nk: \xff\r\n\r\n'
odd odd-status 'NATS/1.0 ab\xc3\xa9\r\n\r\n'
wait
for c in race-meta race-rename mixed-2 mixed-3; do run $c "$D/j" $U $c & done; wait
# These depend on load, so each runs alone.
run endpoints "$D/f" $U endpoints
run starve "$D/f" $U starve
run ask-busy "$D/f" $U ask-busy
run crowd "$D/j" $U crowd
bad=0
for f in "$D"/*.out; do echo "== $(basename "$f" .out)"; grep -v "^  #" "$f" | cut -c1-600; grep -q "^FAILED" "$f" && bad=1; grep -q "^exit 0" "$f" || bad=1; done
[ $bad = 0 ] && echo "all good" || { echo "some checks failed"; exit 1; }
