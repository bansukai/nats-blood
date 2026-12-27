# NATS client for Blood

A [NATS](https://nats.io) client in pure Blood: publish, subscribe, wildcards, queue groups, headers
and request/reply, over one connection that any number of tasks can share. Tested with Blood 0.0.25
and NATS server 2.11 and 2.15. [ROADMAP.md](ROADMAP.md) lists what is still missing compared with the
Go client.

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
| `conn.drain` | Ends all subscriptions without losing messages already sent to them. |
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
system's trusted certificates or the ones you give in `TlsConfig.roots`. For NKEY and JWT logins,
read the file and pass its text on:

```rust
let config = nats.Config.from_url("tls://nats.example.com")?
config.creds = .Some(nats.Creds.parse(std.sys.Fs.read_text("user.creds")?)?)
```

When a JWT is about to expire, `conn.set_creds` replaces it for the next login.

- **Blood's TLS has not been audited.** Its authors say not to rely on it in production yet.
- TLS 1.3 only, and no client certificates: Blood supports neither TLS 1.2 nor the latter.
- Without TLS, passwords and tokens are sent as plain text. NKEY secrets never leave the program.

Not supported yet: JetStream.

## Develop

```sh
blood test                                   # no NATS server needed
blood check && blood lint
blood run examples.hello.main -- nats://127.0.0.1:4222
blood run examples.reconnect.main -- nats://127.0.0.1:4222 30   # restart the server meanwhile
```

To test against a real server, run these in separate terminals:

```sh
docker run --rm -p 127.0.0.1:4222:4222 nats:2.15
nats reply svc.echo pong
blood run examples.integration.main -- nats://127.0.0.1:4222
```

It also takes `--ca FILE`, `--creds FILE`, `--nkey FILE` and `--tls-first`.
