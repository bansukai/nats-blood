# Roadmap: parity with the Go client

The goal is to do what [nats.go](https://github.com/nats-io/nats.go) does, with an API designed for
Blood. Compared against nats.go 1.56.0 (`bb9a25c`) with Blood 0.0.25.

## API rules

These follow `blood guide style`, `naming` and `effects`.

- **Scoped connection.** `nats.connect(config) { conn => ... }` runs the background I/O task for
  exactly as long as the block. There is no connection to forget to close.
- **Loops, not stored callbacks.** Blood can't store a closure that captures variables. A
  subscription is something you read from; handlers are blocks passed to a call that runs them.
- **Events are data.** Go's disconnect, reconnect, error and lame-duck handlers become one
  `Event` enum read from the connection.
- **One `Config`, small `Options`.** Struct fields with defaults replace Go's 50-odd option functions.
- **`std.time.Duration` for time**, not milliseconds in a `u64`.
- **`try_next` never waits**; `next` does. Typed errors in `fails`, and `needs` for every service.

A sketch, not final:

```rust
nats.connect(nats.Config { servers: ["nats://127.0.0.1:4222"] }) { conn =>
    try {
        let sub = conn.subscribe("orders.*")?
        conn.publish("orders.new", "42")?
        let msg = sub.next(std.time.seconds(1))?
        msg.text()
    }
}?
```

## Design: one task owns the socket

The I/O task alone reads and writes the socket. Other tasks queue commands and wake it, so any
number of them can share a connection, writes are batched, and PINGs are answered without help.

A throwaway prototype against NATS 2.15 confirmed this: two tasks published 100,000 messages through
one connection in about 35 ms, and a failing block still stopped the I/O task. It also found one
limit: in Blood 0.0.25 a function that uses tasks can't forward its block's failure with `?`, so
the block returns a `Result`.

This replaces today's `Client`. The protocol code and its tests stay.

## Phases

Each phase ends usable, tested in memory and against real servers.

| # | Phase | Contents |
|---|---|---|
| 0 | Core protocol (**done**) | Publish, subscribe, queue groups, headers, request/reply, user/password and token login |
| 1 | Shared connection | I/O task, sharing between tasks, keep-alive pings, batched writes, flush, drain, auto-unsubscribe, pending limits, statistics, round-trip time, many requests at once |
| 2 | Staying connected | Server lists and discovery, backoff with jitter, restored subscriptions, buffering while offline, retry on first connect, lame-duck and other events, forced reconnect |
| 3 | Security | TLS 1.3, TLS-first handshake, custom roots, NKEY, JWT and `.creds` files |
| 4 | JetStream | Stream and consumer management, publish with acks (one at a time or many), pull consumers (fetch, continuous), all ack types, ordered and push consumers |
| 5 | Key-value | Get, put, create, update, delete, purge, history, watch, keys, TTLs |
| 6 | Object store | Chunked put and get, digests, links, metadata, watch, seal |
| 7 | Services | The `micro` framework: endpoints, groups, discovery, stats |
| 8 | WebSocket | `ws://` and `wss://`, compression, custom headers, proxy path |

Phases 5 and 6 build on 4. Phase 7 needs only 1. Phase 3 can move earlier if you need a hosted
service.

## What can't match Go yet

- **TLS client certificates and TLS 1.2.** Blood's TLS supports neither. Servers that need them stay
  out of reach until it does. It is also unaudited, so don't rely on it in production.
- **Stored message handlers**, as above. The same work is done with a loop or a scoped block.

Left out on purpose: Go's deprecated `EncodedConn`, the old JetStream API and the old request style
(nats.go has newer replacements), and Go-only hooks such as in-process servers and custom dialers.

## Testing

nats.go has about 755 tests. They are the checklist for behaviour: each phase ports the cases that
apply. Reconnect and timing logic is tested in memory with a simulated network and clock, and every
phase also runs against real servers, checked with the official `nats` tool.
