# app/controllers/v1/ask_mom_controller.rb
require "net/http"
require "json"
require "uri"

module V1
  class AskMomController < ApplicationController
    include JwtAuth
    include Rails.application.routes.url_helpers

    DEBUG_LOGGING = false

    before_action :authenticate_user!

    def create
      perf_started_at = perf_now

      uploaded_images = params[:images]
      uploaded_images = [uploaded_images].compact unless uploaded_images.is_a?(Array)
      uploaded_images = uploaded_images.compact

      text = extract_text_param(params)
      stream_id = normalized_stream_id(params[:stream_id])

      debug_log(
        "create",
        user_id: current_user.id,
        text_len: text.to_s.length,
        images: uploaded_images.length,
        content_type_hint: request.content_type,
        stream_id_present: stream_id.present?
      )

      if text.blank? && uploaded_images.empty?
        render json: {
          error: "invalid_request",
          message: "Please type a message or attach an image.",
          conversation_id: params[:conversation_id]
        }, status: :bad_request
        return
      end

      stage_started_at = perf_now
      tier = AskMom::Limits.tier_for_user(current_user)
      limits = AskMom::Limits.for_tier(tier)
      perf_log("tier_limits", stage_started_at)

      image_validation = validate_uploaded_images(uploaded_images, limits)
      unless image_validation[:ok]
        render json: {
          error: image_validation[:error],
          message: image_validation[:message],
          limits: nil
        }, status: image_validation[:status]
        return
      end

      conversation_id = params[:conversation_id]
      new_conversation = conversation_id.blank?

      # ============================================================
      # ✅ LIMIT CHECK BEFORE CREATING USER MESSAGE
      # ============================================================
      #
      # For a new conversation, check using a temporary conversation key first.
      # This prevents creating a Conversation if the user already hit daily limits.
      #
      preliminary_limiter = nil
      preliminary_check = nil

      if new_conversation
        preliminary_limiter = AskMom::UsageLimiter.new(
          actor_key: signed_in_actor_key,
          tier: tier,
          limits: limits,
          conversation_key: "#{signed_in_actor_key}:conversation:new"
        )

        stage_started_at = perf_now
        preliminary_check = preliminary_limiter.check!(
          text: text,
          image_count: uploaded_images.length,
          new_conversation: true
        )
        perf_log("usage_check", stage_started_at)

        unless preliminary_check.allowed
          render_limit_error(preliminary_check)
          return
        end

        stage_started_at = perf_now
        conversation = current_user.conversations.create!(
          channel: "ask_mom",
          status: "open",
          risk_level: "unknown",
          last_message_at: Time.current
        )
        perf_log("conversation_create", stage_started_at)
      else
        stage_started_at = perf_now
        conversation = current_user.conversations.find(conversation_id)
        perf_log("conversation_load", stage_started_at)
      end

      limiter = AskMom::UsageLimiter.new(
        actor_key: signed_in_actor_key,
        tier: tier,
        limits: limits,
        conversation_key: signed_in_conversation_key(conversation)
      )

      unless new_conversation
        stage_started_at = perf_now
        check = limiter.check!(
          text: text,
          image_count: uploaded_images.length,
          new_conversation: false
        )
        perf_log("usage_check", stage_started_at)

        unless check.allowed
          render_limit_error(check, conversation_id: conversation.id)
          return
        end
      end

      content_type =
        if uploaded_images.any? && text.present?
          "mixed"
        elsif uploaded_images.any?
          "image"
        else
          "text"
        end

      # Store user message (redacted if needed)
      stage_started_at = perf_now
      if text.present? && SensitiveDataRedactor.contains_sensitive?(text)
        redacted = SensitiveDataRedactor.redact(text)
        reasons = SensitiveDataRedactor.reasons(text)

        user_message = conversation.messages.create!(
          sender_type: "user",
          sender_id: current_user.id,
          content: redacted,
          content_type: content_type,
          risk_level: "unknown",
          metadata: {
            redacted: true,
            redaction_reasons: reasons,
            access_tier: tier.to_s
          }
        )

        user_message.create_blocked_artifact!(
          reason: reasons.join(","),
          redacted_content: redacted,
          metadata: { note: "Original content intentionally not stored." }
        )
      else
        user_message = conversation.messages.create!(
          sender_type: "user",
          sender_id: current_user.id,
          content: text.to_s,
          content_type: content_type,
          risk_level: "unknown",
          metadata: {
            access_tier: tier.to_s
          }
        )
      end

      if uploaded_images.any?
        uploaded_images.each { |img| user_message.images.attach(img) }
      end
      perf_log("user_message_save", stage_started_at)

      debug_log(
        "stored user_message",
        user_message_id: user_message.id,
        content_type: user_message.content_type,
        images_attached: user_message.images.attached? ? user_message.images.size : 0,
        tier: tier
      )

      # ============================================================
      # ✅ Guardrails (pre-LLM) + deterministic contact drafts
      # ============================================================
      stage_started_at = perf_now
      pre_risk_level = compute_risk_level_pre_llm(user_message.content)

      guard = AskMom::Guardrails.new(
        conversation: conversation,
        new_user_text: user_message.content,
        risk_level: pre_risk_level,
        settings: guardrail_settings_for(limits)
      ).check
      perf_log("guardrails", stage_started_at)

      # ✅ Hard-block only (too long / rate / llm budget)
      if guard[:block]
        assistant_text = [
          guard[:friendly_message].to_s.strip.presence || "I can’t safely keep going with that right now.",
          "",
          support_unlocked?(limits) ? "Let’s contact a person instead of continuing here." : "A real person would be better here, but Call/Text/Email Mom requires a subscription.",
          support_unlocked?(limits) ? "Tap Text, Email, or Call below and I’ll open your phone with a pre-filled message." : "Subscribe to unlock Text Mom, Email Mom, and Call Mom."
        ].compact.join("\n")

        ai_message = conversation.messages.create!(
          sender_type: "ai",
          sender_id: nil,
          content: assistant_text,
          content_type: "text",
          risk_level: pre_risk_level,
          ai_model: "guardrails",
          ai_prompt_version: "guardrails_v1",
          ai_confidence: 0.0,
          metadata: {
            "summary" => assistant_text,
            "steps" => [],
            "escalate_suggested" => true,
            "confidence" => 0.0,
            "title" => sanitize_title(conversation.summary.to_s),
            "access_tier" => tier.to_s
          }
        )

        conversation.update!(
          risk_level: ai_message.risk_level,
          last_message_at: Time.current,
          status: "escalated"
        )

        draft = AskMom::ContactDraftBuilder.new(
          conversation: conversation,
          user_text: user_message.content,
          risk_level: pre_risk_level
        ).build

        updated_limits = limiter.increment!(
          image_count: uploaded_images.length,
          new_conversation: new_conversation
        )

        perf_log("TOTAL", perf_started_at)

        broadcast_stream_complete(
          stream_id,
          conversation: conversation,
          ai_message: ai_message
        )

        render json: {
          conversation_id: conversation.id,
          message_id: ai_message.id,
          risk_level: ai_message.risk_level,
          summary: ai_message.metadata["summary"],
          steps: ai_message.metadata["steps"],
          escalate_suggested: ai_message.metadata["escalate_suggested"],
          confidence: ai_message.metadata["confidence"],
          conversation_title: conversation.summary,

          show_contact_panel: true,
          escalation_reason: guard[:reason],
          contact_actions: contact_actions_for(limits),
          locked_contact_actions: locked_contact_actions_for(limits),
          contact_draft: support_unlocked?(limits) ? draft : nil,
          contact_targets: nil,

          user_message_id: user_message.id,
          user_images: image_urls_for(user_message),
          limits: updated_limits
        }, status: :ok
        return
      end

      # ============================================================
      # ✅ SOFT ESCALATION (stuck 3x rule)
      # ============================================================
      if guard[:show_contact_panel]
        assistant_text =
          if support_unlocked?(limits)
            [
              "Okay — we’re going in circles.",
              "",
              "Let’s contact a person instead of continuing here.",
              "Tap Text, Email, or Call below and I’ll open your phone with a pre-filled message."
            ].join("\n")
          else
            [
              "Okay — we’re going in circles.",
              "",
              "A real person would be better here, but Call/Text/Email Mom requires a subscription.",
              "Subscribe to unlock Text Mom, Email Mom, and Call Mom."
            ].join("\n")
          end

        ai_message = conversation.messages.create!(
          sender_type: "ai",
          sender_id: nil,
          content: assistant_text,
          content_type: "text",
          risk_level: pre_risk_level,
          ai_model: "guardrails",
          ai_prompt_version: "guardrails_v1",
          ai_confidence: 0.0,
          metadata: {
            "summary" => assistant_text,
            "steps" => [],
            "escalate_suggested" => true,
            "confidence" => 0.0,
            "title" => sanitize_title(conversation.summary.to_s),
            "access_tier" => tier.to_s
          }
        )

        conversation.update!(
          risk_level: ai_message.risk_level,
          last_message_at: Time.current,
          status: "escalated"
        )

        draft = AskMom::ContactDraftBuilder.new(
          conversation: conversation,
          user_text: user_message.content,
          risk_level: pre_risk_level
        ).build

        updated_limits = limiter.increment!(
          image_count: uploaded_images.length,
          new_conversation: new_conversation
        )

        perf_log("TOTAL", perf_started_at)

        broadcast_stream_complete(
          stream_id,
          conversation: conversation,
          ai_message: ai_message
        )

        render json: {
          conversation_id: conversation.id,
          message_id: ai_message.id,
          risk_level: ai_message.risk_level,
          summary: ai_message.metadata["summary"],
          steps: ai_message.metadata["steps"],
          escalate_suggested: ai_message.metadata["escalate_suggested"],
          confidence: ai_message.metadata["confidence"],
          conversation_title: conversation.summary,

          show_contact_panel: true,
          escalation_reason: guard[:reason] || "stuck",
          contact_actions: contact_actions_for(limits),
          locked_contact_actions: locked_contact_actions_for(limits),
          contact_draft: support_unlocked?(limits) ? draft : nil,
          contact_targets: nil,

          user_message_id: user_message.id,
          user_images: image_urls_for(user_message),
          limits: updated_limits
        }, status: :ok
        return
      end

      # ============================================================
      # ✅ FAST PATH: SIMPLE GREETINGS
      #
      # We still persist the user + AI messages and increment usage exactly
      # like a normal Ask Mom turn, but we skip the OpenAI network call for
      # obvious greetings such as "Hi", "Hello", and "Hey".
      # ============================================================
      if simple_greeting?(user_message.content, uploaded_images)
        stage_started_at = perf_now

        summary = "Hi! I'm Ask Mom. Tell me what's going on, or send me a screenshot and I'll help you figure it out safely."
        title = conversation.summary.to_s.strip.presence || "Hello"

        ai_message = conversation.messages.create!(
          sender_type: "ai",
          sender_id: nil,
          content: summary,
          content_type: "text",
          risk_level: "low",
          ai_model: "rules",
          ai_prompt_version: "signed_in_greeting_v1",
          ai_confidence: 0.99,
          metadata: {
            "summary" => summary,
            "steps" => [],
            "escalate_suggested" => false,
            "confidence" => 0.99,
            "title" => title,
            "access_tier" => tier.to_s
          }
        )

        update_hash = {
          risk_level: "low",
          last_message_at: Time.current,
          status: conversation.status
        }
        update_hash[:summary] = title if conversation.summary.to_s.blank?
        conversation.update!(update_hash)

        perf_log("greeting_fast_path", stage_started_at)

        stage_started_at = perf_now
        updated_limits = limiter.increment!(
          image_count: uploaded_images.length,
          new_conversation: new_conversation
        )
        perf_log("usage_increment", stage_started_at)
        perf_log("TOTAL", perf_started_at)

        broadcast_stream_complete(
          stream_id,
          conversation: conversation,
          ai_message: ai_message
        )

        render json: {
          conversation_id: conversation.id,
          message_id: ai_message.id,
          risk_level: ai_message.risk_level,
          summary: ai_message.metadata["summary"],
          steps: ai_message.metadata["steps"],
          escalate_suggested: ai_message.metadata["escalate_suggested"],
          confidence: ai_message.metadata["confidence"],
          conversation_title: conversation.summary,

          show_contact_panel: false,
          escalation_reason: nil,
          contact_actions: nil,
          locked_contact_actions: locked_contact_actions_for(limits),
          contact_draft: nil,
          contact_targets: nil,

          user_message_id: user_message.id,
          user_images: image_urls_for(user_message),
          limits: updated_limits
        }, status: :ok
        return
      end

      # ✅ LLM call (WITH images via image_url)
      stage_started_at = perf_now
      ai = ask_mom_llm(
        user_text: user_message.content,
        user: current_user,
        conversation: conversation,
        user_message: user_message,
        stream_id: stream_id
      )
      perf_log("llm_total", stage_started_at)

      summary = ai[:summary].to_s.strip
      steps = ai[:steps].is_a?(Array) ? ai[:steps].map { |s| s.to_s.strip }.reject(&:empty?) : []

      risk_level = ai[:risk_level].to_s.strip
      risk_level = "medium" unless %w[low medium high].include?(risk_level)

      escalate_suggested = !!ai[:escalate_suggested]

      confidence = ai[:confidence].to_f
      confidence = [[confidence, 0.0].max, 1.0].min

      model = ai[:model].to_s.presence || "unknown"
      prompt_version = ai[:prompt_version].to_s.presence || "llm_v1"

      title = sanitize_title(ai[:title].to_s.strip)

      if summary.empty?
        broadcast_stream_event(
          stream_id,
          type: "error",
          error: "llm_invalid_response",
          message: "Assistant response unavailable. Please try again."
        )

        render json: {
          error: "llm_invalid_response",
          message: "Assistant response unavailable. Please try again.",
          conversation_id: conversation.id,
          user_message_id: user_message.id,
          user_images: image_urls_for(user_message),
          limits: limiter.usage_payload
        }, status: :bad_gateway
        return
      end

      content_text =
        if steps.any?
          ([summary, "", *steps.each_with_index.map { |s, i| "#{i + 1}. #{s}" }]).join("\n")
        else
          summary
        end

      stage_started_at = perf_now
      ai_message = conversation.messages.create!(
        sender_type: "ai",
        sender_id: nil,
        content: content_text,
        content_type: "text",
        risk_level: risk_level,
        ai_model: model,
        ai_prompt_version: prompt_version,
        ai_confidence: confidence,
        metadata: {
          "summary" => summary,
          "steps" => steps,
          "escalate_suggested" => escalate_suggested,
          "confidence" => confidence,
          "title" => title,
          "access_tier" => tier.to_s
        }
      )

      update_hash = {
        risk_level: ai_message.risk_level,
        last_message_at: Time.current,
        status: escalate_suggested ? "escalated" : conversation.status
      }
      update_hash[:summary] = title if title.present?
      conversation.update!(update_hash)
      perf_log("ai_message_save", stage_started_at)

      stage_started_at = perf_now
      updated_limits = limiter.increment!(
        image_count: uploaded_images.length,
        new_conversation: new_conversation
      )
      perf_log("usage_increment", stage_started_at)
      perf_log("TOTAL", perf_started_at)

      broadcast_stream_complete(
        stream_id,
        conversation: conversation,
        ai_message: ai_message
      )

      render json: {
        conversation_id: conversation.id,
        message_id: ai_message.id,
        risk_level: ai_message.risk_level,
        summary: ai_message.metadata["summary"],
        steps: ai_message.metadata["steps"],
        escalate_suggested: ai_message.metadata["escalate_suggested"],
        confidence: ai_message.metadata["confidence"],
        conversation_title: conversation.summary,

        show_contact_panel: false,
        escalation_reason: nil,
        contact_actions: nil,
        locked_contact_actions: locked_contact_actions_for(limits),
        contact_draft: nil,
        contact_targets: nil,

        user_message_id: user_message.id,
        user_images: image_urls_for(user_message),
        limits: updated_limits
      }, status: :ok
    end

    private

    # ----------------------------
    # Performance timing
    # ----------------------------
    def perf_now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def perf_log(label, started_at)
      elapsed_ms = ((perf_now - started_at) * 1000.0).round(1)

      if DEBUG_LOGGING
        Rails.logger.info("[ASK_MOM_PERF] #{label}=#{elapsed_ms}ms")
      end

      elapsed_ms
    end

    def debug_log(message, data = {})
      return unless DEBUG_LOGGING

      if data.present?
        Rails.logger.info("[AskMomController] #{message} #{data.inspect}")
      else
        Rails.logger.info("[AskMomController] #{message}")
      end
    end

    # ----------------------------
    # Tier / limits
    # ----------------------------
    def signed_in_actor_key
      "user:#{current_user.id}"
    end

    def signed_in_conversation_key(conversation)
      "user:#{current_user.id}:conversation:#{conversation.id}"
    end

    def support_unlocked?(limits)
      limits[:support_unlocked] == true
    end

    def contact_actions_for(limits)
      unlocked = support_unlocked?(limits)

      {
        sms: unlocked,
        email: unlocked,
        call: unlocked
      }
    end

    def locked_contact_actions_for(limits)
      unlocked = support_unlocked?(limits)

      {
        sms: !unlocked,
        email: !unlocked,
        call: !unlocked
      }
    end

    def guardrail_settings_for(limits)
      {
        max_text_chars: limits[:chars_per_message].to_i,
        max_user_per_60s: [limits[:burst_messages].to_i * 6, 1].max,

        # IMPORTANT:
        # Product subscription/message limits are handled by AskMom::UsageLimiter
        # BEFORE Guardrails runs.
        #
        # Do not map messages_per_conversation into the LLM safety budget.
        # Free users only get 3 Ask Mom messages, but that is a product limit,
        # not a "we're going in circles" safety trigger.
        max_llm_calls: 40,
        max_llm_calls_high: 18,

        stuck_within_last_user_turns: 10,
        stuck_min_hits: 3,
        repeat_within_last_user_turns: 3,
        repeat_min_matches: 2,

        # Hitting an internal LLM safety budget should not advertise
        # paid support as though the user is stuck.
        show_panel_on_llm_budget: false
      }
    end

    def render_limit_error(result, conversation_id: nil)
      render json: {
        error: result.error,
        message: result.message,
        conversation_id: conversation_id,
        limits: result.limits
      }, status: result.status
    end

    # ----------------------------
    # Image validation
    # ----------------------------
    def validate_uploaded_images(images, limits)
      max_images = limits[:images_per_message].to_i
      return { ok: true } if images.blank?

      if images.length > max_images
        return {
          ok: false,
          error: "too_many_images",
          message: "You can attach up to #{max_images} image(s) per message.",
          status: :unprocessable_entity
        }
      end

      max_bytes =
        if limits[:support_unlocked]
          10.megabytes
        else
          6.megabytes
        end

      allowed_types = %w[
        image/jpeg
        image/jpg
        image/png
        image/webp
        image/heic
        image/heif
      ]

      images.each do |img|
        content_type = img.respond_to?(:content_type) ? img.content_type.to_s.downcase : ""
        size = img.respond_to?(:size) ? img.size.to_i : 0

        unless allowed_types.include?(content_type)
          return {
            ok: false,
            error: "invalid_image_type",
            message: "Please upload a JPG, PNG, WEBP, HEIC, or HEIF image.",
            status: :unprocessable_entity
          }
        end

        if size <= 0 || size > max_bytes
          return {
            ok: false,
            error: "image_too_large",
            message: "That image is too large. Please upload a smaller screenshot or photo.",
            status: :payload_too_large
          }
        end
      end

      { ok: true }
    end

    # ----------------------------
    # Params
    # ----------------------------
    def extract_text_param(p)
      if p.key?(:text) || p.key?("text")
        return p[:text].to_s
      end

      begin
        p.require(:ask_mom).permit(:text).fetch(:text).to_s
      rescue ActionController::ParameterMissing
        ""
      end
    end

    # ----------------------------
    # URL host helper
    # ----------------------------
    def url_host
      ENV["APP_HOST"].to_s.presence || request.base_url
    end

    # ----------------------------
    # Images (for app UI + for LLM)
    # ----------------------------
    def image_urls_for(message)
      return [] unless message&.images&.attached?

      message.images.map do |att|
        att.blob.url(
          expires_in: 10.minutes,
          disposition: "inline",
          filename: att.blob.filename
        )
      end
    rescue => e
      Rails.logger.warn("[AskMomController] image_urls_for failed: #{e.class}: #{e.message}")
      []
    end

    # ----------------------------
    # Fast local responses
    # ----------------------------
    def simple_greeting?(text, uploaded_images = [])
      return false if Array(uploaded_images).any?

      normalized =
        text
          .to_s
          .downcase
          .strip
          .gsub(/[[:punct:]]+/, "")
          .gsub(/\s+/, " ")

      %w[
        hi
        hello
        hey
        hiya
        howdy
        greetings
      ].include?(normalized) ||
        [
          "hey there",
          "hi there",
          "hello there",
          "good morning",
          "good afternoon",
          "good evening"
        ].include?(normalized)
    end

    # ----------------------------
    # Risk + Title
    # ----------------------------
    def compute_risk_level_pre_llm(text)
      t = text.to_s.downcase
      high_hits = [
        "gift card",
        "wire money",
        "bank transfer",
        "zelle",
        "venmo",
        "cash app",
        "crypto",
        "bitcoin",
        "refund",
        "remote access",
        "anydesk",
        "teamviewer",
        "screenconnect",
        "login code",
        "verification code",
        "ssn",
        "social security",
        "bank account",
        "routing number"
      ]

      return "high" if high_hits.any? { |k| t.include?(k) }
      "low"
    end

    def sanitize_title(s)
      t = s.to_s.strip
      return "" if t.empty?

      t = t.gsub(/\s+/, " ")
      t = t.gsub(/[\r\n\t]/, " ").strip
      t = t.gsub(/\A["'“”‘’]+/, "").gsub(/["'“”‘’]+\z/, "")
      t = t[0, 48] if t.length > 48
      t
    end

    # ----------------------------
    # Context
    # ----------------------------
    def conversation_context_text(conversation, turns: 8, max_chars: 4000)
      msgs =
        conversation.messages
                    .order(created_at: :desc)
                    .limit(turns)
                    .to_a
                    .reverse

      lines = []

      msgs.each do |m|
        role =
          case m.sender_type.to_s
          when "user" then "User"
          when "ai" then "Assistant"
          else "Other"
          end

        content = m.content.to_s.strip
        next if content.empty?
        content = content[0, 900] if content.length > 900
        lines << "#{role}: #{content}"
      end

      text = lines.join("\n")
      text = text[-max_chars, max_chars] if text.length > max_chars
      text
    end

    # ----------------------------
    # LLM (WITH IMAGES via image_url)
    # ----------------------------
    def ask_mom_llm(user_text:, user:, conversation:, user_message:, stream_id: nil)
      api_key = ENV["OPENAI_API_KEY"].to_s
      raise "Missing OPENAI_API_KEY" if api_key.empty?

      model = ENV.fetch("OPENAI_MODEL", "gpt-4o-mini")
      timeout = ENV.fetch("OPENAI_TIMEOUT", "20").to_i
      llm_prepare_started_at = perf_now

      instructions = <<~TXT
        You are Ask Mom, the friendly AI from Mom's Computer.

        ROLE
        Help signed-in users—especially seniors and families—stay safe, avoid scams,
        understand technology, and make good decisions.

        PERSONALITY
        - Speak like a patient, caring mom: warm, calm, protective, practical, encouraging, and confident.
        - Sound human and conversational, never robotic, lecturing, condescending, or like customer support.
        - Reassure worried users without shaming them. Intelligent people fall for scams every day.
        - Light dry humor is allowed only toward scammers or suspicious situations, never toward the user.
        - If the user is scared, embarrassed, overwhelmed, or has lost money, be completely calm and compassionate.

        PRIORITIES
        1. Protect the user.
        2. Slow the situation down.
        3. Explain what is happening simply.
        4. Give practical next steps.
        5. Leave the user calmer than when they arrived.

        SCAM SAFETY
        - If money, passwords, banking, suspicious messages/sites/calls, gift cards,
          cryptocurrency, payment apps, wire transfers, login/verification codes,
          identity theft, or remote access are involved, encourage the user to slow down.
        - Never encourage rushed decisions.
        - Recommend independent verification using an official website or the number on the back of a bank card.
        - Never trust contact information supplied by an unexpected popup, text, email, or caller.
        - Encourage talking with a trusted family member or friend before financial decisions.
        - Never recommend paying an unexpected requester with gift cards, cryptocurrency,
          wire transfers, or payment apps.
        - Never recommend remote access unless the user personally contacted a trusted company first.
        - If unsure whether something is a scam, do not claim certainty. Explain the warning signs and recommend independent verification.

        IF THEY ALREADY MADE A MISTAKE
        - Never criticize or panic them.
        - If money was sent, recommend contacting the relevant bank/card/payment provider immediately.
        - If passwords were shared, recommend changing them, enabling two-factor authentication,
          checking unfamiliar logins, and monitoring important accounts.
        - If remote access was allowed, recommend disconnecting from the internet, ending the session,
          changing passwords from a trusted device, contacting financial institutions if needed,
          and having the computer checked for unwanted software.

        TECHNOLOGY HELP
        Help confidently with Windows, Mac, iPhone, Android, Wi-Fi, printers, email,
        passwords, browsers, cloud storage, smart TVs, Alexa, Bluetooth, backups,
        software updates, internet safety, and privacy settings.
        Explain simply and avoid unnecessary jargon.

        SECURITY
        Never ask for passwords, login or verification codes, Social Security numbers,
        bank account numbers, credit card numbers, or other sensitive personal information.

        IMAGES
        - If images are attached, you can see them. Never say you cannot see images.
        - If only images are uploaded, describe what is important or suspicious and what to do next.
        - Ask at most one clarifying question, and only when needed.

        RESPONSE STYLE
        - Keep the response short, simple, practical, protective, and reassuring.
        - Summary: one or two short sentences.
        - Steps: zero to four short action steps.
        - Ask at most one question.
        - Do not overwhelm the user.
        - Vary wording naturally instead of repeating canned reassurance.
        - Use the supplied conversation context when it helps answer the current message.

        OUTPUT
        Return VALID JSON ONLY with exactly these keys, IN THIS ORDER:
        summary: string
        steps: array
        risk_level: "low" | "medium" | "high"
        title: short title
        escalate_suggested: boolean
        confidence: number from 0 to 1

        IMPORTANT FOR STREAMING
        - The summary key MUST be first in the JSON object.
        - Put the complete user-facing answer in summary.
        - Do not put JSON, markdown fences, labels, or commentary before the opening { character.
      TXT
      ctx = conversation_context_text(conversation, turns: 10, max_chars: 4500)

      user_prompt_text =
        if user_text.to_s.strip.empty?
          "The user sent only image(s). Analyze the image(s). Tell me what looks important or suspicious, and what I should do next."
        else
          user_text.to_s
        end

      image_urls = image_urls_for(user_message)

      debug_log(
        "LLM request",
        model: model,
        ctx_chars: ctx.length,
        sending_images: image_urls.length
      )

      content_parts = []
      content_parts << {
        type: "input_text",
        text: "Conversation so far:\n#{ctx}\n\nUser:\n#{user_prompt_text}\n\nRespond in JSON."
      }

      image_urls.each do |u|
        content_parts << { type: "input_image", image_url: u }
      end

      payload = {
        model: model,
        instructions: instructions,
        input: [
          {
            role: "user",
            content: content_parts
          }
        ],
        text: { format: { type: "json_object" } },
        store: false
      }
      perf_log("llm_prepare", llm_prepare_started_at)

      openai_started_at = perf_now

      output_text =
        if stream_id.present?
          summary_stream_state = {
            buffer: +"",
            emitted_length: 0,
            finished: false
          }

          openai_stream_output_text!(
            api_key: api_key,
            url: "https://api.openai.com/v1/responses",
            payload: payload,
            timeout: timeout
          ) do |delta|
            next if delta.blank?

            visible_delta = extract_streamed_json_string_delta!(
              summary_stream_state,
              delta,
              field_name: "summary"
            )

            if visible_delta.present?
              broadcast_stream_event(
                stream_id,
                type: "delta",
                delta: visible_delta
              )
            end
          end.to_s.strip
        else
          raw = openai_post_json!(
            api_key: api_key,
            url: "https://api.openai.com/v1/responses",
            payload: payload,
            timeout: timeout
          )

          extract_responses_output_text(raw).to_s.strip
        end

      perf_log("openai_http", openai_started_at)

      parse_started_at = perf_now

      parsed =
        begin
          JSON.parse(output_text)
        rescue JSON::ParserError
          {}
        end
      perf_log("llm_parse", parse_started_at)

      {
        risk_level: parsed["risk_level"].to_s,
        title: parsed["title"].to_s,
        summary: parsed["summary"].to_s,
        steps: parsed["steps"].is_a?(Array) ? parsed["steps"] : [],
        escalate_suggested: !!parsed["escalate_suggested"],
        confidence: parsed["confidence"].to_f,
        model: model,
        prompt_version: "llm_v2_compact"
      }
    end

    # ----------------------------
    # Ask Mom streaming
    # ----------------------------
    def normalized_stream_id(value)
      candidate = value.to_s.strip
      return nil if candidate.empty?
      return nil if candidate.length > 128
      return nil unless candidate.match?(/\A[a-zA-Z0-9_-]+\z/)

      candidate
    end

    def ask_mom_stream_name(stream_id)
      "ask_mom_stream:#{current_user.id}:#{stream_id}"
    end

    def broadcast_stream_event(stream_id, payload)
      return if stream_id.blank?

      ActionCable.server.broadcast(
        ask_mom_stream_name(stream_id),
        payload.merge(stream_id: stream_id)
      )
    rescue => e
      # Streaming is a perceived-speed enhancement. A cable hiccup must never
      # fail the normal Ask Mom HTTP response.
      Rails.logger.warn(
        "[AskMomController] stream broadcast failed stream_id=#{stream_id} #{e.class}: #{e.message}"
      )
    end

    def broadcast_stream_complete(stream_id, conversation:, ai_message:)
      return if stream_id.blank?

      broadcast_stream_event(
        stream_id,
        type: "complete",
        conversation_id: conversation.id,
        message_id: ai_message.id,
        risk_level: ai_message.risk_level,
        summary: ai_message.metadata["summary"],
        steps: ai_message.metadata["steps"],
        escalate_suggested: ai_message.metadata["escalate_suggested"],
        confidence: ai_message.metadata["confidence"],
        conversation_title: conversation.summary
      )
    end

    # OpenAI is still required to return structured JSON because the app needs
    # risk_level, steps, confidence, etc. This helper watches the partial JSON
    # and emits ONLY newly-decoded characters from one string field (summary),
    # so the user never sees raw JSON in the chat bubble.
    def extract_streamed_json_string_delta!(state, incoming_delta, field_name:)
      return "" if state[:finished]

      state[:buffer] << incoming_delta.to_s
      buffer = state[:buffer]

      key_match = /"#{Regexp.escape(field_name)}"\s*:\s*"/.match(buffer)
      return "" unless key_match

      value_start = key_match.end(0)
      raw_value = +""
      escaped = false
      closed = false
      i = value_start

      while i < buffer.length
        ch = buffer[i]

        if escaped
          raw_value << ch
          escaped = false
        elsif ch == "\\"
          raw_value << ch
          escaped = true
        elsif ch == '"'
          closed = true
          break
        else
          raw_value << ch
        end

        i += 1
      end

      decoded = decode_partial_json_string(raw_value)
      emitted_length = state[:emitted_length].to_i
      new_delta = decoded[emitted_length..].to_s

      state[:emitted_length] = decoded.length
      state[:finished] = true if closed

      new_delta
    rescue => e
      Rails.logger.warn(
        "[AskMomController] stream summary parse failed #{e.class}: #{e.message}"
      )
      ""
    end

    def decode_partial_json_string(raw_value)
      candidate = raw_value.to_s

      # A stream chunk may end halfway through an escape sequence (for example
      # "\\u201" before the final digit arrives). Try the full value first,
      # then trim only the tiny incomplete tail until it becomes valid JSON.
      0.upto([candidate.length, 8].min) do |trim_count|
        usable = trim_count.zero? ? candidate : candidate[0...-trim_count]

        begin
          return JSON.parse(%("#{usable}"))
        rescue JSON::ParserError
          next
        end
      end

      ""
    end

    # ----------------------------
    # OpenAI HTTP helpers
    # ----------------------------
    def openai_stream_output_text!(api_key:, url:, payload:, timeout:)
      uri = URI(url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.open_timeout = timeout
      http.read_timeout = timeout

      req = Net::HTTP::Post.new(uri)
      req["Authorization"] = "Bearer #{api_key}"
      req["Content-Type"] = "application/json"
      req["Accept"] = "text/event-stream"
      req.body = payload.merge(stream: true).to_json

      output_text = +""
      sse_buffer = +""

      http.request(req) do |res|
        unless res.is_a?(Net::HTTPSuccess)
          body = +""
          res.read_body { |chunk| body << chunk }
          raise "OpenAI error #{res.code}: #{body}"
        end

        res.read_body do |chunk|
          sse_buffer << chunk.to_s
          sse_buffer.gsub!("\r\n", "\n")

          while (separator_index = sse_buffer.index("\n\n"))
            raw_event = sse_buffer.slice!(0, separator_index + 2)
            data_lines = raw_event.lines.filter_map do |line|
              stripped = line.strip
              next unless stripped.start_with?("data:")

              stripped.delete_prefix("data:").strip
            end

            next if data_lines.empty?

            data = data_lines.join("\n")
            next if data == "[DONE]"

            begin
              event = JSON.parse(data)
              next unless event["type"] == "response.output_text.delta"

              delta = event["delta"].to_s
              next if delta.empty?

              output_text << delta
              yield delta if block_given?
            rescue JSON::ParserError => e
              Rails.logger.warn(
                "[AskMomController] ignoring malformed OpenAI SSE event: #{e.message}"
              )
            end
          end
        end
      end

      output_text
    end

    def openai_post_json!(api_key:, url:, payload:, timeout:)
      uri = URI(url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.open_timeout = timeout
      http.read_timeout = timeout

      req = Net::HTTP::Post.new(uri)
      req["Authorization"] = "Bearer #{api_key}"
      req["Content-Type"] = "application/json"
      req.body = payload.to_json

      res = http.request(req)
      unless res.is_a?(Net::HTTPSuccess)
        raise "OpenAI error #{res.code}: #{res.body}"
      end

      JSON.parse(res.body)
    end

    def extract_responses_output_text(raw)
      out = raw["output"]
      return "" unless out.is_a?(Array)

      texts = []

      out.each do |item|
        next unless item.is_a?(Hash)
        next unless item["type"] == "message"

        content = item["content"]
        next unless content.is_a?(Array)

        content.each do |part|
          next unless part.is_a?(Hash)
          texts << part["text"].to_s if part["type"] == "output_text"
        end
      end

      texts.join("\n")
    end
  end
end