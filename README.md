<img src="assets/logo.svg" alt="" width="128">

# NATS client for Blood

A [NATS](https://nats.io) client in pure Blood: publish, subscribe, wildcards, queue groups, headers,
request/reply, JetStream, key-value and object stores, and services, over one connection that any
number of tasks can share, using TCP, TLS or WebSocket. Tested with Blood 0.0.25 and NATS server 2.11
and 2.15. [ROADMAP.md](ROADMAP.md) lists what can't match the Go client yet.

```rust
priv fn work(conn: nats.Conn) -> str fails { nats.Error } {
    let sub = conn.subscribe("orders.*")?
    defer conn.unsubscribe(move sub)
    conn.publish("orders.new", "42")?
    let msg = sub.next_timeout(std.time.seconds(1))?

    let answer = conn.request("svc.price", "apple", std.time.seconds(2))?
    answer.text() ?? ""
}

let config = nats.Config.from_url("nats://user:password@127.0.0.1:4222")?
let result: Result<str, nats.Error> = nats.connect(config) { conn => try work(conn) }?
```

The connection lives as long as the `connect` block. A background task sends, receives and answers
the server's keep-alive PINGs; when the block ends it sends what is still queued and disconnects.
The program must provide tasks, for example `provide { std.tasks.PoolTasks } { ... }`; see
[examples/hello.blood](examples/hello.blood).

| Call | Does |
|---|---|
| `conn.publish`, `conn.respond` | Queues a message; answers a request. `PublishOptions` adds headers and a reply subject. |
| `conn.subscribe`, `conn.unsubscribe` | `SubscribeOptions` sets a queue group, a message limit and how much to keep unread. |
| `sub.next`, `sub.next_timeout`, `sub.try_next` | Waits; waits up to a limit; only checks. `next` returns `.None` once the subscription has ended. |
| `conn.request` | Sends a request and waits for one reply. |
| `conn.flush`, `conn.rtt` | Waits until the server has processed everything queued so far; times a round trip. |
| `conn.drain`, `conn.drain_subscription` | Ends all subscriptions, or one, without losing messages already sent to them. |
| `conn.next_event`, `conn.try_next_event` | Lost and new connections, server errors, slow subscriptions, shutdown notices. |
| `conn.reconnect`, `conn.server` | Moves to another server now; shows the current one. |
| `conn.stats`, `conn.server_info`, `conn.status`, `sub.len`, `sub.dropped` | Looking at the state. |

## Know before using it

- **The block returns a `Result`.** Blood 0.0.25 can't forward a failure out of a block that runs
  tasks, so use `try` inside and `?` on the result, as above.
- **`publish` only queues.** Call `flush` to know the server has the message. If 8 MiB is waiting to
  be sent, `publish` waits for room.
- **Refused publishes and subscribes are events.** The server reports them later, as
  `Event.ServerError`, and the connection stays open.
- **Slow readers lose messages.** Each subscription keeps up to 65,536 unread messages or 64 MiB,
  then drops new ones, counts them in `sub.dropped()` and sends `Event.SlowConsumer`.
- **A lost connection comes back.** Subscriptions are restored and publishes still in the queue are
  sent, but messages on their way at that moment can be lost, as with any core NATS client. While
  offline, `publish` queues up to 8 MiB and then fails with `Error.Disconnected`. After 60 failed
  attempts per server, everything ends with the last error.

`Config.from_url` takes several URLs separated by commas, and other members of a cluster are found
automatically.

## Encryption and login

A `tls://` URL, `TlsConfig.required` or a server that insists turns on TLS, checked against the
system's trusted certificates or the ones you give in `TlsConfig.roots`, which also requires TLS. For
NKEY and JWT logins, read the file and pass its text on:

```rust
let config = nats.Config.from_url("tls://nats.example.com")?
config.creds = .Some(nats.Creds.parse(std.sys.Fs.read_text("user.creds")?)?)
```

When a JWT is about to expire, `conn.set_creds` replaces it for the next login.

- **Blood's TLS has not been audited.** Its authors say not to rely on it in production yet.
- If a connection switches to TLS after the server's greeting, other cluster members are only found
  with NATS 2.12 or newer: the list in the greeting could be forged.
- TLS 1.3 only, and no client certificates: Blood supports neither TLS 1.2 nor the latter.
- Don't count on the server to insist: with a `nats://` URL, somebody on the way can remove that from
  its greeting, and then passwords go out in plain text. `tls://` always encrypts.
- Without TLS, passwords and tokens are sent as plain text. NKEY secrets never leave the program.

## WebSocket

`ws://` and `wss://` URLs go through a WebSocket, for networks that only let HTTP pass. The port is 80
or 443 unless given, and a path and query are kept. `Config.web` has the rest:

```rust
let config = nats.Config.from_url("wss://example.com/nats")?
config.web = nats.WebConfig { compression: true, headers: [nats.Header { name: "Authorization", value: "Bearer ..." }] }
```

`conn.set_web_headers` replaces the headers for the next connection. The server needs a `websocket`
section in its configuration, with `compression: true` to compress. NATS login works as usual. If
its `max_pending` is over 128 MiB, raise `WebConfig.max_compressed` too.

## JetStream

`conn.jetstream()` gives access to stored messages. The server must run with `-js`.

```rust
priv fn orders(conn: nats.Conn) needs { std.sys.Clock } fails { nats.Error } {
    let js = conn.jetstream()
    let _ = js.create_stream(nats.StreamConfig { name: "ORDERS", subjects: ["orders.>"] })?
    let _ = js.publish("orders.new", "42", nats.StoreOptions { id: "order-42" })?

    let _ = js.create_consumer("ORDERS", nats.ConsumerConfig { name: "billing", durable: true })?
    for msg in js.fetch("ORDERS", "billing", 10)? { js.ack(msg)? }
}
```

| Call | Does |
|---|---|
| `js.publish` | Stores a message and waits for the confirmation. `StoreOptions` has ids against duplicates, expected positions, lifetimes and schedules. |
| `js.start_publish`, `js.finish_publishes` | Has many publishes under way at once, which is much faster. |
| `js.create_stream`, `js.create_consumer` and others | Create, update, inspect, list and delete streams and consumers; purge, pause, reset. |
| `js.fetch` | Reads a batch of messages. |
| `js.consume` | Reads without end, asking for more ahead of time. |
| `js.ordered` | Reads a stream in order, without gaps or acks, starting over by itself if something gets lost. |
| `js.push` | Reads a push consumer. |
| `js.ack`, `js.ack_confirmed`, `js.nak`, `js.in_progress`, `js.term` | Answers a message. `msg.info()` tells where it came from. |
| `js.get_msg`, `js.delete_msg` | Reads or deletes a single message by position or subject. |

- **Finish readers.** `consume`, `ordered` and `push` return something to `stop`; the compiler
  complains if a path forgets it.
- **A lost connection doesn't lose messages**, as readers continue by themselves. `js.publish` can
  fail meanwhile; give the message an `id` and publish it again.
- **Unacknowledged messages come back** after `ConsumerConfig.ack_wait`, so handling one twice must be
  harmless.

## Key-value and object stores

```rust
let js = conn.jetstream()
let kv = js.create_key_value(nats.KeyValueConfig { bucket: "settings", history: 5 })?
let revision = kv.put("color", "blue")?
let _ = kv.update("color", "red", revision)?     // fails if somebody else changed it
if kv.get("color")? is .Some(entry) { ... }      // .None if there is no such key

let files = js.create_object_store(nats.ObjectStoreConfig { bucket: "files" })?
let _ = files.put_file("report", "report.pdf")?
let data = files.get("report")?
```

- **Key-value:** also `create`, `delete`, `purge`, `keys`, `history` and `watch`, which first
  delivers what is there, then `Update.CaughtUp`, then every change.
- **Objects** can have any size. `start_put` and `open` handle them piece by piece, and reading
  checks the data against its hash. There are links, descriptions, `list`, `watch` and `seal`.
  Renaming copies the data, so a large object takes a while and needs twice the space meanwhile.
  If another client was interrupted while renaming, two names can share their data (the same `id`):
  deleting either one destroys both, so first store the data under a third name.
  Whoever may write to a bucket can also destroy what others keep there, so give strangers their own.
- **Lifetimes of single keys** need `limit_marker_ttl` on the bucket, and can't be shorter than it if
  the bucket keeps more than one revision.

Both use the same format as other NATS clients.

## Services

A service answers requests, and tools such as `nats service list` can find and monitor it.

```rust
priv fn work(service: nats.Service) needs { std.sys.Clock } fails { nats.Error } {
    while service.next() is .Some(request) {
        match request.endpoint {
            "echo" => service.respond(move request, request.msg.payload.clone())?,
            _ => service.refuse(move request, "404", "no such endpoint")?,
        }
    }
}

let config = nats.ServiceConfig { name: "demo", version: "1.0.0", endpoints: [nats.Endpoint { name: "echo" }] }
let done: Result<(), nats.Error> = conn.serve(config) { service => try work(service) }?
```

The compiler checks that every request is ended, with `respond`, `refuse` or `done`. Several tasks
can call `service.next` to handle requests at the same time, and `service.stop` ends the loop after
what has already arrived. `nats.endpoint_group` puts endpoints under a common prefix. See
[examples/service.blood](examples/service.blood).

## Develop

```sh
blood test                                   # no NATS server needed
blood check && blood lint
blood run examples.hello.main -- nats://127.0.0.1:4222
blood run examples.service.main -- nats://127.0.0.1:4222 60     # serve for a minute
blood run examples.reconnect.main -- nats://127.0.0.1:4222 30   # restart the server meanwhile
```

To test against a real server, run these in separate terminals:

```sh
docker run --rm -p 127.0.0.1:4222:4222 nats:2.15
nats reply svc.echo pong
blood run examples.integration.main -- nats://127.0.0.1:4222
```

With `-js` after `nats:2.15`, the server also suits `examples.jetstream.main`,
`examples.stores.main` and `examples.jetstream_reconnect.main`, which reads and writes while you restart the server.

It also takes `--ca FILE`, `--creds FILE`, `--nkey FILE`, `--tls-first` and `--web-compress`.

## Contributing

Help is welcome: see [CONTRIBUTING.md](CONTRIBUTING.md). Please report vulnerabilities in private, as
[SECURITY.md](SECURITY.md) describes.

## License

[Apache License 2.0](LICENSE). Copyright 2026 Rei Roldan. This is an independent client, not an
official NATS project; its behaviour follows nats.go, which has the same license.
