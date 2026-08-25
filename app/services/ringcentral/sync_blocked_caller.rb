# app/services/ringcentral/sync_blocked_caller.rb

module Ringcentral
  class SyncBlockedCaller
    DEBUG_LOGGING = false

    def self.call(user_arg = nil, time = Time.current, user: nil)
      resolved_user = user_arg || user

      new(resolved_user, time).call
    end

    def initialize(user, time = Time.current)
      @user = user
      @time = time
    end

    def call
      return failure!("missing_user") unless user.present?
      return failure!("missing_phone") if normalized_phone.blank?

      if user.support_calls_unlimited?
        debug_log(
          "unlimited support calls; keeping user unblocked",
          user_id: user.id
        )

        return Ringcentral::UnblockPhoneNumber.call(normalized_phone)
      end

      cycle = current_cycle

      unless cycle.present?
        debug_log(
          "no current cycle; keeping user unblocked",
          user_id: user.id
        )

        return Ringcentral::UnblockPhoneNumber.call(normalized_phone)
      end

      if active_reconnect_buffer?
        debug_log(
          "active reconnect buffer; keeping user unblocked",
          user_id: user.id,
          cycle_id: cycle.id
        )

        return Ringcentral::UnblockPhoneNumber.call(normalized_phone)
      end

      if cycle.calls_used >= cycle.calls_allowed
        debug_log(
          "blocking over-limit user",
          user_id: user.id,
          cycle_id: cycle.id,
          calls_used: cycle.calls_used,
          calls_allowed: cycle.calls_allowed
        )

        return Ringcentral::BlockPhoneNumber.call(normalized_phone)
      end

      debug_log(
        "unblocking under-limit user",
        user_id: user.id,
        cycle_id: cycle.id,
        calls_used: cycle.calls_used,
        calls_allowed: cycle.calls_allowed
      )

      Ringcentral::UnblockPhoneNumber.call(normalized_phone)
    rescue StandardError => e
      Rails.logger.error(
        "[RingCentral Sync Blocked Caller] FAILED " \
        "user_id=#{user&.id} #{e.class}: #{e.message}"
      )

      Rails.logger.error(
        e.backtrace.first(10).join("\n")
      ) if e.backtrace.present?

      {
        success: false,
        user_id: user&.id,
        error_class: e.class.name,
        error_message: e.message
      }
    end

    private

    attr_reader :user, :time

    def current_cycle
      user.support_call_cycles
        .current_for_time(time)
        .order(cycle_start_at: :desc)
        .first
    end

    def active_reconnect_buffer?
      user.support_call_sessions
        .where("buffer_expires_at > ?", time)
        .exists?
    end

    def normalized_phone
      @normalized_phone ||= user&.phone.to_s.strip.presence
    end

    def failure!(reason)
      Rails.logger.error(
        "[RingCentral Sync Blocked Caller] Cannot sync " \
        "user_id=#{user&.id} reason=#{reason}"
      )

      {
        success: false,
        user_id: user&.id,
        error_class: "ValidationError",
        error_message: reason
      }
    end

    def debug_log(message, data = {})
      return unless DEBUG_LOGGING

      if data.present?
        Rails.logger.info(
          "[RingCentral Sync Blocked Caller] " \
          "#{message} #{data.inspect}"
        )
      else
        Rails.logger.info(
          "[RingCentral Sync Blocked Caller] #{message}"
        )
      end
    end
  end
end