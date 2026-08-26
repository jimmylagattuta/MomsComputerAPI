# app/controllers/v1/public_ask_mom_controller.rb
# frozen_string_literal: true

require "digest"

module V1
  class PublicAskMomController < ApplicationController
    DEBUG_LOGGING = false

    skip_before_action :authenticate_user!, raise: false

    def create
      request_started_at = perf_now

      uploaded_images = params[:images]
      uploaded_images = [uploaded_images].compact unless uploaded_images.is_a?(Array)
      uploaded_images = uploaded_images.compact

      guest_id = params[:guest_id].to_s.strip
      revenuecat_app_user_id =
        params[:revenuecat_app_user_id].to_s.strip.presence

      text = params[:text].to_s.strip
      stream_id = normalized_stream_id(params[:stream_id])

      # ============================================================
      # Request guard
      # ============================================================
      stage_started_at = perf_now

      request_guard = AskMom::PublicRequestGuard.call(
        guest_id: guest_id,
        text: text,
        images: uploaded_images
      )

      perf_log("request_guard", stage_started_at)

      unless request_guard.allowed
        perf_log("TOTAL", request_started_at)

        return render json: {
          error: request_guard.error,
          message: request_guard.message
        }, status: request_guard.status
      end

      guest_key = Digest::SHA256.hexdigest(guest_id)

      debug_log(
        "create",
        guest_id_digest: guest_key,
        revenuecat_app_user_id_present:
          revenuecat_app_user_id.present?,
        text_len: text.length,
        images: uploaded_images.length,
        stream_id_present: stream_id.present?
      )

      # ============================================================
      # Guest subscription / tier
      # ============================================================
      stage_started_at = perf_now

      anonymous_subscriber =
        ::Revenuecat::AnonymousSubscriptionActive.call(
          guest_id: guest_id,
          app_user_id: revenuecat_app_user_id
        )

      tier =
        anonymous_subscriber ? :subscriber : :guest

      # We already know the tier here, so don't resolve it again.
      limits = AskMom::Limits.for_tier(tier)

      perf_log("tier_limits", stage_started_at)

      debug_log(
        "guest_subscription_check",
        guest_id_digest: guest_key,
        revenuecat_app_user_id_present:
          revenuecat_app_user_id.present?,
        tier: tier,
        anonymous_subscriber: anonymous_subscriber
      )

      # ============================================================
      # Limiter setup / first-message check
      # ============================================================
      stage_started_at = perf_now

      limiter = AskMom::UsageLimiter.new(
        actor_key: "guest:#{guest_key}",
        tier: tier,
        limits: limits,
        conversation_key: "guest:#{guest_key}:public"
      )

      new_conversation =
        first_guest_message_today?(guest_key)

      perf_log("limiter_setup", stage_started_at)

      # ============================================================
      # Usage limit check
      # ============================================================
      stage_started_at = perf_now

      check = limiter.check!(
        text: text,
        image_count: uploaded_images.length,
        new_conversation: new_conversation
      )

      perf_log("usage_check", stage_started_at)

      unless check.allowed
        perf_log("TOTAL", request_started_at)

        return render json: {
          error: check.error,
          message: check.message,
          limits: check.limits
        }, status: check.status
      end

      # ============================================================
      # Public image upload
      # ============================================================
      stage_started_at = perf_now

      image_urls =
        if uploaded_images.any?
          AskMom::PublicImageUploader.call(
            images: uploaded_images
          )
        else
          []
        end

      perf_log("image_upload", stage_started_at)

      # ============================================================
      # Ask Mom responder
      # ============================================================
      stage_started_at = perf_now

      on_summary_delta =
        if stream_id.present?
          lambda do |delta|
            broadcast_public_stream_event(
              guest_key,
              stream_id,
              type: "delta",
              delta: delta
            )
          end
        end

      ai =
        AskMom::PublicResponder.new(
          text: text,
          image_urls: image_urls,
          on_summary_delta: on_summary_delta
        ).call

      perf_log("public_responder", stage_started_at)

      # ============================================================
      # Response normalization
      # ============================================================
      stage_started_at = perf_now

      summary = ai[:summary].to_s.strip

      steps =
        if ai[:steps].is_a?(Array)
          ai[:steps]
            .map(&:to_s)
            .reject(&:blank?)
        else
          []
        end

      perf_log(
        "response_normalization",
        stage_started_at
      )

      if summary.blank?
        stage_started_at = perf_now

        usage_payload =
          limiter.usage_payload

        perf_log(
          "usage_payload_on_error",
          stage_started_at
        )

        broadcast_public_stream_event(
          guest_key,
          stream_id,
          type: "error",
          error: "assistant_unavailable",
          message:
            "Ask Mom could not answer right now. Please try again."
        )

        perf_log("TOTAL", request_started_at)

        return render json: {
          error: "assistant_unavailable",
          message:
            "Ask Mom could not answer right now. Please try again.",
          limits: usage_payload
        }, status: :bad_gateway
      end

      # ============================================================
      # Usage increment
      # ============================================================
      stage_started_at = perf_now

      updated_limits =
        limiter.increment!(
          image_count: uploaded_images.length,
          new_conversation: new_conversation
        )

      perf_log("usage_increment", stage_started_at)

      # Complete event is useful even for local fast-path answers
      # because it replaces any partial summary with the final
      # structured answer.
      broadcast_public_stream_event(
        guest_key,
        stream_id,
        type: "complete",
        risk_level: ai[:risk_level],
        summary: summary,
        steps: steps,
        escalate_suggested:
          !!ai[:escalate_suggested],
        confidence:
          ai[:confidence].to_f,
        show_contact_panel: false,
        escalation_reason: nil,
        limits: updated_limits
      )

      # ============================================================
      # Total request time
      # ============================================================
      perf_log("TOTAL", request_started_at)

      render json: {
        guest_id: guest_id,
        risk_level: ai[:risk_level],
        summary: summary,
        steps: steps,
        escalate_suggested:
          !!ai[:escalate_suggested],
        confidence:
          ai[:confidence].to_f,
        show_contact_panel: false,
        escalation_reason: nil,
        limits: updated_limits
      }, status: :ok
    rescue => e
      if defined?(request_started_at) &&
         request_started_at
        perf_log(
          "TOTAL_ERROR",
          request_started_at
        )
      end

      if defined?(guest_key) &&
         guest_key.present? &&
         defined?(stream_id) &&
         stream_id.present?

        broadcast_public_stream_event(
          guest_key,
          stream_id,
          type: "error",
          error: "public_ask_mom_failed",
          message:
            "Ask Mom could not answer right now. Please try again."
        )
      end

      Rails.logger.error(
        "[PUBLIC_ASK_MOM] #{e.class}: #{e.message}"
      )

      if e.backtrace
        Rails.logger.error(
          e.backtrace.first(12).join("\n")
        )
      end

      render json: {
        error: "public_ask_mom_failed",
        message:
          "Ask Mom could not answer right now. Please try again."
      }, status: :internal_server_error
    end

    private

    # ============================================================
    # Public Ask Mom streaming
    # ============================================================

    def normalized_stream_id(value)
      candidate =
        value.to_s.strip

      return nil if candidate.empty?
      return nil if candidate.length > 128

      return nil unless candidate.match?(
        /\A[a-zA-Z0-9_-]+\z/
      )

      candidate
    end

    def public_stream_name(
      guest_key,
      stream_id
    )
      "public_ask_mom_stream:" \
        "#{guest_key}:" \
        "#{stream_id}"
    end

    def broadcast_public_stream_event(
      guest_key,
      stream_id,
      payload
    )
      return if guest_key.blank? ||
                stream_id.blank?

      ActionCable.server.broadcast(
        public_stream_name(
          guest_key,
          stream_id
        ),
        payload.merge(
          stream_id: stream_id
        )
      )
    rescue => e
      # Streaming must never make the normal HTTP request fail.
      Rails.logger.warn(
        "[PUBLIC_ASK_MOM] stream broadcast failed " \
        "guest_digest=#{guest_key.to_s.first(12)} " \
        "stream_id=#{stream_id} " \
        "#{e.class}: #{e.message}"
      )
    end

    # ============================================================
    # Performance instrumentation
    # ============================================================

    def perf_now
      Process.clock_gettime(
        Process::CLOCK_MONOTONIC
      )
    end

    def perf_log(stage, started_at)
      elapsed_ms =
        (perf_now - started_at) *
        1000.0

      if DEBUG_LOGGING
        Rails.logger.info(
          "[PUBLIC_ASK_MOM_PERF] " \
          "#{stage}=" \
          "#{format('%.1f', elapsed_ms)}ms"
        )
      end

      elapsed_ms
    end

    def debug_log(message, data = {})
      return unless DEBUG_LOGGING

      if data.present?
        Rails.logger.info(
          "[PUBLIC_ASK_MOM] " \
          "#{message} " \
          "#{data.inspect}"
        )
      else
        Rails.logger.info(
          "[PUBLIC_ASK_MOM] #{message}"
        )
      end
    end

    def first_guest_message_today?(
      guest_key
    )
      key =
        "ask_mom:conversation:" \
        "#{Date.current.iso8601}:" \
        "guest:#{guest_key}:public"

      raw =
        Rails.cache.read(key)

      raw.blank? ||
        raw[
          "messages_used_in_conversation"
        ].to_i <= 0
    rescue => e
      Rails.logger.warn(
        "[PUBLIC_ASK_MOM] " \
        "first_guest_message_today? failed: " \
        "#{e.class} - #{e.message}"
      )

      true
    end
  end
end