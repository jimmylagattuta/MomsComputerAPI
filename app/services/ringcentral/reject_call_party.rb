# app/services/ringcentral/reject_call_party.rb

require "ringcentral"

module Ringcentral
  class RejectCallParty
    DEBUG_LOGGING = false

    def self.call(event)
      new(event).call
    end

    def initialize(event)
      @event = event
    end

    def call
      if event.telephony_session_id.blank?
        return failure!("missing_telephony_session_id")
      end

      return failure!("missing_party_id") if event.party_id.blank?

      debug_log(
        "starting",
        event_id: event.id,
        caller_phone_present: event.caller_phone.present?
      )

      rc = RingCentral.new(
        ENV.fetch("RINGCENTRAL_CLIENT_ID"),
        ENV.fetch("RINGCENTRAL_CLIENT_SECRET"),
        ENV.fetch("RINGCENTRAL_SERVER_URL")
      )

      rc.authorize(jwt: ENV.fetch("RINGCENTRAL_JWT"))

      path =
        "/restapi/v1.0/account/~/telephony/sessions/" \
        "#{event.telephony_session_id}/parties/#{event.party_id}/reject"

      response = rc.post(path, payload: {})

      debug_log(
        "success",
        event_id: event.id
      )

      {
        success: true,
        response: response.body
      }
    rescue StandardError => e
      Rails.logger.error(
        "[RingCentral Reject] FAILED " \
        "event_id=#{event.id} #{e.class}: #{e.message}"
      )

      Rails.logger.error(
        e.backtrace.first(10).join("\n")
      ) if e.backtrace.present?

      {
        success: false,
        error_class: e.class.name,
        error_message: e.message
      }
    end

    private

    attr_reader :event

    def failure!(reason)
      Rails.logger.error(
        "[RingCentral Reject] Cannot reject call " \
        "event_id=#{event.id} reason=#{reason}"
      )

      {
        success: false,
        error_class: "ValidationError",
        error_message: reason
      }
    end

    def debug_log(message, data = {})
      return unless DEBUG_LOGGING

      Rails.logger.info(
        "[RingCentral Reject] #{message} #{data.inspect}"
      )
    end
  end
end