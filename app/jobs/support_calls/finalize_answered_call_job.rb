module SupportCalls
  class FinalizeAnsweredCallJob < ApplicationJob
    queue_as :default

    DEBUG_LOGGING = false

    def perform(support_call_session_id)
      session = SupportCallSession.find_by(id: support_call_session_id)

      unless session.present?
        debug_log(
          "session missing",
          session_id: support_call_session_id
        )

        return false
      end

      session.reload

      unless session.answered?
        debug_log(
          "skipped not answered",
          session_id: session.id
        )

        return false
      end

      unless session.ended?
        debug_log(
          "skipped not ended",
          session_id: session.id
        )

        return false
      end

      if session.charged?
        debug_log(
          "skipped already charged",
          session_id: session.id,
          charged_at: session.charged_at,
          chargeable: session.chargeable
        )

        return false
      end

      if session.buffer_expires_at.present? &&
         session.buffer_expires_at > Time.current
        debug_log(
          "buffer still active; rescheduling",
          session_id: session.id,
          buffer_expires_at: session.buffer_expires_at
        )

        self.class
          .set(wait_until: session.buffer_expires_at)
          .perform_later(session.id)

        return false
      end

      if session.newer_answered_reconnect_exists?
        debug_log(
          "skipped superseded by newer answered reconnect",
          session_id: session.id,
          user_id: session.user_id
        )

        return false
      end

      charged = session.mark_chargeable!

      session.reload
      cycle = session.support_call_cycle.reload

      unless charged
        debug_log(
          "charge skipped by session guard",
          session_id: session.id,
          user_id: session.user_id,
          chargeable: session.chargeable,
          charged_at: session.charged_at,
          calls_used: cycle.calls_used,
          calls_allowed: cycle.calls_allowed
        )

        return false
      end

      debug_log(
        "charged answered support call",
        session_id: session.id,
        user_id: session.user_id,
        calls_used: cycle.calls_used,
        calls_allowed: cycle.calls_allowed
      )

      true
    rescue StandardError => e
      Rails.logger.error(
        "[SupportCalls::FinalizeAnsweredCallJob] FAILED " \
        "session_id=#{support_call_session_id} " \
        "#{e.class}: #{e.message}"
      )

      Rails.logger.error(
        e.backtrace.first(10).join("\n")
      ) if e.backtrace.present?

      raise
    end

    private

    def debug_log(message, data = {})
      return unless DEBUG_LOGGING

      if data.present?
        Rails.logger.info(
          "[SupportCalls::FinalizeAnsweredCallJob] " \
          "#{message} #{data.inspect}"
        )
      else
        Rails.logger.info(
          "[SupportCalls::FinalizeAnsweredCallJob] #{message}"
        )
      end
    end
  end
end