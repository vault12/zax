# Changelog

## [4.0.1] - 2026-12-02

- Upgraded Rails to version 8.1.4.1: Rails 7.2 is out of security support and received no fixes for the November 2026 Rails advisories
- Patched vulnerable dependencies (Puma, Rack, Nokogiri, Loofah, rails-html-sanitizer, websocket-driver) and removed the unused `redis-rails` gem
- Adopted Zax Dashboard 1.0.22 (Angular 22.3, Glow 1.3.2)

## [4.0.0] - 2026-09-25

Zax 4.0 is a security hardening release driven by the 2026 annual security review, and adds a one-command deployment for custom relay nodes.

- Session handshake is now single-use: one proof of work mints exactly one session, so a client that loses the `verify_session` response must restart at `start_session` instead of retrying (breaking change for custom clients)
- Added rate limits: a relay-wide handshake ceiling (`503` on overload) and a per-sender command limit (`429` with `Retry-After`)
- Added per-sender quotas on stored messages and file bytes, uploads that never complete are reaped after a day, and the maximum file size is raised to 2 GB
- Strict validation of all client-supplied input: malformed requests get a clean `400`, and rejections a client can act on are named in the `X-Error-Details` header
- Fixed race conditions in file uploads, deletions, nonce replay checks and expiration sweeps with fully atomic Redis transactions
- Added opt-in [Sentry](https://sentry.io) reporting of severe relay errors and rejection telemetry; events carry no IPs or request bodies
- Added a step-by-step [deployment manual](DEPLOYMENT_MANUAL.md) and a one-command [installer](DEPLOYMENT_AUTOMATED.md) for clean Ubuntu hosts
- Upgraded to Ruby 3.4, Rails 7.2 and Puma 7, adopted the latest version of Zax Dashboard and refreshed other dependencies
- Many performance improvements and bug fixes

## [3.0.2] - 2025-09-25

- Upgraded Rails to the version 7.1.5.2
- Patched vulnerable dependencies

## [3.0.1] - 2024-09-23

- Upgraded Rails to version 7.0.8.4
- Added deployment instructions for a custom Zax relay node on [DigitalOcean](https://www.digitalocean.com)
- Updated to the latest versions of Zax Dashboard and refreshed other dependencies

## [3.0.0] - 2024-09-02

- Upgraded to Ruby 3.2
- Enhanced documentation and streamlined setup instructions
- Transitioned to GitHub Actions for continuous integration (CI)
- Adopted the latest versions of Zax Dashboard and updated other dependencies

## [2.2.1] - 2017-11-29

- Switched to the new version of Zax Dashboard and update dependencies

## [2.1.0] - 2017-11-29

- *h2()* hash function zero-pad prefix increased to 64 bytes to match sha256 block
- Double JSON encoding removed in file commands
- Default session timeout increased to 20 minutes
- [Glow](https://github.com/vault12/glow) now supports command line interface:

```
glow clean <relay_url> <guest_public_key>                delete all files in mailbox on the relay
glow count <relay_url> <guest_public_key> [options]      show number of pending files on the relay
glow download <relay_url> <guest_public_key> [options]   download file(s) from the relay
glow key [options]                                       show public key or h2(pk), set/update private key
glow help [cmd]                                          display help for [cmd]
```

## [2.0.0] - 2017-09-11

In Zax 2.0 we provide numerous stability and performance updates to the core codebase, and introduced new functionality of extending the Zax “dead drop” style communications to include file exchange.

- Codebase upgraded to `Ruby 2.4.1` and `Rails 5.1.3`
- New set of [commands](https://github.com/vault12/zax/wiki/Zax-2.0-File-Commands) for device-to-device exchange of large files
- Dynamic throttling option: when on, the relay session handshake “proof of work” function will grow harder with increased server load
- The companion [Glow](https://github.com/vault12/glow) library detects failing relays and will pause connecting to them for a few hours
- Restart time window: optionally config time periods when supporting services are restarting, all workers will sleep during that window
- Improvements and optimizing for multi-worker/multi-threading access to Redis
- New logging details and easier to read color-coded logs
- Many performance improvements and bug fixes