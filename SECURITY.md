# Security

## Reporting a vulnerability

Please don't open a public issue. Use GitHub's
[private report](https://github.com/bansukai/nats-blood/security/advisories/new) instead: only the
maintainers can see it.

Helpful to include:

- what an attacker can do, and what they need for it, such as access to the network, the server or an
  account on it
- the smallest program or steps that show it
- versions of this library, Blood and the NATS server

Please remove real passwords, tokens and NKEY seeds first. This is a volunteer project, so there is no
guaranteed response time and no bounty. You will be credited in the advisory unless you prefer not to be.

## Supported versions

Until version 1.0, only the newest state of `main` gets fixes.

## Known limits

- **Blood's TLS and cryptography have not been audited**, and its authors advise against using them in
  production. This library depends on both. Report problems in them to
  [Blood](https://github.com/anomalyco/blood).
- Without TLS, passwords, tokens and messages are sent as plain text.

Problems in the NATS server itself belong to the
[NATS project](https://github.com/nats-io/nats-server/security).
