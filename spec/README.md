# Service Mesh NATS API

The Service Mesh NATS API specifies how a transport implements the
[Service Mesh API Specification](https://github.com/Paymentbox-com/service-mesh/tree/main/spec)
over NATS. Implementations in different languages that follow it read the
same settings in the same formats, put the same metadata on messages, and
deliver, acknowledge, and fail messages the same way, so services written in
any of those languages share one mesh.

This specification is compatible with the Service Mesh API Specification v0.5.1.

It covers what every implementation must do the same way. Each
implementation documents its own API names, error types, log output, and
anything else its language decides.

## Documentation

- [Subjects and Delivery](docs/subjects-and-delivery.md): how a target becomes a subject, consumer groups, handler failure, timeouts, and concurrency
- [Settings](docs/settings.md): the value formats, where each setting is read, and every configuration key and setting with its default
- [Metadata](docs/metadata.md): headers, the `Mesh-` keys a transport sets and reads, and the `Mesh-Nats-` delivery keys
- [Lifecycle](docs/lifecycle.md): the client and its connection, the runtime, starting, stopping, and the failures of each
- [JetStream](docs/jetstream.md): streams, publishing, consumers, pulling, acknowledgement, and stopping
- [Inspecting Connections, Streams, and Consumers](docs/inspecting.md): what a client and a runtime expose about their connection and JetStream state

## Implementations

- [service-mesh-nats/go](../go/): the Go implementation, package `nats`.
- [service-mesh-nats/ruby](../ruby/): the Ruby implementation, gem `service_mesh_nats`.

## Development

```
mise install
just check      # relative links and anchors in the Markdown files
just links      # every link, including external ones
```

A release is a tag. `just bump patch`, `just bump minor`, or `just bump major`
raises the version in `VERSION` and commits that file. After the commit is
pushed and passes CI, `just release` tags the commit `spec/vX.Y.Z` and pushes
the tag.
