# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[7.2].define(version: 2026_10_09_194857) do
  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "attachments", force: :cascade do |t|
    t.integer "message_id", null: false
    t.string "attachment_type"
    t.string "filename"
    t.string "content_type"
    t.integer "byte_size"
    t.string "sha256"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["message_id"], name: "index_attachments_on_message_id"
  end

  create_table "audit_events", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "event_type"
    t.string "ip"
    t.string "user_agent"
    t.json "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_audit_events_on_user_id"
  end

  create_table "blocked_artifacts", force: :cascade do |t|
    t.integer "message_id", null: false
    t.string "reason"
    t.text "redacted_content"
    t.json "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["message_id"], name: "index_blocked_artifacts_on_message_id"
  end

  create_table "consent_records", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "kind"
    t.boolean "granted"
    t.datetime "granted_at"
    t.json "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_consent_records_on_user_id"
  end

  create_table "conversations", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "channel"
    t.string "status"
    t.string "risk_level"
    t.text "summary"
    t.datetime "last_message_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_conversations_on_user_id"
  end

  create_table "devices", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "platform"
    t.string "device_name"
    t.string "os_version"
    t.string "app_version"
    t.string "push_token"
    t.string "last_ip"
    t.datetime "last_seen_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_devices_on_user_id"
  end

  create_table "entitlements", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "key"
    t.boolean "enabled"
    t.string "source"
    t.datetime "expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_entitlements_on_user_id"
  end

  create_table "escalation_tickets", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "conversation_id", null: false
    t.string "status"
    t.string "priority"
    t.integer "assigned_agent_id"
    t.string "reason"
    t.text "summary"
    t.text "resolution_notes"
    t.datetime "first_response_at"
    t.datetime "resolved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["conversation_id"], name: "index_escalation_tickets_on_conversation_id"
    t.index ["user_id"], name: "index_escalation_tickets_on_user_id"
  end

  create_table "gift_codes", force: :cascade do |t|
    t.string "code", null: false
    t.string "duration", null: false
    t.bigint "redeemed_by_id"
    t.datetime "redeemed_at"
    t.datetime "expires_at"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "revenuecat_app_user_id"
    t.datetime "redemption_started_at"
    t.string "grant_status"
    t.index ["code"], name: "index_gift_codes_on_code", unique: true
    t.index ["grant_status"], name: "index_gift_codes_on_grant_status"
    t.index ["redeemed_by_id"], name: "index_gift_codes_on_redeemed_by_id"
    t.index ["revenuecat_app_user_id"], name: "index_gift_codes_on_revenuecat_app_user_id"
  end

  create_table "messages", force: :cascade do |t|
    t.integer "conversation_id", null: false
    t.string "sender_type"
    t.integer "sender_id"
    t.text "content"
    t.string "content_type"
    t.string "risk_level"
    t.string "ai_model"
    t.string "ai_prompt_version"
    t.decimal "ai_confidence"
    t.json "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["conversation_id"], name: "index_messages_on_conversation_id"
  end

  create_table "plans", force: :cascade do |t|
    t.string "name"
    t.integer "price_cents"
    t.string "billing_period"
    t.integer "trial_days"
    t.boolean "active"
    t.json "features", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "provider_product_id"
    t.index ["provider_product_id"], name: "index_plans_on_provider_product_id", unique: true
  end

  create_table "revenuecat_customer_links", force: :cascade do |t|
    t.integer "user_id"
    t.string "app_user_id", null: false
    t.string "original_app_user_id"
    t.string "guest_id"
    t.string "status", default: "anonymous", null: false
    t.string "last_event_id"
    t.string "last_event_type"
    t.string "product_id"
    t.string "entitlement_key"
    t.string "store"
    t.string "environment"
    t.datetime "expiration_at"
    t.datetime "linked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["app_user_id"], name: "index_revenuecat_customer_links_on_app_user_id", unique: true
    t.index ["guest_id"], name: "index_revenuecat_customer_links_on_guest_id"
    t.index ["original_app_user_id"], name: "index_revenuecat_customer_links_on_original_app_user_id"
    t.index ["status"], name: "index_revenuecat_customer_links_on_status"
    t.index ["user_id", "app_user_id"], name: "index_revenuecat_customer_links_on_user_id_and_app_user_id"
    t.index ["user_id"], name: "index_revenuecat_customer_links_on_user_id"
  end

  create_table "revenuecat_events", force: :cascade do |t|
    t.integer "user_id"
    t.string "event_id"
    t.string "event_type"
    t.string "app_user_id"
    t.string "product_id"
    t.string "entitlement_key"
    t.string "transaction_id"
    t.string "original_transaction_id"
    t.string "store"
    t.string "environment"
    t.integer "price_cents"
    t.string "currency"
    t.datetime "purchased_at"
    t.datetime "expiration_at"
    t.json "raw_payload", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["app_user_id"], name: "index_revenuecat_events_on_app_user_id"
    t.index ["created_at"], name: "index_revenuecat_events_on_created_at"
    t.index ["event_id"], name: "index_revenuecat_events_on_event_id", unique: true
    t.index ["event_type"], name: "index_revenuecat_events_on_event_type"
    t.index ["original_transaction_id"], name: "index_revenuecat_events_on_original_transaction_id"
    t.index ["transaction_id"], name: "index_revenuecat_events_on_transaction_id"
    t.index ["user_id"], name: "index_revenuecat_events_on_user_id"
  end

  create_table "revoked_tokens", force: :cascade do |t|
    t.string "jti"
    t.datetime "expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "ringcentral_subscriptions", force: :cascade do |t|
    t.string "subscription_id", null: false
    t.string "status"
    t.json "event_filters", default: [], null: false
    t.string "delivery_transport_type"
    t.string "delivery_address"
    t.integer "expires_in"
    t.datetime "expiration_time"
    t.datetime "creation_time"
    t.datetime "last_seen_at"
    t.datetime "last_renewed_at"
    t.json "raw_payload", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["delivery_address"], name: "index_ringcentral_subscriptions_on_delivery_address"
    t.index ["expiration_time"], name: "index_ringcentral_subscriptions_on_expiration_time"
    t.index ["status"], name: "index_ringcentral_subscriptions_on_status"
    t.index ["subscription_id"], name: "index_ringcentral_subscriptions_on_subscription_id", unique: true
  end

  create_table "ringcentral_webhook_events", force: :cascade do |t|
    t.string "event_type"
    t.string "telephony_session_id"
    t.string "party_id"
    t.string "direction"
    t.string "status"
    t.string "caller_phone"
    t.json "raw_payload", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "to_phone"
    t.string "extension_id"
    t.string "to_name"
    t.boolean "processed", default: false, null: false
    t.datetime "processed_at"
    t.string "processing_result"
    t.index ["caller_phone"], name: "index_ringcentral_webhook_events_on_caller_phone"
    t.index ["extension_id"], name: "index_ringcentral_webhook_events_on_extension_id"
    t.index ["party_id"], name: "index_ringcentral_webhook_events_on_party_id"
    t.index ["processed"], name: "index_ringcentral_webhook_events_on_processed"
    t.index ["status"], name: "index_ringcentral_webhook_events_on_status"
    t.index ["telephony_session_id", "party_id", "processed"], name: "index_rc_events_on_session_party_processed"
    t.index ["telephony_session_id"], name: "index_ringcentral_webhook_events_on_telephony_session_id"
    t.index ["to_phone"], name: "index_ringcentral_webhook_events_on_to_phone"
  end

  create_table "subscription_transactions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "subscription_id"
    t.integer "revenuecat_event_id"
    t.string "provider"
    t.string "event_type"
    t.string "product_id"
    t.string "entitlement_key"
    t.string "transaction_id"
    t.string "original_transaction_id"
    t.string "store"
    t.string "environment"
    t.integer "price_cents"
    t.string "currency"
    t.datetime "purchased_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["environment"], name: "index_subscription_transactions_on_environment"
    t.index ["original_transaction_id"], name: "index_subscription_transactions_on_original_transaction_id"
    t.index ["product_id"], name: "index_subscription_transactions_on_product_id"
    t.index ["purchased_at"], name: "index_subscription_transactions_on_purchased_at"
    t.index ["revenuecat_event_id"], name: "index_subscription_transactions_on_revenuecat_event_id"
    t.index ["store"], name: "index_subscription_transactions_on_store"
    t.index ["subscription_id"], name: "index_subscription_transactions_on_subscription_id"
    t.index ["transaction_id"], name: "index_subscription_transactions_on_transaction_id", unique: true
    t.index ["user_id", "purchased_at"], name: "index_subscription_transactions_on_user_id_and_purchased_at"
    t.index ["user_id"], name: "index_subscription_transactions_on_user_id"
  end

  create_table "subscriptions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "plan_id", null: false
    t.string "provider"
    t.string "provider_subscription_id"
    t.string "status"
    t.datetime "current_period_start"
    t.datetime "current_period_end"
    t.boolean "cancel_at_period_end"
    t.datetime "last_validated_at"
    t.text "receipt_data"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "revenuecat_app_user_id"
    t.string "revenuecat_original_app_user_id"
    t.string "product_id"
    t.string "entitlement_key"
    t.string "store"
    t.string "environment"
    t.string "transaction_id"
    t.string "original_transaction_id"
    t.integer "price_cents"
    t.string "currency"
    t.string "billing_period"
    t.datetime "cancelled_at"
    t.datetime "billing_issue_at"
    t.datetime "expired_at"
    t.index ["environment"], name: "index_subscriptions_on_environment"
    t.index ["original_transaction_id"], name: "index_subscriptions_on_original_transaction_id"
    t.index ["plan_id"], name: "index_subscriptions_on_plan_id"
    t.index ["product_id"], name: "index_subscriptions_on_product_id"
    t.index ["revenuecat_app_user_id"], name: "index_subscriptions_on_revenuecat_app_user_id"
    t.index ["status"], name: "index_subscriptions_on_status"
    t.index ["store"], name: "index_subscriptions_on_store"
    t.index ["transaction_id"], name: "index_subscriptions_on_transaction_id"
    t.index ["user_id"], name: "index_subscriptions_on_user_id"
  end

  create_table "support_call_cycles", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "calls_allowed", default: 3, null: false
    t.integer "calls_used", default: 0, null: false
    t.datetime "cycle_start_at", null: false
    t.datetime "cycle_end_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "cycle_start_at", "cycle_end_at"], name: "index_support_call_cycles_on_user_and_cycle_range"
    t.index ["user_id"], name: "index_support_call_cycles_on_user_id"
  end

  create_table "support_call_sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "support_call_cycle_id", null: false
    t.string "twilio_call_sid"
    t.string "status"
    t.datetime "started_at"
    t.datetime "answered_at"
    t.datetime "ended_at"
    t.integer "duration_seconds"
    t.boolean "chargeable", default: false, null: false
    t.datetime "charged_at"
    t.string "failure_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "buffer_expires_at"
    t.string "ringcentral_telephony_session_id"
    t.string "ringcentral_party_id"
    t.string "ringcentral_status"
    t.string "caller_phone"
    t.string "to_phone"
    t.string "ringcentral_extension_id"
    t.string "ringcentral_to_name"
    t.string "forwarded_to"
    t.string "blocked_reason"
    t.json "ringcentral_raw_payload", default: {}, null: false
    t.index ["blocked_reason"], name: "index_support_call_sessions_on_blocked_reason"
    t.index ["buffer_expires_at"], name: "index_support_call_sessions_on_buffer_expires_at"
    t.index ["caller_phone"], name: "index_support_call_sessions_on_caller_phone"
    t.index ["chargeable"], name: "index_support_call_sessions_on_chargeable"
    t.index ["ringcentral_party_id"], name: "index_support_call_sessions_on_ringcentral_party_id"
    t.index ["ringcentral_telephony_session_id", "ringcentral_party_id"], name: "index_support_calls_on_rc_session_and_party", unique: true
    t.index ["ringcentral_telephony_session_id"], name: "idx_on_ringcentral_telephony_session_id_2b450f29e4"
    t.index ["status"], name: "index_support_call_sessions_on_status"
    t.index ["support_call_cycle_id"], name: "index_support_call_sessions_on_support_call_cycle_id"
    t.index ["twilio_call_sid"], name: "index_support_call_sessions_on_twilio_call_sid", unique: true
    t.index ["user_id"], name: "index_support_call_sessions_on_user_id"
  end

  create_table "support_text_cycles", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "messages_used"
    t.integer "images_used"
    t.datetime "cycle_start_at"
    t.datetime "cycle_end_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "cycle_start_at", "cycle_end_at"], name: "idx_support_text_cycles_user_range"
    t.index ["user_id"], name: "index_support_text_cycles_on_user_id"
  end

  create_table "support_text_messages", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "support_text_thread_id", null: false
    t.string "direction"
    t.string "status"
    t.text "body"
    t.datetime "sent_at"
    t.datetime "delivered_at"
    t.datetime "read_at"
    t.datetime "failed_at"
    t.string "failure_reason"
    t.boolean "intro_message"
    t.boolean "visible_to_user"
    t.integer "author_agent_id"
    t.string "author_agent_name"
    t.json "metadata"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_agent_id"], name: "index_support_text_messages_on_author_agent_id"
    t.index ["direction"], name: "index_support_text_messages_on_direction"
    t.index ["status"], name: "index_support_text_messages_on_status"
    t.index ["support_text_thread_id", "created_at"], name: "idx_support_text_messages_thread_created"
    t.index ["support_text_thread_id"], name: "index_support_text_messages_on_support_text_thread_id"
    t.index ["user_id"], name: "index_support_text_messages_on_user_id"
  end

  create_table "support_text_threads", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "support_text_cycle_id", null: false
    t.string "status"
    t.string "public_token"
    t.string "subject"
    t.string "priority"
    t.string "assigned_agent_name"
    t.integer "assigned_agent_id"
    t.string "support_identity_label"
    t.string "support_identity_email"
    t.string "support_identity_user_ref"
    t.json "support_identity_snapshot"
    t.datetime "started_at"
    t.datetime "last_message_at"
    t.datetime "last_user_message_at"
    t.datetime "last_support_message_at"
    t.datetime "closed_at"
    t.datetime "blocked_at"
    t.datetime "cooldown_until"
    t.boolean "intro_sent"
    t.boolean "blocked"
    t.boolean "user_unread"
    t.boolean "support_unread"
    t.json "metadata"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assigned_agent_id"], name: "index_support_text_threads_on_assigned_agent_id"
    t.index ["last_message_at"], name: "index_support_text_threads_on_last_message_at"
    t.index ["public_token"], name: "index_support_text_threads_on_public_token", unique: true
    t.index ["status"], name: "index_support_text_threads_on_status"
    t.index ["support_text_cycle_id"], name: "index_support_text_threads_on_support_text_cycle_id"
    t.index ["user_id"], name: "index_support_text_threads_on_user_id"
  end

  create_table "trusted_contacts", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "name"
    t.string "relationship"
    t.string "phone"
    t.string "email"
    t.string "preferred_contact_method"
    t.boolean "can_be_contacted"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_trusted_contacts_on_user_id"
  end

  create_table "user_profiles", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "address_line1"
    t.string "address_line2"
    t.string "city"
    t.string "state"
    t.string "zip"
    t.string "country"
    t.text "emergency_notes"
    t.text "hearing_vision_notes"
    t.string "tech_skill_level"
    t.string "device_os_preference"
    t.string "caregiver_relationship"
    t.boolean "caregiver_consent_on_file"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_user_profiles_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", null: false
    t.string "password_digest", null: false
    t.string "role", default: "user", null: false
    t.string "status", default: "active", null: false
    t.string "first_name"
    t.string "last_name"
    t.string "phone"
    t.string "preferred_name"
    t.string "preferred_language"
    t.string "timezone"
    t.date "date_of_birth"
    t.boolean "marketing_opt_in", default: false
    t.datetime "terms_accepted_at"
    t.datetime "privacy_accepted_at"
    t.datetime "last_login_at"
    t.datetime "last_seen_at"
    t.integer "failed_login_count", default: 0
    t.datetime "locked_until"
    t.text "notes_internal"
    t.string "risk_flag"
    t.datetime "onboarding_completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "phone_verified_at"
    t.string "phone_verification_code_digest"
    t.datetime "phone_verification_sent_at"
    t.integer "phone_verification_attempts", default: 0, null: false
    t.string "phone_verification_pending_phone"
    t.string "password_reset_token_digest"
    t.datetime "password_reset_sent_at"
    t.datetime "deleted_at"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["password_reset_token_digest"], name: "index_users_on_password_reset_token_digest"
    t.index ["phone"], name: "index_users_on_phone", unique: true
    t.index ["phone_verification_pending_phone"], name: "index_users_on_phone_verification_pending_phone"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "attachments", "messages"
  add_foreign_key "audit_events", "users"
  add_foreign_key "blocked_artifacts", "messages"
  add_foreign_key "consent_records", "users"
  add_foreign_key "conversations", "users"
  add_foreign_key "devices", "users"
  add_foreign_key "entitlements", "users"
  add_foreign_key "escalation_tickets", "conversations"
  add_foreign_key "escalation_tickets", "users"
  add_foreign_key "messages", "conversations"
  add_foreign_key "revenuecat_customer_links", "users"
  add_foreign_key "revenuecat_events", "users"
  add_foreign_key "subscription_transactions", "revenuecat_events"
  add_foreign_key "subscription_transactions", "subscriptions"
  add_foreign_key "subscription_transactions", "users"
  add_foreign_key "subscriptions", "plans"
  add_foreign_key "subscriptions", "users"
  add_foreign_key "support_call_cycles", "users"
  add_foreign_key "support_call_sessions", "support_call_cycles"
  add_foreign_key "support_call_sessions", "users"
  add_foreign_key "support_text_cycles", "users"
  add_foreign_key "support_text_messages", "support_text_threads"
  add_foreign_key "support_text_messages", "users"
  add_foreign_key "support_text_threads", "support_text_cycles"
  add_foreign_key "support_text_threads", "users"
  add_foreign_key "trusted_contacts", "users"
  add_foreign_key "user_profiles", "users"
end
