# Settings

A transport reads configuration when its client and runtime are built, and
reads settings for each call, endpoint, and subscriber. This page gives the
format of every value, the order a transport reads a setting in, and every
key with its default.

## Value Formats

Every value is a string. Each key takes one of these formats:

| Format | Accepted values | Example |
|---|---|---|
| Duration | A whole number of milliseconds greater than zero, matching `^[1-9][0-9]*$`. No sign, decimal point, unit, separator, or surrounding space is accepted. | `"120000"` for 2 minutes |
| Duration or zero | A duration, or `0`, matching `^(0\|[1-9][0-9]*)$`. | `"0"` |
| Duration list | Durations separated by commas. Spaces around a comma are allowed. | `"1000,5000,30000"` |
| Positive integer | A whole number greater than zero, matching `^[1-9][0-9]*$`. | `"500"` |
| Boolean | `"true"` or `"false"`. | `"false"` |
| Choice | One of the values the key lists. | `"explicit"` |
| String | Any value. | `"ORDERS"` |

A value that does not match its key's format fails as bad configuration. A
configuration value fails when the client or runtime is built. An endpoint's
or subscriber's setting fails when the runtime is built. A setting read by a
request or publish fails that call.

## Where a Setting Is Read

A setting can be given in more than one place. A request or publish reads
settings from different places than an endpoint or subscriber does. The only
place both read is the target's metadata.

A request or publish takes the first value it finds in:

1. The per-call options of the request or publish.
2. The target's metadata.
3. The client's configuration, for the settings that have a configuration
   key.
4. The default given on this page.

An endpoint or subscriber takes the first value it finds in:

1. The endpoint's or subscriber's metadata.
2. The target's metadata.
3. The runtime's configuration, for the settings that have a configuration
   key.
4. The default given on this page.

A setting given anywhere else is ignored. A key that this page does not list
is ignored too, and does not fail, so a misspelled key leaves its setting at
its default.

A setting is never sent as a message header under its own key. Some settings
change what the transport sends, as each one's description says.

## Configuration

The client reads the connection keys, and the runtime reads the runtime
keys. Each ignores the other's keys, so one configuration can be given to
both.

| Key | Read by | Format | Default | Meaning |
|---|---|---|---|---|
| `url` | client | string | `nats://127.0.0.1:4222` | The server URL, or several separated by commas. An empty value takes the default. |
| `name` | client | string | none | The connection name the client reports to the server. |
| `connect_timeout` | client | duration | `5000` | The deadline for the initial connection. |
| `request_timeout` | client | duration | `30000` | The default of the `request_timeout` setting. |
| `deadline_offset` | client | duration or zero | `0` | The default of the `deadline_offset` setting. |
| `deployment_group` | runtime | string | required | The consumer group of every endpoint and subscriber whose consumer group is empty, as described under [Consumer Groups](subjects-and-delivery.md#consumer-groups). |
| `concurrency` | runtime | positive integer | the number of CPUs | The most handlers that run at once, across every endpoint and subscriber, as described under [Concurrency](subjects-and-delivery.md#concurrency). |
| `max_deliver` | runtime | positive integer | `5` | The default of the `max_deliver` setting. |
| `pull_expiry` | runtime | duration | `30000` | The default of the `pull_expiry` setting. |
| `pull_heartbeat` | runtime | duration | described under [Pull Heartbeat](#pull-heartbeat) | The default of the `pull_heartbeat` setting. |

A runtime built without `deployment_group` fails as the Service Mesh API
Specification requires.

## Request and Publish Settings

| Key | Read by | Format | Default | Meaning |
|---|---|---|---|---|
| `request_timeout` | request, publish | duration | the client's `request_timeout` | Sets the deadline of a request, and of the wait for a JetStream publish's ack. On a request, the time left before the deadline is sent as `Mesh-Timeout`, as described under [Metadata](metadata.md). |
| `deadline_offset` | request | duration or zero | the client's `deadline_offset` | Sent as `Mesh-Deadline-Offset`, so the receiving runtime sets the handler's deadline that much earlier, as described under [Request Deadlines](metadata.md#request-deadlines). |
| `stream` | publish | string | none | Makes the publish a JetStream publish to the named stream, as described under [Publishing](jetstream.md#publishing). |

`stream` on a request fails the request as an invalid request, because
JetStream applies to topic targets only.

The client's `deadline_offset` must be less than its `request_timeout`, or
building the client fails as bad configuration.

### Requests Without Enough Time

A request whose time left before its deadline is no more than its
`deadline_offset` fails before it is sent:

- When its own `request_timeout` is no more than its `deadline_offset`, it
  fails as an invalid request.
- When a shorter deadline from the caller leaves no more time than its
  `deadline_offset`, it fails as a timeout.

The request is not sent because the handler's deadline, the arrival time plus
`Mesh-Timeout` minus `Mesh-Deadline-Offset`, would fall before the request
reached the handler. The handler would start with its deadline already
passed, and the caller would wait for a reply that no longer matters.

A deadline from the caller can leave a request too little time without anyone
meaning it to:

- A handler passes its own deadline to a request it makes, so each request
  down a chain of requests has less time than the one before it.
- Work done before the request uses part of the caller's time.
- Each retry under one deadline starts with less time left than the one
  before it.

## Subscriber Settings

A subscriber reads these settings when its settings have `stream`. Without
`stream`, they are ignored. `stream` on an endpoint fails as bad
configuration when the runtime is built.

| Key | Format | Default | Meaning |
|---|---|---|---|
| `stream` | string | none | The stream the subscriber consumes from, as described under [Subscribing](jetstream.md#subscribing). |
| `create_consumer` | boolean | `true` | `false` leaves a named group's consumer to be created and updated outside the runtime, as described under [Consumers Managed Outside the Runtime](jetstream.md#consumers-managed-outside-the-runtime). |
| `ack_policy` | choice of `double`, `explicit`, `none` | `double` | How the runtime settles each message, as described under [Ack Policies](jetstream.md#ack-policies). |
| `ack_wait` | duration | none, so the server's applies | The time allowed before an unacked message is sent again. Ignored when `backoff` is set. |
| `max_deliver` | positive integer | the runtime's `max_deliver` | The most times one message is delivered. |
| `backoff` | duration list | none | The time allowed before an unacked message is sent again, one entry for each delivery in turn. Deliveries past the last entry use the last entry. |
| `nak_delay` | duration | none, so a failed message is sent again right away | The delay before a failed message is sent again. |
| `max_ack_pending` | positive integer | none, so the server's applies | The most unacked messages the consumer allows at once. |
| `deliver_policy` | choice of `all`, `new` | `all` | Where a newly created consumer starts in the stream. |
| `consumer_inactive_threshold` | duration | `604800000` (7 days) for a named group, `300000` (5 minutes) for an ordered consumer, and none for other `none` consumers, so the server's applies | How long the consumer outlives its last pull. |
| `pull_expiry` | duration | the runtime's `pull_expiry` | How long the server keeps a pull open while it has nothing to send. |
| `pull_heartbeat` | duration | the runtime's `pull_heartbeat`, or as described under [Pull Heartbeat](#pull-heartbeat) | How often the server signals an open pull that has nothing to send. |

A setting whose default is the server's is not sent when it is unset, so the
server applies its own default.

These combinations fail as bad configuration when the runtime is built:

- `create_consumer` of `false` on a subscriber whose consumer group is `none`.
- A `backoff` with as many entries as `max_deliver`, or more, on a
  subscriber whose consumer the runtime creates with an `ack_policy` other
  than `none`.

These pull settings fail when the runtime starts:

- A `pull_expiry` under `1000`.
- A `pull_heartbeat` under `500` or over `30000`.
- A `pull_heartbeat` over half of `pull_expiry`.

### Pull Heartbeat

When neither the subscriber's settings nor the runtime's configuration set
`pull_heartbeat`, it is half of the subscriber's `pull_expiry`, and no more
than `30000`.

For an ordered consumer, it is `5000`, or half of `pull_expiry` when
`pull_expiry` is under `10000`.
