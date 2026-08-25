# app/services/ringcentral/block_phone_number.rb

require "ringcentral"

module Ringcentral
  class BlockPhoneNumber
    DEBUG_LOGGING = false

    DEFAULT_LABEL = "Mom's Computer app monthly call limit".freeze

    def self.call(phone, label: DEFAULT_LABEL)
      new(phone, label: label).call
    end

    def initialize(phone, label:)
      @phone = phone
      @label = label
    end

    def call
      normalized_phone = normalize_phone(phone)

      return failure!("missing_phone") if normalized_phone.blank?

      debug_log(
        "starting",
        extension_configured: blocking_extension_id.present?
      )

      existing_record = existing_blocked_record(normalized_phone)

      if existing_record.present?
        debug_log(
          "already blocked",
          record_id: existing_record["id"]
        )

        return {
          success: true,
          already_blocked: true,
          phone: normalized_phone,
          record: existing_record
        }
      end

      payload = {
        phoneNumber: normalized_phone,
        label: label
      }

      response =
        rc_client.post(
          caller_blocking_phone_numbers_path,
          payload: payload
        )

      debug_log(
        "success",
        response_present: response.body.present?
      )

      {
        success: true,
        already_blocked: false,
        phone: normalized_phone,
        response: response.body
      }
    rescue StandardError => e
      Rails.logger.error(
        "[RingCentral Block Number] FAILED " \
        "#{e.class}: #{e.message}"
      )

      Rails.logger.error(
        e.backtrace.first(10).join("\n")
      ) if e.backtrace.present?

      {
        success: false,
        phone: phone,
        error_class: e.class.name,
        error_message: e.message
      }
    end

    private

    attr_reader :phone, :label

    def rc_client
      @rc_client ||= begin
        rc = RingCentral.new(
          ENV.fetch("RINGCENTRAL_CLIENT_ID"),
          ENV.fetch("RINGCENTRAL_CLIENT_SECRET"),
          ENV.fetch("RINGCENTRAL_SERVER_URL")
        )

        rc.authorize(jwt: ENV.fetch("RINGCENTRAL_JWT"))
        rc
      end
    end

    def blocking_extension_id
      ENV.fetch("RINGCENTRAL_BLOCKING_EXTENSION_ID", "~")
    end

    def caller_blocking_phone_numbers_path
      "/restapi/v1.0/account/~/extension/" \
        "#{blocking_extension_id}/caller-blocking/phone-numbers"
    end

    def existing_blocked_record(normalized_phone)
      response = rc_client.get(caller_blocking_phone_numbers_path)
      records = response.body["records"] || []

      records.find do |record|
        normalize_phone(record["phoneNumber"]) == normalized_phone
      end
    end

    def normalize_phone(value)
      raw = value.to_s.strip
      digits = raw.gsub(/\D/, "")

      return nil if digits.blank?

      last_10 = digits.last(10)

      return nil if last_10.blank? || last_10.length < 10

      "+1#{last_10}"
    end

    def failure!(reason)
      Rails.logger.error(
        "[RingCentral Block Number] Cannot block reason=#{reason}"
      )

      {
        success: false,
        phone: phone,
        error_class: "ValidationError",
        error_message: reason
      }
    end

    def debug_log(message, data = {})
      return unless DEBUG_LOGGING

      Rails.logger.info(
        "[RingCentral Block Number] #{message} #{data.inspect}"
      )
    end
  end
end