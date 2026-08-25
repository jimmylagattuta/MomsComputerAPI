# app/services/ringcentral/forward_call_party.rb

require "ringcentral"

module Ringcentral
  class ForwardCallParty
    DEBUG_LOGGING = false

    def self.call(event, destination_phone: nil)
      new(
        event,
        destination_phone: destination_phone
      ).call
    end

    def initialize(event, destination_phone: nil)
      @event = event

      @destination_phone =
        normalize_phone(
          destination_phone.presence ||
          ENV["RINGCENTRAL_ALLO_FORWARD_NUMBER"]
        )
    end

    def call
      if event.telephony_session_id.blank?
        return failure!("missing_telephony_session_id")
      end

      return failure!("missing_party_id") if event.party_id.blank?

      if destination_phone.blank?
        return failure!("missing_destination_phone")
      end

      unless ["Setup", "Proceeding"].include?(event.status)
        return failure!(
          "call_not_forwardable_status_#{event.status}"
        )
      end

      debug_log(
        "starting",
        event_id: event.id,
        caller_phone_present: event.caller_phone.present?,
        to_phone_present: event.to_phone.present?,
        destination_phone_present: destination_phone.present?,
        status: event.status
      )

      rc = RingCentral.new(
        ENV.fetch("RINGCENTRAL_CLIENT_ID"),
        ENV.fetch("RINGCENTRAL_CLIENT_SECRET"),
        ENV.fetch("RINGCENTRAL_SERVER_URL")
      )

      rc.authorize(jwt: ENV.fetch("RINGCENTRAL_JWT"))

      path =
        "/restapi/v1.0/account/~/telephony/sessions/" \
        "#{event.telephony_session_id}/parties/" \
        "#{event.party_id}/forward"

      response = rc.post(
        path,
        payload: {
          phoneNumber: destination_phone
        }
      )

      debug_log(
        "success",
        event_id: event.id
      )

      {
        success: true,
        destination_phone: destination_phone,
        response: response.body
      }
    rescue StandardError => e
      Rails.logger.error(
        "[RingCentral Forward] FAILED " \
        "event_id=#{event.id} #{e.class}: #{e.message}"
      )

      Rails.logger.error(
        e.backtrace.first(10).join("\n")
      ) if e.backtrace.present?

      {
        success: false,
        destination_phone: destination_phone,
        error_class: e.class.name,
        error_message: e.message
      }
    end

    private

    attr_reader :event, :destination_phone

    def normalize_phone(value)
      raw = value.to_s.strip
      digits = raw.gsub(/\D/, "")

      return nil if digits.blank?

      if digits.length == 10
        "+1#{digits}"
      elsif digits.length == 11 && digits.start_with?("1")
        "+#{digits}"
      else
        "+#{digits}"
      end
    end

    def failure!(reason)
      Rails.logger.error(
        "[RingCentral Forward] Cannot forward call " \
        "event_id=#{event.id} reason=#{reason}"
      )

      {
        success: false,
        destination_phone: destination_phone,
        error_class: "ValidationError",
        error_message: reason
      }
    end

    def debug_log(message, data = {})
      return unless DEBUG_LOGGING

      Rails.logger.info(
        "[RingCentral Forward] #{message} #{data.inspect}"
      )
    end
  end
end