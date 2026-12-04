# Inspecting Connections, Streams, and Consumers

A client and a runtime give access to their NATS connection and their
JetStream state outside a handler. This page lists what each exposes. Each
implementation documents the names and types it uses.

## The Client

A client exposes:

- Its NATS connection.
- The JetStream context it publishes with.
- The stream a target's `stream` setting names, or nothing when the target
  has no `stream`, which is so for every route target.

The stream a client gives for a target is the one a publish to that target
uses.

The connection is the one the client and its runtime use. Closing or draining
it directly ends the client, and the subscriptions and consumers of a runtime
built from the client. A request or publish then fails with the NATS client
library's error.

## The Runtime

While it is running, a runtime exposes a receiver for each target it serves,
standing for the target's endpoint or subscriber. When the runtime is not
running, or serves nothing on the target, it gives no receiver.

A receiver exposes:

- Its target.
- Its consumer group, after the runtime's `deployment_group` is applied to
  an empty one.
- The stream its settings name, or nothing when they have no `stream`, which
  is so for every endpoint.
- The consumer it pulls from, or nothing when its settings have no `stream`.

A receiver's stream comes from its own settings, so it is the stream the
subscriber consumes, which can differ from the stream the client gives for
the same target.

A `none` consumer has a new name at each start, so the receiver is the only
way to reach it. For an ordered consumer, the receiver gives the consumer the
runtime is using at that moment, including one that replaced an earlier one.

## Waiting for a Stream to Be Handled

A process that handles everything already in a stream before it serves can
read its subscriber's consumer after starting, until the consumer has no
pending messages and no unacked messages.

With an `ack_policy` of `double` or `explicit`, no pending and no unacked
messages means every message up to that point was handled. With `none`,
nothing is acked, so it shows only that every message was delivered, while
handlers may still be running.
