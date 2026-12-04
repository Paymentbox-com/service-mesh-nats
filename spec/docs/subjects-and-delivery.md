# Subjects and Delivery

This page describes how a transport addresses targets on NATS, who receives
each message, what happens when a handler fails, and how many handlers run at
once.

## Subjects

A target's segments, joined with `.`, are its NATS subject. A target with the
segments `orders` and `created` has the subject `orders.created`.

A segment must be non-empty, and must not contain `.`, `*`, `>`, whitespace,
or non-printable characters. A target with any other segment fails with the
Service Mesh API Specification's `InvalidTarget`. Targets are literal, so a
subject never holds a wildcard.

## Consumer Groups

A consumer group decides who shares an endpoint's or subscriber's messages.
Each endpoint and subscriber has the consumer group its `consumer_group`
field names, or the runtime's `deployment_group` when the field is empty.

Without JetStream, a consumer group is a NATS queue group of that name. Each
message goes to one instance in the group, and every group gets every
message.

The consumer group `none` gives a plain subscription with no queue group.
Every instance handles every message, and for an endpoint, every instance
replies.

Two endpoints or subscribers on one subject are two NATS subscriptions, and
each gets the delivery NATS gives it.

A subscriber whose settings have `stream` consumes from a JetStream consumer
instead of a subscription, as described under
[Subscribing](jetstream.md#subscribing).

## Handler Failure

An endpoint handler that fails produces an empty reply carrying the
failure's text in the `Mesh-Handler-Error` header. The request then fails as
a handler failure that carries that text.

A subscriber handler that fails has no one to reply to. A JetStream
subscriber's message is nacked, unless its `ack_policy` is `none`, as
described under [Handler Results](jetstream.md#handler-results).

## Timeouts

A request's deadline is set by its `request_timeout`. An implementation
whose language gives the caller a deadline of its own, such as a context
deadline, sets the request's deadline by whichever comes first.

A request fails as a timeout when the deadline passes without a reply. It
fails as having no responders when nothing subscribes to its subject.

A JetStream publish waits for its ack under the same deadline, as described
under [Publishing](jetstream.md#publishing).

## Concurrency

At most `concurrency` handlers run at once, across every endpoint and
subscriber of the runtime. A message that arrives while every handler is busy
waits for a free one.

A JetStream subscriber asks its consumer for no more messages than
`concurrency`, as described under [Pulling](jetstream.md#pulling), so few
messages wait while their ack deadlines run.
