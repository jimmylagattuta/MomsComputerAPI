# app/channels/ask_mom_stream_channel.rb
# frozen_string_literal: true

class AskMomStreamChannel < ApplicationCable::Channel
  def subscribed
    stream_id = normalized_stream_id(params[:stream_id])

    unless current_user.present? && stream_id.present?
      Rails.logger.warn(
        "[AskMomStreamChannel] rejected subscription " \
        "user_id=#{current_user&.id || 'none'} stream_id=#{params[:stream_id].inspect}"
      )

      return reject
    end

    stream_from stream_name(stream_id)

    Rails.logger.info(
      "[AskMomStreamChannel] subscribed " \
      "user_id=#{current_user.id} stream_id=#{stream_id}"
    )
  end

  def unsubscribed
    Rails.logger.info(
      "[AskMomStreamChannel] unsubscribed user_id=#{current_user&.id || 'none'}"
    )
  end

  private

  def normalized_stream_id(value)
    candidate = value.to_s.strip

    return nil if candidate.empty?
    return nil if candidate.length > 128
    return nil unless candidate.match?(/\A[a-zA-Z0-9_-]+\z/)

    candidate
  end

  def stream_name(stream_id)
    "ask_mom_stream:#{current_user.id}:#{stream_id}"
  end
end