# app/services/ringcentral/drop_call_session.rb

require "ringcentral"

module Ringcentral
  class DropCallSession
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

      debug_log(
        "starting",
        event_id: event.id,
        party_present: event.party_id.present?,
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
        "#{event.telephony_session_id}"

      response = rc.delete(path)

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
        "[RingCentral Drop Session] FAILED " \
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
        "[RingCentral Drop Session] Cannot drop call session " \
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
        "[RingCentral Drop Session] #{message} #{data.inspect}"
      )
    end
  end
end