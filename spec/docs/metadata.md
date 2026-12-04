# Metadata

A message's metadata travels as NATS headers, one value per key. This page
lists the keys a transport sets and reads itself, and the format of each
value.

## Timestamps

Every time a transport writes into metadata is in UTC, in RFC 3339 with
exactly nine fractional digits and a `Z` suffix, such as
`2026-12-03T15:04:05.123456789Z`.

## Keys from the Service Mesh API Specification

The Service Mesh API Specification reserves the `Mesh-` prefix and defines
these keys. A transport sets them as described here.

| Key | Set on | Value |
|---|---|---|
| `Mesh-Timeout` | Each request, by the requesting client | The time left before the request's deadline when it is sent, in whole milliseconds. |
| `Mesh-Deadline-Offset` | Each request, by the requesting client | The request's `deadline_offset`, in whole milliseconds. |
| `Mesh-Deadline` | A request handed to an endpoint handler, when the request carries `Mesh-Timeout` | The handler's deadline, as a timestamp, as described under [Request Deadlines](#request-deadlines). |
| `Mesh-Deadline` | A JetStream delivery from a consumer that acks | The delivery's ack deadline, as a timestamp, as described under [The Handler's Time Limit](jetstream.md#the-handlers-time-limit). |
| `Mesh-Delivery-Attempt` | A JetStream delivery | Which delivery of the message this is, starting at `1`. |
| `Mesh-Handler-Error` | The reply of an endpoint handler that failed | The failure's text. |
| `Mesh-Message-Id` | A request or publish, by its sender | An ID that stays the same when the same message is sent again. |

An implementation whose language gives handlers a deadline of their own, such
as a context deadline, gives them the same deadline as `Mesh-Deadline`.

### Request Deadlines

The runtime sets a request's `Mesh-Deadline` to the time the request arrived,
plus `Mesh-Timeout`, minus `Mesh-Deadline-Offset`. A request without
`Mesh-Deadline-Offset` has nothing subtracted.

The offset makes the handler's deadline earlier than the time the caller
stops waiting, to allow for the time the request takes to reach the handler
and its reply takes to return. The caller's timeout starts when the request
is sent, so the request's own travel time is already used when it arrives.

A request whose time left is no more than its offset is not sent, as
described under [Requests Without Enough
Time](settings.md#requests-without-enough-time).

A request depends on another service's reply arriving, not only on the NATS
server, so its deadline is the one most affected by latency. JetStream
deadlines are set by the server's ack wait and take no offset.

A deadline is a limit the handler can act on, not one the transport
enforces. The caller stops waiting when the caller's deadline passes, and a
reply sent after that is dropped. A handler runs even when its deadline has
already passed when it starts, such as when the offset is no less than
`Mesh-Timeout`.

### Message IDs

`Mesh-Message-Id` and the NATS header `Nats-Msg-Id` are one field:

- On a request or publish, `Mesh-Message-Id` wins, and the transport sets
  `Nats-Msg-Id` to its value. A stream then drops a repeat of the message
  within its duplicate window.
- On a message handed to a handler, `Nats-Msg-Id` wins, and the transport
  sets `Mesh-Message-Id` to its value.

## Keys Defined Here

A JetStream delivery's details are not headers. The transport copies them
into the metadata of each delivery under the `Mesh-Nats-` prefix, which the
Service Mesh API Specification gives each transport for its own keys.

| Key | Value |
|---|---|
| `Mesh-Nats-Stream` | The stream name. |
| `Mesh-Nats-Consumer` | The consumer name. |
| `Mesh-Nats-Stream-Sequence` | The message's sequence in the stream, as a decimal integer. |
| `Mesh-Nats-Consumer-Sequence` | The delivery's sequence in the consumer, as a decimal integer. |
| `Mesh-Nats-Num-Pending` | How many messages are still waiting in the consumer, as a decimal integer. |
| `Mesh-Nats-Timestamp` | When the stream stored the message, as a timestamp. |

The prefix keeps these keys out of the `Nats-` header space, which the server
reads, in case a handler copies its metadata onto a message it sends.

## Other Headers

Every other header reaches a handler as metadata unchanged, including NATS
headers such as `Nats-Msg-Id`.
