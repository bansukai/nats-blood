# Contributing

Bug reports, fixes, documentation and ideas are all welcome. By taking part you agree to the
[code of conduct](CODE_OF_CONDUCT.md). Please report security problems [in private](SECURITY.md), not
as an issue.

## Before you start

- **Small fixes:** just open a pull request.
- **New features and API changes:** open an issue first, so that we can agree on the design before you
  spend time on it. [ROADMAP.md](ROADMAP.md) lists what is missing and why.

The goal is to do what [nats.go](https://github.com/nats-io/nats.go) does, with an API that suits
Blood rather than a copy of Go's. Where behaviour is unclear, nats.go and the NATS server decide.

## Setting up

You need [Blood](https://github.com/anomalyco/blood) 0.0.25 with Clang 16 or newer, and Docker for the
checks against real servers. `blood guide` explains the language, and `blood guide std` its standard
library. Then download the TLS package that this library uses, which is only needed once:

```sh
blood pkg fetch
```

## Checking a change

These need no NATS server:

```sh
blood check && blood lint
blood test
```

If you touch connections, JetStream or the stores, also run the checks against real servers. They start
temporary containers and take about a minute:

```sh
examples/regressions.sh             # NATS=2.11 in front chooses another server version
```

The [README](README.md#develop) shows how to run the other examples.

## What a change should have

- **A test that fails without it.** Most tests use a simulated network, see
  [regression_tests.blood](regression_tests.blood). What only a real server can show belongs in
  [examples/regressions.blood](examples/regressions.blood) or a similar program.
- **Documentation** for everything `pub`, and the README if users will notice the change.
- **No surprises from the network.** Whatever a server or another client sends may be wrong, huge or
  hostile, so it must lead to an error, never to a crash or endless waiting.
- **One topic per pull request.**

Commit messages follow [Conventional Commits](https://www.conventionalcommits.org), such as
`fix: keep the order of headers` or `feat!: rename Config.url`, where `!` marks a breaking change.

## License

Contributions are under the [Apache License 2.0](LICENSE), like the rest of the project.
