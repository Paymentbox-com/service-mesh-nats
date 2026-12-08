# JetStream

A transport supports NATS JetStream for topic targets. A publish can wait for
a stream to confirm that it stored the message, and a subscriber can consume
from a JetStream consumer, so a message stays in the stream until a handler
has finished with it.

The `stream` setting turns JetStream on, and it is usually carried in the
target's metadata. One client and one runtime carry core NATS and JetStream
traffic together.

## Topic Targets Only

JetStream applies to topic targets only. A request waits for its reply, so
the caller already knows whether it was handled, and durability adds little.

A stream must never cover an endpoint's subject. Such a stream stores each
request and sends its publish ack to the requester. The ack races the
endpoint's reply and usually arrives first, so the caller takes the ack for
the reply while the handler is still running. When the endpoint is down, the
stream still answers, and the outage goes unnoticed.

These rules follow:

- `stream` in an endpoint's settings fails as bad configuration when the
  runtime is built.
- `stream` in a request's settings fails the request as an invalid request.
- Starting a runtime checks that no stream covers an endpoint's subject, as
  described under [The Boot Check](#the-boot-check).

## Streams

Streams are created outside the runtime, before the processes that use them
start. Starting a runtime fails with the NATS client library's error when a
subscriber's stream does not exist.

Each JetStream topic target has its own stream, which holds exactly that
target's subject and no wildcards.

A named consumer group's consumer takes the group's name. A consumer name
only has to be unique within its stream, and each target has its own stream.
A group that subscribes to several targets therefore has one consumer on each
target's stream, all with the group's name, and they never collide.

`stream` is a property of the target, declared once in its metadata.
Publishers and subscribers do not override it, so every subscriber of a
subject consumes from the stream, and a publish whose stream is missing fails
right away.

The stream's retention decides how long it keeps a message:

| Retention | Behavior |
|---|---|
| `limits` | Keeps messages until the stream's age or size limits. |
| `interest` | Keeps a message until every consumer has acked it, and drops messages published while no consumer exists. |
| `workqueue` | Deletes a message once one consumer acks it. It allows one consumer per subject, so one named group or one `none` instance per target. The server enforces this, and its error passes through unchanged. |

## Publishing

A plain publish to a subject a stream covers is stored, with no ack. When
the publish's settings have `stream`, the transport sends a JetStream publish
with the `Nats-Expected-Stream` header set to the stream, so a subject that
lands in a different stream fails. It waits for the stream's ack, with the
same deadline as a request, as described under
[Timeouts](subjects-and-delivery.md#timeouts).

The publish succeeds once the ack arrives. A publish the stream drops as a
duplicate also succeeds. `Mesh-Message-Id` sets `Nats-Msg-Id`, as described
under [Message IDs](metadata.md#message-ids), so the stream drops a repeat of
the same message within its duplicate window.

An error carried in the ack, or raised by the NATS client library, passes
through unchanged. What a publish to a missing stream does depends on what
else listens on the subject:

| Stream exists | Core subscribers | Result |
|---|---|---|
| Yes | any | The ack, or the error carried in it. |
| No | none | The NATS client library's error for a publish no stream answered. |
| No | one or more | A timeout once the publish's deadline passes. |

## Subscribing

A subscriber with `stream` consumes from a pull consumer on that stream,
starting when the runtime starts. Its consumer group decides who shares a
consumer:

- All instances in a named group pull from one consumer named by the group,
  so each message goes to one instance of the group, and each group gets
  every message.
- With `none`, each instance pulls from its own consumer, which has a new,
  unique name at each start.

A restarted `none` instance creates a new consumer, which starts where
`deliver_policy` says, and does not resume its old one. An application that
wants a stable consumer for each instance gives each instance its own
consumer group.

Messages from any consumer, including an ordered one, are handed to handlers
that run concurrently, up to the runtime's `concurrency`. Handlers get no
ordering guarantee.

### Ordered Consumers

A `none` subscriber with an `ack_policy` of `none` uses an ordered consumer.
It is kept in memory on the server with one replica, because the runtime can
always create it again.

The runtime replaces an ordered consumer with a new one when:

- A delivery skips a consumer sequence.
- Neither a message nor a heartbeat arrives on an open pull for twice
  `pull_heartbeat`.
- The server reports the consumer deleted.
- A pull gets no responders.
- The connection reconnects.

The new consumer starts at the stream sequence after the last message the
runtime handed to a handler, or where `deliver_policy` says when it has
handed none. No message in the stream is skipped, and none is delivered
twice.

## Pulling

Each subscriber counts the messages it has asked for and not yet handed to a
handler. Its first pull asks for `concurrency` messages. When the count drops
below half of `concurrency`, rounded up, it pulls for the difference. The
count is room in its open pulls, and the stream may have fewer messages than
that.

A message that arrives while every handler is busy waits for a free one. The
server counts a waiting message as delivered and unacked, so:

- Its ack deadline is already running.
- It counts against `max_ack_pending`.
- In a named group, other instances cannot take it, even when they are idle.

Sizing pulls by `concurrency` keeps the number of waiting messages small, so
few deadlines run out while messages wait, and messages one instance has not
pulled stay available to the other instances.

When neither a message nor a heartbeat arrives on an open pull for twice
`pull_heartbeat`, the subscriber pulls again. After a reconnect it pulls
again. While the connection is down it neither pulls nor checks heartbeats.

The server ends a pull with a status. The subscriber handles each status this
way:

| Status | What the subscriber does |
|---|---|
| `408` | The pull expired. The messages the server reports it did not send come off the count. |
| `409 Consumer Deleted` and `503` | Described under [A Missing Consumer](#a-missing-consumer), and for an ordered consumer under [Ordered Consumers](#ordered-consumers). |
| `409 Leadership Change` | Clears the count and pulls again. |
| `400` | Stops pulling until the runtime stops. |
| Any other | Pulls again after two missed heartbeats. |

A consumer created outside the runtime can refuse pulls, for example with
`409 Exceeded MaxRequestBatch` when its `max_batch` is under `concurrency`.
The subscriber then pulls again every two heartbeats and receives nothing.

## Ack Policies

`ack_policy` decides how the runtime settles each message:

- `double` acks each message and waits for the server to confirm the ack,
  for up to the client's `request_timeout`.
- `explicit` acks each message without waiting.
- `none` acks nothing, and nothing is sent again, so delivery is at most
  once.

With `none`, `ack_wait`, `backoff`, `max_deliver`, `nak_delay`,
`max_ack_pending`, and `Mesh-Deadline` do not apply.

`double` and `explicit` create the consumer with NATS's explicit ack policy.
With `create_consumer` of `false`, the server's ack policy decides whether
messages are acked, and `double` or `explicit` decides only whether the
runtime waits for the confirmation.

NATS's `all` ack policy is not offered. Acking one message under `all` acks
every earlier message the consumer delivered, across all of a group's
instances, including messages whose handlers are still running or about to
fail.

## Handler Results

A handler that succeeds is acked. A handler that fails is nacked. The nak
sends the message again right away, or after `nak_delay` when it is set.
`max_deliver` bounds how many times one message is delivered, and `backoff`
sets the ack deadline of each delivery in turn.

Handlers must be idempotent, because a message can be handled more than once
after a missed deadline, a failed ack, or a nak at the end of a drain.
`ack_policy` of `double` confirms that each ack was recorded.

A message's ack deadline runs while it waits for a handler. A message that
waits past its deadline is sent again, and each of those deliveries counts
toward `max_deliver`.

## The Handler's Time Limit

A handler that runs past its ack deadline gets its message delivered again
while it is still running. The message metadata carries the deadline as
`Mesh-Deadline`, so a handler that checks it can stop in time.

The deadline is the time the transport first sees the message, plus the
consumer's `ack_wait`, or plus the `backoff` entry for this delivery when the
consumer has `backoff`. Deliveries past the last entry use the last entry.
The runtime reads `ack_wait` and `backoff` from the server's settings for the
consumer, not from the subscriber's settings.

The time the transport first sees the message depends on its NATS client
library. A message that waited in the client library's buffer before the
transport saw it has used part of its ack deadline already, so its
`Mesh-Deadline` can fall after the server sends it again.

A consumer that does not ack gives no deadline. A JetStream deadline takes no
`Mesh-Deadline-Offset`, as described under
[Request Deadlines](metadata.md#request-deadlines).

## Delivery Metadata

Each delivery carries `Mesh-Delivery-Attempt`, `Mesh-Deadline` when its
consumer acks, and the `Mesh-Nats-` keys described under
[Keys Defined Here](metadata.md#keys-defined-here).

## Consumers Created by the Runtime

The runtime creates every consumer itself when it starts, because only the
running process knows each subscriber's consumer group.

- A named group's consumer is created, or updated when it exists, with the
  subscriber's settings and the group's name.
- Every consumer filters on the target's subject.
- A `none` subscriber's consumer has a new, unique name at each start.
- The runtime reads each consumer's settings back from the server, so
  `Mesh-Deadline` uses the server's values.

Because every start writes the settings, these effects follow:

- During a rolling deploy, old and new instances rewrite each other's
  consumer settings until the deploy finishes.
- Instances of a group whose settings differ keep rewriting the consumer
  while they all run, so every instance of a group needs the same consumer
  settings.
- A change to a setting the server does not allow to change after creation,
  such as `deliver_policy`, makes starting fail with the server's error.
  Applying the change means deleting the consumer by hand, which loses its
  position in the stream.
- Under `interest` retention, messages published before any consumer exists
  are dropped.

### Orphaned Consumers

A consumer whose subscriber is removed from code stays on the server, and
under `interest` retention it keeps every message it has not acked.

A named group's consumer expires once `consumer_inactive_threshold` passes
with no pulls, which defaults to 7 days. A running runtime pulls
continuously, so a consumer reaches the threshold only when every instance of
its group has stopped. A group that stays down longer than the threshold
loses its consumer, and its next start creates a new one under
`deliver_policy`. Under `interest` retention, the messages that no other
consumer still needed are gone by then.

### Consumers Managed Outside the Runtime

With `create_consumer` of `false`, the runtime creates and updates nothing
for a named group's consumer. When it starts, it looks up the consumer named
by the group, and fails with the NATS client library's error when it does not
exist. It reads the consumer's settings from the server and ignores the
subscriber's consumer settings.

## A Missing Consumer

A consumer can disappear while the runtime runs. The server deletes an
acking `none` consumer after 5 seconds without pulls, so a disconnect longer
than that loses it. A consumer is also lost when someone deletes it or its
stream, or with the cluster node that held it when it has one replica.

The runtime does not create a missing consumer again, except an ordered
consumer, as described under [Ordered Consumers](#ordered-consumers). What
follows depends on whether the connection was up when the consumer was
deleted:

- Deleted while connected, the server says so on the open pull, and the
  subscriber stops pulling. It receives nothing until the next start, even
  when the consumer is created again.
- Deleted while disconnected, each pull after the reconnect gets no
  responders, and the subscriber keeps pulling. When a consumer with the same
  name is created again, by another instance's start or outside the runtime,
  the next pull gets messages.

An acking `none` consumer has a name only its runtime knew, so nothing
creates it again, and its subscriber receives nothing until the next start.

## The Boot Check

Starting a runtime looks up the stream of each endpoint's subject. When a
stream covers one, the start fails as a stream covering a route, naming the
subject and the stream, and leaves the runtime and the client as they were.

Every runtime runs the check, including one with no JetStream subscriber. A
stream covering a route subject answers plain core requests, so the processes
most exposed are those that only serve endpoints.

A server without JetStream has no streams, so the check passes. A runtime
with no endpoints makes no lookups.

## Stopping

A stop stops pulling, and keeps handing the messages already received to
handlers while the drain runs.

When the drain ends first, the runtime naks every message from an acking
consumer that is not yet settled, whether its handler had not started or was
still running. Each delivery is settled once, by its handler's result or by
the stop, whichever comes first. A message nacked this way can be handled
twice.

A consumer with an `ack_policy` of `none` has nothing to nak.
