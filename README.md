# NATS client for Blood

A synchronous [NATS](https://nats.io) client in pure Blood: publish, subscribe, wildcards, queue
groups, headers and request/reply. Tested with Blood 0.0.25 and NATS server 2.11 and 2.15.

```rust
let client = nats.Client.connect_url("nats://user:password@127.0.0.1:4222")?
defer client.close()

let sub = client.subscribe("orders.*")?
client.publish("orders.new", "42")?
if client.next(sub, 1_000)? is .Some(msg) {
    // msg.subject, msg.text()?, msg.header("X-Id")
}

let answer = client.request("svc.price", "apple", 2_000)?
```

| Call | Does |
|---|---|
| `Client.connect`, `Client.connect_url` | Connects with a `Config` or a URL. A lone `token@` in the URL is a token. |
| `publish`, `publish_with_headers` | Sends a message. |
| `subscribe`, `queue_subscribe` | Starts a subscription, optionally in a queue group. |
| `next(sub, ms)` | Waits for a message. `0` only checks; `nats.FOREVER` never times out. |
| `request`, `respond` | Sends a request and waits for one reply; answers a request. |
| `flush` | Waits until the server has processed everything sent so far. |
| `unsubscribe`, `dropped`, `is_closed`, `server_info`, `close` | Housekeeping. |

## Know before using it

- **Nothing runs in the background.** The client answers the server's keep-alive PINGs only while
  `next`, `flush` or `request` is running. If you call none of them for several minutes, the server
  drops the connection. A program that only publishes should call `flush` now and then.
- **Permission errors arrive late.** The server reports a refused publish or subscribe afterwards, so
  it fails a later call with `Error.Server`. The connection stays open.
- **Slow readers lose messages.** Each subscription keeps up to 65,536 unread messages or 64 MiB,
  then drops new ones. `dropped(sub)` counts them; the limits are in `Config`.
- **One client per task.** A client can't be used by two tasks at once.

Not supported: TLS, NKEY/JWT credentials, reconnecting, clusters (only the given server is tried)
and JetStream. Passwords and tokens are sent unencrypted, so use it only on a network you trust.

## Develop

```sh
blood test                                   # in memory, no server needed
blood check && blood lint
blood run examples.hello.main -- nats://127.0.0.1:4222
```

To test against a real server, run these in separate terminals:

```sh
docker run --rm -p 127.0.0.1:4222:4222 nats:2.15
nats reply svc.echo pong
blood run examples.integration.main -- nats://127.0.0.1:4222
```
