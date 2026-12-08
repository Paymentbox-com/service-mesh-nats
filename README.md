# service-mesh-nats

`service-mesh-nats` holds the Service Mesh NATS API Specification and its
language specific transport implementations (Go and Ruby are currently
supported). The specification defines how a transport implements the
[Service Mesh API Specification](https://github.com/Paymentbox-com/service-mesh/tree/main/spec)
over NATS. The transports implement the contract's `Client` and `Runtime`
according to it.

- [spec](spec/): the Service Mesh NATS API Specification.
- [go](go/): the Go transport, module `github.com/Paymentbox-com/service-mesh-nats/go`, package `nats`.
- [ruby](ruby/): the Ruby transport, gem `service_mesh_nats`, module `ServiceMeshNats`.

Each directory has its own version and is released on its own. Its release
tags carry the directory's name as a prefix, such as `go/v0.9.0`. The
Development section of each directory's README covers development for that
directory's contents and releasing new versions of the specification or
transports.
