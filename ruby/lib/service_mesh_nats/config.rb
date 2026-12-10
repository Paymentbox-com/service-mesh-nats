# frozen_string_literal: true

require "etc"

module ServiceMeshNats
  # Configuration keys this transport reads beyond ServiceMesh::DEPLOYMENT_GROUP_KEY.
  # Every value is a string. Durations are whole numbers of milliseconds, such
  # as "5000" or "250".

  # The server URL, or a comma-separated list of them. Default
  # "nats://127.0.0.1:4222". An empty value takes the default.
  URL_KEY = "url"
  # The connection name reported to the server. Unset, the client reports no
  # name.
  NAME_KEY = "name"
  # How long the initial connection may take, in milliseconds. Default
  # "5000".
  CONNECT_TIMEOUT_KEY = "connect_timeout"
  # How long a request waits for its reply, and a JetStream publish for its
  # ack, in milliseconds. Default "30000". It is also a request and publish
  # setting.
  REQUEST_TIMEOUT_KEY = "request_timeout"
  # How much earlier than the caller's deadline the handler's deadline falls,
  # in whole milliseconds, or "0". Sent on each request as
  # ServiceMesh::DEADLINE_OFFSET_KEY. Default "0". It must be less than
  # REQUEST_TIMEOUT_KEY. It is also a request setting.
  DEADLINE_OFFSET_KEY = "deadline_offset"
  # The most handlers that run at once, across every endpoint and subscriber,
  # as a positive integer. Default is the processor count.
  CONCURRENCY_KEY = "concurrency"
  # The most times one JetStream message is delivered, as a positive integer.
  # Default 5. In a runtime's config it is the default for subscribers that do
  # not set it. It is also a subscriber setting.
  MAX_DELIVER_KEY = "max_deliver"

  # JetStream settings, read from an Endpoint's or Subscriber's metadata over
  # its Target's metadata, and from a call's options over its Target's
  # metadata. Every key but STREAM_KEY is read only from a Subscriber that
  # sets STREAM_KEY.
  #
  # The stream name. A Subscriber consumes from a consumer on it, and a
  # publish waits for its ack. On an Endpoint it is BadConfig, and on a
  # request it is InvalidRequest. Unset, a Subscriber uses a core subscription
  # and a publish is a core publish.
  STREAM_KEY = "stream"
  # "true" or "false". "false" leaves a named consumer group's consumer to be
  # created outside the runtime. Default "true".
  CREATE_CONSUMER_KEY = "create_consumer"
  # "double", "explicit", or "none". Default "double".
  ACK_POLICY_KEY = "ack_policy"
  # Milliseconds the server waits for an ack before it sends a message again.
  # Ignored when BACKOFF_KEY is set. Unset, the server's default applies.
  ACK_WAIT_KEY = "ack_wait"
  # Comma-separated milliseconds, one for each delivery in turn, that set how
  # long the server waits for an ack before it sends the message again.
  # Deliveries past the end of the list use its last entry. The server sets
  # the consumer's ack wait to the first entry. MAX_DELIVER_KEY must exceed
  # its length. Unset, the consumer has no backoff.
  BACKOFF_KEY = "backoff"
  # Milliseconds the server waits before it sends a failed message again.
  # Unset, the server sends a failed message again right away.
  NAK_DELAY_KEY = "nak_delay"
  # The most unacked messages the consumer allows at once. Unset, the server's
  # default applies.
  MAX_ACK_PENDING_KEY = "max_ack_pending"
  # "all" or "new", where a newly created consumer starts. Default "all".
  DELIVER_POLICY_KEY = "deliver_policy"
  # Milliseconds a consumer outlives its last puller. Default "604800000" (7
  # days) for a named consumer group, "300000" (5 minutes) for an ordered
  # consumer, and the server's default otherwise.
  CONSUMER_INACTIVE_THRESHOLD_KEY = "consumer_inactive_threshold"
  # Milliseconds the server keeps a pull open while it has nothing to send. At
  # least 1000. Also a runtime config key, where it is the default for
  # subscribers that do not set it. Default "30000".
  PULL_EXPIRY_KEY = "pull_expiry"
  # Milliseconds between the server's heartbeats on an open pull that has
  # nothing to send. From 500 to 30000, and no more than half of
  # PULL_EXPIRY_KEY. Two missed heartbeats make the subscriber pull again.
  # Also a runtime config key, where it is the default for subscribers that
  # do not set it. Default half of PULL_EXPIRY_KEY, up to "30000". For an
  # ordered consumer, "5000", or half of PULL_EXPIRY_KEY when that is under
  # "10000".
  PULL_HEARTBEAT_KEY = "pull_heartbeat"

  # Metadata keys the runtime adds to each JetStream delivery it hands to a
  # handler, from the delivery's JetStream metadata.
  STREAM_METADATA_KEY = "Mesh-Nats-Stream"
  CONSUMER_METADATA_KEY = "Mesh-Nats-Consumer"
  STREAM_SEQUENCE_METADATA_KEY = "Mesh-Nats-Stream-Sequence"
  CONSUMER_SEQUENCE_METADATA_KEY = "Mesh-Nats-Consumer-Sequence"
  NUM_PENDING_METADATA_KEY = "Mesh-Nats-Num-Pending"
  TIMESTAMP_METADATA_KEY = "Mesh-Nats-Timestamp"

  DEFAULT_URL = "nats://127.0.0.1:4222"
  DEFAULT_CONNECT_TIMEOUT = 5.0
  DEFAULT_REQUEST_TIMEOUT = 30.0
  DEFAULT_MAX_DELIVER = 5
  NAMED_INACTIVE_THRESHOLD = 7 * 24 * 60 * 60.0
  ORDERED_INACTIVE_THRESHOLD = 5 * 60.0
  DEFAULT_PULL_EXPIRY = 30.0

  # Value parsers shared by the settings types.
  module Config
    # The format of every duration value: a whole number of milliseconds
    # above 0, with no sign, unit, or leading zero.
    POSITIVE_MILLISECONDS = /\A[1-9][0-9]*\z/

    # Reads +key+ as a positive whole number of milliseconds and returns it in
    # seconds, as a Rational, or returns +fallback+ when absent.
    def self.duration(hash, key, fallback)
      return fallback unless hash.key?(key)

      value = hash[key].to_s
      unless POSITIVE_MILLISECONDS.match?(value)
        raise BadConfig, "#{key}=#{hash[key].inspect} must be a positive whole number of milliseconds such as \"5000\""
      end

      Rational(value.to_i, 1000)
    end

    # Reads +key+ as "0" or a positive whole number of milliseconds and
    # returns it in seconds, or returns +fallback+ when absent.
    def self.offset(hash, key, fallback)
      return fallback unless hash.key?(key)
      return 0 if hash[key].to_s == "0"
      return Rational(hash[key].to_s.to_i, 1000) if POSITIVE_MILLISECONDS.match?(hash[key].to_s)

      raise BadConfig, "#{key}=#{hash[key].inspect} must be a whole number of milliseconds such as \"0\" or \"50\""
    end

    def self.positive_integer(hash, key, fallback)
      return fallback unless hash.key?(key)

      value = Integer(hash[key], 10, exception: false)
      raise BadConfig, "#{key}=#{hash[key].inspect} must be a positive integer" if value.nil? || value <= 0

      value
    end

    # Reads +key+ as one of the strings in +allowed+, or returns the first of
    # them when absent.
    def self.choice(hash, key, allowed)
      return allowed.first unless hash.key?(key)
      return hash[key] if allowed.include?(hash[key])

      raise BadConfig, "#{key}=#{hash[key].inspect} must be one of #{allowed.map(&:inspect).join(", ")}"
    end

    # Reads +key+ as a comma-separated list of positive whole numbers of
    # milliseconds and returns them in seconds, as Rationals, or returns nil
    # when absent.
    def self.durations(hash, key)
      return nil unless hash.key?(key)

      hash[key].to_s.split(",", -1).map do |part|
        value = part.strip
        unless POSITIVE_MILLISECONDS.match?(value)
          raise BadConfig, "#{key}=#{hash[key].inspect} must be a comma-separated list of positive whole numbers of milliseconds, such as \"1000,5000\""
        end

        Rational(value.to_i, 1000)
      end
    end
  end

  # The keys a Client reads. Any other key is ignored.
  ClientSettings = Data.define(:url, :name, :connect_timeout, :request_timeout, :deadline_offset) do
    def self.parse(config)
      config = config.to_h
      request_timeout = Config.duration(config, REQUEST_TIMEOUT_KEY, DEFAULT_REQUEST_TIMEOUT)
      deadline_offset = Config.offset(config, DEADLINE_OFFSET_KEY, 0)
      if deadline_offset >= request_timeout
        raise BadConfig, "#{DEADLINE_OFFSET_KEY}=#{config[DEADLINE_OFFSET_KEY].inspect} must be less than " \
          "#{REQUEST_TIMEOUT_KEY}=#{(request_timeout * 1000).to_i.to_s.inspect}"
      end
      new(
        url: config.fetch(URL_KEY, DEFAULT_URL).then { |url| url.to_s.empty? ? DEFAULT_URL : url },
        name: config[NAME_KEY],
        connect_timeout: Config.duration(config, CONNECT_TIMEOUT_KEY, DEFAULT_CONNECT_TIMEOUT),
        request_timeout: request_timeout,
        deadline_offset: deadline_offset
      )
    end

    def connect_options
      options = {servers: url.split(",").map(&:strip), connect_timeout: connect_timeout}
      options[:name] = name if name && !name.empty?
      options
    end
  end

  # The keys a Runtime reads. Connection keys in a runtime's config are
  # ignored, because the runtime's client carries them.
  #
  # +pull_expiry+ and +pull_heartbeat+ are nil when the config does not set
  # them.
  RuntimeSettings = Data.define(:deployment_group, :concurrency, :max_deliver, :pull_expiry, :pull_heartbeat) do
    def self.parse(config)
      config = config.to_h
      deployment_group = config[ServiceMesh::DEPLOYMENT_GROUP_KEY].to_s
      raise ServiceMesh::NoDeploymentGroup if deployment_group.empty?

      new(
        deployment_group: deployment_group,
        concurrency: Config.positive_integer(config, CONCURRENCY_KEY, Etc.nprocessors),
        max_deliver: Config.positive_integer(config, MAX_DELIVER_KEY, DEFAULT_MAX_DELIVER),
        pull_expiry: Config.duration(config, PULL_EXPIRY_KEY, nil),
        pull_heartbeat: Config.duration(config, PULL_HEARTBEAT_KEY, nil)
      )
    end
  end
end
