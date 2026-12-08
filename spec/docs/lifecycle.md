# Lifecycle

This page describes how a client owns its connection, how a runtime is built
from a client, what starting and stopping a runtime do, and the failures a
transport reports.

## The Client

A client owns one NATS connection. Building a client opens the connection
and returns a connected client. When the connection cannot be opened,
building the client fails with the NATS client library's error.

Closing a client closes its connection. Closing a closed client does
nothing. A closed client stays closed, and a request or publish on it fails
as closed.

## The Runtime and Its Client

A runtime is built from a client the application built, and that client is
the runtime's connection. The runtime subscribes its endpoints and
subscribers on the client's connection. Building the runtime does not touch
the connection.

The runtime exposes its client in every state. The client sends requests and
publishes before the runtime starts, while it runs, and until it stops. The
runtime's service map is its client's.

## Starting

Starting a runtime does these things in order:

1. Runs the [boot check](jetstream.md#the-boot-check).
2. Subscribes every endpoint and subscriber on the client's connection, and
   creates or looks up each JetStream subscriber's consumer, as described
   under [Consumers Created by the Runtime](jetstream.md#consumers-created-by-the-runtime).
3. Flushes the connection, with a budget of five seconds, so the server knows
   every subscription before the start returns.

Starting fails as closed when the client is closed. It fails as already
started when the runtime is running, and as stopped when the runtime has been
stopped.

A start that fails at any other step undoes what it opened, and leaves the
runtime and the client as they were. The start can be tried again.

## Stopping

Stopping takes a drain, the longest it waits for running handlers.

When a stop begins, the runtime stops taking new messages. It drains every
subscription and stops pulling from every consumer. Messages it has already
received are still handed to handlers, including requests waiting for a free
handler, so those requests get their replies.

When every handler finishes within the drain, the runtime flushes the
connection and closes the client.

When the drain ends first:

- JetStream messages that are not yet settled are nacked, as described under
  [Stopping](jetstream.md#stopping).
- Core messages still waiting for a handler are dropped.
- Handlers still running keep running until they return or the process
  exits. Their results are discarded, so a late reply is not sent and a late
  JetStream result does not settle a message the stop already nacked.
- The client is closed, so anything a late handler sends through it fails as
  closed.

A stop reports whether every handler finished within the drain.

Stopping a runtime that is not running does nothing and leaves the client
open. Closing the client directly ends the runtime's connection, and a stop
that follows skips the flush.

A runtime does not restart.

## Failures

A transport reports these failures. Each implementation documents the error
it uses for each.

| Failure | When |
|---|---|
| Bad configuration | A value does not match its format, a setting is given where it does not apply, or a combination of settings is not allowed, as described under [Settings](settings.md). |
| Closed | A request or publish is made on a closed client, or a runtime is started on a closed client. |
| Invalid request | A request's settings do not allow it to be sent, as described under [Request and Publish Settings](settings.md#request-and-publish-settings). |
| Already started | A running runtime is started. |
| Stopped | A runtime is started after it stopped. |
| Stream covers a route | The boot check finds a stream covering an endpoint's subject. The failure names the subject and the stream. |
| Handler failure | The endpoint handler serving a request failed. The failure carries the text of the reply's `Mesh-Handler-Error`. |
| Timeout | A request's deadline passes without a reply, a shorter deadline from the caller leaves a request no more time than its `deadline_offset` before it is sent, or a JetStream publish's deadline passes without an ack. |
| No responders | Nothing subscribes to a request's subject. |

The Service Mesh API Specification's own errors, `KindMismatch`,
`InvalidTarget`, and `NoDeploymentGroup`, are raised as it defines them.
Errors from the NATS client library and the server pass through unchanged.
