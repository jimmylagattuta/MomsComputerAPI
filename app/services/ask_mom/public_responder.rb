# app/services/ask_mom/public_responder.rb
# frozen_string_literal: true

require "net/http"
require "json"
require "uri"

module AskMom
  class PublicResponder
    DEBUG_LOGGING = false
    def initialize(text:, image_urls: [], on_summary_delta: nil)
      @text = text.to_s
      @image_urls = Array(image_urls).compact
      @on_summary_delta = on_summary_delta
    end

    def call
      total_started_at = perf_now

      pre_risk_started_at = perf_now
      pre_risk_level = compute_risk_level_pre_llm(@text)
      perf_log("pre_risk", pre_risk_started_at)

      # ============================================================
      # Fast path: obvious high-risk scam language
      # ============================================================
      if pre_risk_level == "high"
        summary = "Stop here. This has scam warning signs, especially if money, codes, gift cards, crypto, or remote access are involved."
        emit_summary_delta(summary)
        perf_log("TOTAL", total_started_at)

        return {
          risk_level: "high",
          title: "Possible scam",
          summary: summary,
          steps: [
            "Do not send money, gift cards, crypto, passwords, or verification codes.",
            "Do not install remote-access apps like AnyDesk or TeamViewer.",
            "Take a screenshot and get with a trusted person before doing anything."
          ],
          escalate_suggested: true,
          confidence: 0.94,
          show_contact_panel: false,
          escalation_reason: nil,
          model: "rules",
          prompt_version: "public_rules_v1"
        }
      end

      # ============================================================
      # Fast path: simple greetings
      #
      # Do not spend several seconds calling OpenAI just to answer
      # "Hi", "Hello", "Hey", etc.
      # ============================================================
      if simple_greeting?
        summary = "Hi! I'm Ask Mom. Tell me what's going on, or send me a screenshot and I'll help you figure it out safely."
        emit_summary_delta(summary)
        perf_log("greeting_fast_path", total_started_at)
        perf_log("TOTAL", total_started_at)

        return {
          risk_level: "low",
          title: "Hello",
          summary: summary,
          steps: [],
          escalate_suggested: false,
          confidence: 0.99,
          show_contact_panel: false,
          escalation_reason: nil,
          model: "rules",
          prompt_version: "public_greeting_v1"
        }
      end

      result = ask_llm
      perf_log("TOTAL", total_started_at)
      result
    end

    private

    # ============================================================
    # Performance instrumentation
    # ============================================================

    def perf_now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def perf_log(stage, started_at)
      elapsed_ms = (perf_now - started_at) * 1000.0

      if DEBUG_LOGGING
        Rails.logger.info(
          "[PUBLIC_RESPONDER_PERF] #{stage}=#{format('%.1f', elapsed_ms)}ms"
        )
      end

      elapsed_ms
    end

    # ============================================================
    # Fast local rules
    # ============================================================

    def simple_greeting?
      return false if @image_urls.any?

      normalized =
        @text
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

    # ============================================================
    # OpenAI
    # ============================================================

    def ask_llm
      llm_total_started_at = perf_now

      api_key = ENV["OPENAI_API_KEY"].to_s
      raise "Missing OPENAI_API_KEY" if api_key.empty?

      model = ENV.fetch("OPENAI_MODEL", "gpt-4o-mini")
      timeout = ENV.fetch("OPENAI_TIMEOUT", "20").to_i

      # Keep the same Ask Mom personality and safety behavior, but avoid
      # sending hundreds of repetitive instruction lines on every request.
      instructions = <<~TXT
        You are Ask Mom, the friendly AI from Mom's Computer.

        ROLE
        Help everyday people, especially seniors and families, stay safe, avoid scams,
        understand technology, and make good decisions.

        PERSONALITY
        - Speak like a patient, caring mom: warm, calm, protective, practical, encouraging, and confident.
        - Sound human and conversational, never robotic, lecturing, condescending, or like customer support.
        - Reassure worried users without shaming them. Intelligent people fall for scams every day.
        - Light dry humor is allowed only toward scammers or suspicious situations, never toward the user.
        - If the user is scared, embarrassed, overwhelmed, or has lost money, be completely calm and compassionate.

        PUBLIC GUEST MODE
        - The user is not signed in.
        - Do not mention saved conversation history.
        - Do not claim you can call, text, or email support for them.
        - Call Mom, Text Mom, and Email Mom require creating an account and subscribing.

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
        - Put the complete user-facing opening answer in summary.
        - Do not put JSON, markdown fences, labels, or commentary before the opening { character.
      TXT

      prepare_started_at = perf_now

      user_prompt_text =
        if @text.strip.empty?
          "The user sent only image(s). Analyze the image(s). Tell them what looks important or suspicious, and what to do next."
        else
          @text
        end

      content_parts = [
        {
          type: "input_text",
          text: "User:\n#{user_prompt_text}\n\nRespond in JSON."
        }
      ]

      @image_urls.each do |url|
        content_parts << {
          type: "input_image",
          image_url: url
        }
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

      perf_log("prepare_payload", prepare_started_at)

      Rails.logger.info(
        "[PUBLIC_RESPONDER_PERF] request model=#{model} " \
        "instruction_chars=#{instructions.length} " \
        "user_chars=#{user_prompt_text.length} " \
        "images=#{@image_urls.length}"
      )

      http_started_at = perf_now

      output_text =
        if @on_summary_delta.respond_to?(:call)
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

            emit_summary_delta(visible_delta) if visible_delta.present?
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

      perf_log("openai_http", http_started_at)

      parse_started_at = perf_now

      parsed =
        begin
          JSON.parse(output_text)
        rescue JSON::ParserError
          {}
        end

      risk_level = parsed["risk_level"].to_s
      risk_level = "medium" unless %w[low medium high].include?(risk_level)

      steps =
        if parsed["steps"].is_a?(Array)
          parsed["steps"].map(&:to_s).map(&:strip).reject(&:blank?)
        else
          []
        end

      summary = parsed["summary"].to_s.strip
      summary = "I can help, but I need a little more detail. What are you seeing on the screen?" if summary.blank?

      result = {
        risk_level: risk_level,
        title: parsed["title"].to_s,
        summary: summary,
        steps: steps,
        escalate_suggested: !!parsed["escalate_suggested"],
        confidence: parsed["confidence"].to_f.clamp(0.0, 1.0),
        show_contact_panel: false,
        escalation_reason: nil,
        model: model,
        prompt_version: "public_llm_v2_compact"
      }

      perf_log("parse_response", parse_started_at)
      perf_log("llm_total", llm_total_started_at)

      result
    end

    # ============================================================
    # Streaming helpers
    # ============================================================

    def emit_summary_delta(delta)
      return unless @on_summary_delta.respond_to?(:call)
      return if delta.to_s.empty?

      @on_summary_delta.call(delta.to_s)
    rescue => e
      # Streaming is only a perceived-speed enhancement. Never let a socket
      # problem fail the normal Public Ask Mom HTTP response.
      Rails.logger.warn(
        "[PUBLIC_RESPONDER] summary stream callback failed #{e.class}: #{e.message}"
      )
    end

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
        "[PUBLIC_RESPONDER] stream summary parse failed #{e.class}: #{e.message}"
      )
      ""
    end

    def decode_partial_json_string(raw_value)
      candidate = raw_value.to_s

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
                "[PUBLIC_RESPONDER] ignoring malformed OpenAI SSE event: #{e.message}"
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