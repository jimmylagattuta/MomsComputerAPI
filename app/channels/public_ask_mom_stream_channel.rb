# app/channels/public_ask_mom_stream_channel.rb
# frozen_string_literal: true

require "digest"

class PublicAskMomStreamChannel < ApplicationCable::Channel
  STREAM_ID_PATTERN = /\A[a-zA-Z0-9_-]+\z/
  GUEST_ID_PATTERN = /\A[a-zA-Z0-9:_-]+\z/

  def subscribed
    guest_id = params[:guest_id].to_s.strip
    stream_id = params[:stream_id].to_s.strip

    unless valid_guest_id?(guest_id) && valid_stream_id?(stream_id)
      Rails.logger.warn(
        "[PublicAskMomStreamChannel] rejected invalid guest_id/stream_id"
      )
      reject
      return
    end

    guest_key = Digest::SHA256.hexdigest(guest_id)
    stream_name = "public_ask_mom_stream:#{guest_key}:#{stream_id}"

    Rails.logger.info(
      "[PublicAskMomStreamChannel] subscribed " \
      "guest_digest=#{guest_key.first(12)} stream_id=#{stream_id}"
    )

    stream_from stream_name
  end

  def unsubscribed
    Rails.logger.info("[PublicAskMomStreamChannel] unsubscribed")
  end

  private

  def valid_guest_id?(value)
    value.length.between?(8, 160) && value.match?(GUEST_ID_PATTERN)
  end

  def valid_stream_id?(value)
    value.length.between?(1, 128) && value.match?(STREAM_ID_PATTERN)
  end
end