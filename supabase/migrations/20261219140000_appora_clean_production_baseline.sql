-- APPORA AI clean New Production schema baseline.
-- Generated from the verified Staging catalog on 2026-12-19.
-- Schema only: no customer rows, test rows, auth users, or Storage objects.
-- Apply ONLY to an empty, newly created APPORA-AI-Production project after explicit approval.
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA extensions;
CREATE SCHEMA IF NOT EXISTS appora_private;
REVOKE ALL ON SCHEMA appora_private FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA appora_private TO service_role;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
REVOKE CREATE ON SCHEMA public FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE "appora_private"."ai_credit_reservations" (
  "request_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "operation_type" text NOT NULL,
  "reserved_credits" bigint NOT NULL,
  "charged_credits" bigint DEFAULT 0 NOT NULL,
  "status" text DEFAULT 'reserved'::text NOT NULL,
  "allocations" jsonb DEFAULT '[]'::jsonb NOT NULL,
  "usage_metadata" jsonb DEFAULT '{}'::jsonb NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
  "saved_app_id" uuid
);

CREATE TABLE "appora_private"."ai_edit_failure_limits" (
  "user_id" uuid NOT NULL,
  "app_id" uuid NOT NULL,
  "consecutive_failures" integer DEFAULT 0 NOT NULL,
  "blocked_until" timestamp with time zone,
  "last_failure_at" timestamp with time zone,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
  "provider_cooldown_until" timestamp with time zone
);

CREATE TABLE "appora_private"."app_entitlements" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "app_id" uuid NOT NULL,
  "payment_order_id" uuid NOT NULL,
  "entitlement_type" text NOT NULL,
  "app_format" text NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "used_at" timestamp with time zone
);

CREATE TABLE "appora_private"."billing_subscriptions" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "payment_order_id" uuid NOT NULL,
  "plan_code" text NOT NULL,
  "billing_interval" text NOT NULL,
  "starts_at" timestamp with time zone NOT NULL,
  "ends_at" timestamp with time zone NOT NULL,
  "status" text DEFAULT 'active'::text NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE "appora_private"."credit_accounts" (
  "user_id" uuid NOT NULL,
  "balance" bigint DEFAULT 0 NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE "appora_private"."credit_grants" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "grant_type" text NOT NULL,
  "source" text NOT NULL,
  "granted_amount" bigint NOT NULL,
  "remaining_amount" bigint NOT NULL,
  "expires_at" timestamp with time zone,
  "idempotency_key" text NOT NULL,
  "metadata" jsonb DEFAULT '{}'::jsonb NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE "appora_private"."credit_ledger" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "grant_id" uuid,
  "entry_type" text NOT NULL,
  "amount" bigint NOT NULL,
  "balance_after" bigint NOT NULL,
  "source" text NOT NULL,
  "idempotency_key" text NOT NULL,
  "metadata" jsonb DEFAULT '{}'::jsonb NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE "appora_private"."razorpay_webhook_events" (
  "event_id" text NOT NULL,
  "event_type" text NOT NULL,
  "razorpay_order_id" text,
  "razorpay_payment_id" text,
  "amount_paise" bigint,
  "currency" text,
  "payment_status" text,
  "payment_captured" boolean DEFAULT false NOT NULL,
  "status" text DEFAULT 'received'::text NOT NULL,
  "result" jsonb DEFAULT '{}'::jsonb NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "processed_at" timestamp with time zone
);

CREATE TABLE "public"."ai_edit_jobs" (
  "id" uuid NOT NULL,
  "request_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "app_id" uuid NOT NULL,
  "appora_app_id" uuid NOT NULL,
  "app_name" text NOT NULL,
  "prompt" text NOT NULL,
  "reserved_credits" bigint NOT NULL,
  "status" text DEFAULT 'queued'::text NOT NULL,
  "github_run_id" bigint,
  "saved_app_id" uuid,
  "error_code" text,
  "attempts" integer DEFAULT 0 NOT NULL,
  "usage_metadata" jsonb DEFAULT '{}'::jsonb NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE "public"."ai_generation_jobs" (
  "id" uuid NOT NULL,
  "request_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "appora_app_id" uuid NOT NULL,
  "app_name" text NOT NULL,
  "app_idea" text NOT NULL,
  "prompt" text NOT NULL,
  "reserved_credits" bigint NOT NULL,
  "status" text DEFAULT 'queued'::text NOT NULL,
  "github_run_id" bigint,
  "saved_app_id" uuid,
  "error_code" text,
  "attempts" integer DEFAULT 0 NOT NULL,
  "usage_metadata" jsonb DEFAULT '{}'::jsonb NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE "public"."ai_usage_events" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "appora_app_id" uuid,
  "operation_type" text NOT NULL,
  "model_id" text NOT NULL,
  "prompt_tokens" bigint,
  "output_tokens" bigint,
  "thinking_tokens" bigint,
  "total_tokens" bigint,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "request_id" uuid
);
COMMENT ON TABLE "public"."ai_usage_events" IS 'Provider-reported token measurements only. This table does not charge credits or contain prompts/app content.';

CREATE TABLE "public"."apk_build_jobs" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "app_id" uuid NOT NULL,
  "storage_path" text NOT NULL,
  "apk_storage_path" text,
  "status" text DEFAULT 'queued'::text NOT NULL,
  "github_run_id" bigint,
  "error_code" text,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
  "credits_charged" bigint DEFAULT 0 NOT NULL,
  "credits_refunded" boolean DEFAULT false NOT NULL,
  "app_updated_at" timestamp with time zone
);

CREATE TABLE "public"."app_notifications" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "category" text NOT NULL,
  "title" text NOT NULL,
  "message" text NOT NULL,
  "dedupe_key" text NOT NULL,
  "related_entity_type" text,
  "related_entity_id" uuid,
  "read_at" timestamp with time zone,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE "public"."appora_app_data" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "app_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "record_key" text NOT NULL,
  "record_data" jsonb DEFAULT '{}'::jsonb NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE "public"."customer_profiles" (
  "user_id" uuid NOT NULL,
  "full_name" text DEFAULT ''::text NOT NULL,
  "email" text DEFAULT ''::text NOT NULL,
  "phone" text,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE "public"."payment_orders" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "app_id" uuid,
  "product_code" text NOT NULL,
  "amount_paise" integer NOT NULL,
  "currency" text DEFAULT 'INR'::text NOT NULL,
  "razorpay_order_id" text NOT NULL,
  "razorpay_payment_id" text,
  "receipt" text NOT NULL,
  "status" text DEFAULT 'created'::text NOT NULL,
  "signature_verified" boolean DEFAULT false NOT NULL,
  "payment_captured" boolean DEFAULT false NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "paid_at" timestamp with time zone,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
  "fulfillment_status" text DEFAULT 'pending'::text NOT NULL,
  "fulfilled_at" timestamp with time zone,
  "fulfillment_enabled" boolean DEFAULT false NOT NULL
);

CREATE TABLE "public"."product_roadmap" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "title" text NOT NULL,
  "description" text NOT NULL,
  "category" text DEFAULT 'General'::text NOT NULL,
  "status" text DEFAULT 'Planned'::text NOT NULL,
  "release_notes" text DEFAULT ''::text NOT NULL,
  "sort_order" integer DEFAULT 100 NOT NULL,
  "is_published" boolean DEFAULT false NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE "public"."support_messages" (
  "id" bigint GENERATED BY DEFAULT AS IDENTITY NOT NULL,
  "user_id" uuid NOT NULL,
  "category" text DEFAULT 'Suggestion'::text NOT NULL,
  "message" text NOT NULL,
  "admin_reply" text,
  "status" text DEFAULT 'Pending'::text NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "replied_at" timestamp with time zone
);

CREATE TABLE "public"."user_apps" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "app_name" text NOT NULL,
  "app_idea" text DEFAULT ''::text NOT NULL,
  "html_content" text NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
  "appora_app_id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "icon_storage_path" text
);

ALTER TABLE "appora_private"."ai_credit_reservations" ADD CONSTRAINT "ai_credit_reservations_charged_credits_check" CHECK (charged_credits >= 0);
ALTER TABLE "appora_private"."ai_credit_reservations" ADD CONSTRAINT "ai_credit_reservations_operation_type_check" CHECK (operation_type = ANY (ARRAY['generate'::text, 'edit'::text]));
ALTER TABLE "appora_private"."ai_credit_reservations" ADD CONSTRAINT "ai_credit_reservations_pkey" PRIMARY KEY (request_id);
ALTER TABLE "appora_private"."ai_credit_reservations" ADD CONSTRAINT "ai_credit_reservations_reserved_credits_check" CHECK (reserved_credits > 0);
ALTER TABLE "appora_private"."ai_credit_reservations" ADD CONSTRAINT "ai_credit_reservations_status_check" CHECK (status = ANY (ARRAY['reserved'::text, 'settled'::text, 'released'::text]));
ALTER TABLE "appora_private"."ai_edit_failure_limits" ADD CONSTRAINT "ai_edit_failure_limits_consecutive_failures_check" CHECK (consecutive_failures >= 0);
ALTER TABLE "appora_private"."ai_edit_failure_limits" ADD CONSTRAINT "ai_edit_failure_limits_pkey" PRIMARY KEY (user_id, app_id);
ALTER TABLE "appora_private"."app_entitlements" ADD CONSTRAINT "app_entitlements_app_format_check" CHECK (app_format = ANY (ARRAY['html'::text, 'apk'::text]));
ALTER TABLE "appora_private"."app_entitlements" ADD CONSTRAINT "app_entitlements_entitlement_type_check" CHECK (entitlement_type = ANY (ARRAY['app_download'::text, 'app_edit'::text]));
ALTER TABLE "appora_private"."app_entitlements" ADD CONSTRAINT "app_entitlements_payment_order_id_key" UNIQUE (payment_order_id);
ALTER TABLE "appora_private"."app_entitlements" ADD CONSTRAINT "app_entitlements_pkey" PRIMARY KEY (id);
ALTER TABLE "appora_private"."billing_subscriptions" ADD CONSTRAINT "billing_subscriptions_billing_interval_check" CHECK (billing_interval = ANY (ARRAY['month'::text, 'year'::text]));
ALTER TABLE "appora_private"."billing_subscriptions" ADD CONSTRAINT "billing_subscriptions_check" CHECK (ends_at > starts_at);
ALTER TABLE "appora_private"."billing_subscriptions" ADD CONSTRAINT "billing_subscriptions_payment_order_id_key" UNIQUE (payment_order_id);
ALTER TABLE "appora_private"."billing_subscriptions" ADD CONSTRAINT "billing_subscriptions_pkey" PRIMARY KEY (id);
ALTER TABLE "appora_private"."billing_subscriptions" ADD CONSTRAINT "billing_subscriptions_plan_code_check" CHECK (plan_code = ANY (ARRAY['monthly_basic'::text, 'monthly_pro'::text, 'monthly_business'::text, 'yearly_basic'::text, 'yearly_pro'::text, 'yearly_business'::text]));
ALTER TABLE "appora_private"."billing_subscriptions" ADD CONSTRAINT "billing_subscriptions_status_check" CHECK (status = ANY (ARRAY['active'::text, 'expired'::text, 'cancelled'::text]));
ALTER TABLE "appora_private"."credit_accounts" ADD CONSTRAINT "credit_accounts_balance_check" CHECK (balance >= 0);
ALTER TABLE "appora_private"."credit_accounts" ADD CONSTRAINT "credit_accounts_pkey" PRIMARY KEY (user_id);
ALTER TABLE "appora_private"."credit_grants" ADD CONSTRAINT "credit_grants_check" CHECK (remaining_amount >= 0 AND remaining_amount <= granted_amount);
ALTER TABLE "appora_private"."credit_grants" ADD CONSTRAINT "credit_grants_grant_type_check" CHECK (grant_type = ANY (ARRAY['topup'::text, 'monthly_plan'::text, 'yearly_plan'::text, 'bonus'::text, 'refund'::text, 'admin_adjustment'::text]));
ALTER TABLE "appora_private"."credit_grants" ADD CONSTRAINT "credit_grants_granted_amount_check" CHECK (granted_amount > 0);
ALTER TABLE "appora_private"."credit_grants" ADD CONSTRAINT "credit_grants_pkey" PRIMARY KEY (id);
ALTER TABLE "appora_private"."credit_grants" ADD CONSTRAINT "credit_grants_user_id_idempotency_key_key" UNIQUE (user_id, idempotency_key);
ALTER TABLE "appora_private"."credit_ledger" ADD CONSTRAINT "credit_ledger_amount_check" CHECK (amount <> 0);
ALTER TABLE "appora_private"."credit_ledger" ADD CONSTRAINT "credit_ledger_balance_after_check" CHECK (balance_after >= 0);
ALTER TABLE "appora_private"."credit_ledger" ADD CONSTRAINT "credit_ledger_entry_type_check" CHECK (entry_type = ANY (ARRAY['grant'::text, 'debit'::text, 'expiry'::text, 'refund'::text, 'adjustment'::text]));
ALTER TABLE "appora_private"."credit_ledger" ADD CONSTRAINT "credit_ledger_pkey" PRIMARY KEY (id);
ALTER TABLE "appora_private"."credit_ledger" ADD CONSTRAINT "credit_ledger_user_id_idempotency_key_key" UNIQUE (user_id, idempotency_key);
ALTER TABLE "appora_private"."razorpay_webhook_events" ADD CONSTRAINT "razorpay_webhook_events_pkey" PRIMARY KEY (event_id);
ALTER TABLE "appora_private"."razorpay_webhook_events" ADD CONSTRAINT "razorpay_webhook_events_status_check" CHECK (status = ANY (ARRAY['received'::text, 'processed'::text, 'ignored'::text]));
ALTER TABLE "public"."ai_edit_jobs" ADD CONSTRAINT "ai_edit_jobs_pkey" PRIMARY KEY (id);
ALTER TABLE "public"."ai_edit_jobs" ADD CONSTRAINT "ai_edit_jobs_request_id_key" UNIQUE (request_id);
ALTER TABLE "public"."ai_edit_jobs" ADD CONSTRAINT "ai_edit_jobs_reserved_credits_check" CHECK (reserved_credits > 0 AND reserved_credits <= 1000000);
ALTER TABLE "public"."ai_edit_jobs" ADD CONSTRAINT "ai_edit_jobs_status_check" CHECK (status = ANY (ARRAY['queued'::text, 'running'::text, 'succeeded'::text, 'failed'::text]));
ALTER TABLE "public"."ai_generation_jobs" ADD CONSTRAINT "ai_generation_jobs_pkey" PRIMARY KEY (id);
ALTER TABLE "public"."ai_generation_jobs" ADD CONSTRAINT "ai_generation_jobs_request_id_key" UNIQUE (request_id);
ALTER TABLE "public"."ai_generation_jobs" ADD CONSTRAINT "ai_generation_jobs_reserved_credits_check" CHECK (reserved_credits > 0 AND reserved_credits <= 1000000);
ALTER TABLE "public"."ai_generation_jobs" ADD CONSTRAINT "ai_generation_jobs_status_check" CHECK (status = ANY (ARRAY['queued'::text, 'running'::text, 'succeeded'::text, 'failed'::text]));
ALTER TABLE "public"."ai_usage_events" ADD CONSTRAINT "ai_usage_events_operation_type_check" CHECK (operation_type = ANY (ARRAY['generate'::text, 'edit'::text]));
ALTER TABLE "public"."ai_usage_events" ADD CONSTRAINT "ai_usage_events_output_tokens_check" CHECK (output_tokens IS NULL OR output_tokens >= 0);
ALTER TABLE "public"."ai_usage_events" ADD CONSTRAINT "ai_usage_events_pkey" PRIMARY KEY (id);
ALTER TABLE "public"."ai_usage_events" ADD CONSTRAINT "ai_usage_events_prompt_tokens_check" CHECK (prompt_tokens IS NULL OR prompt_tokens >= 0);
ALTER TABLE "public"."ai_usage_events" ADD CONSTRAINT "ai_usage_events_thinking_tokens_check" CHECK (thinking_tokens IS NULL OR thinking_tokens >= 0);
ALTER TABLE "public"."ai_usage_events" ADD CONSTRAINT "ai_usage_events_total_tokens_check" CHECK (total_tokens IS NULL OR total_tokens >= 0);
ALTER TABLE "public"."apk_build_jobs" ADD CONSTRAINT "apk_build_jobs_credits_charged_nonnegative" CHECK (credits_charged >= 0);
ALTER TABLE "public"."apk_build_jobs" ADD CONSTRAINT "apk_build_jobs_pkey" PRIMARY KEY (id);
ALTER TABLE "public"."apk_build_jobs" ADD CONSTRAINT "apk_build_jobs_status_check" CHECK (status = ANY (ARRAY['queued'::text, 'building'::text, 'completed'::text, 'failed'::text]));
ALTER TABLE "public"."app_notifications" ADD CONSTRAINT "app_notifications_category_check" CHECK (category = ANY (ARRAY['apk'::text, 'ai'::text, 'credits'::text]));
ALTER TABLE "public"."app_notifications" ADD CONSTRAINT "app_notifications_dedupe_key_key" UNIQUE (dedupe_key);
ALTER TABLE "public"."app_notifications" ADD CONSTRAINT "app_notifications_pkey" PRIMARY KEY (id);
ALTER TABLE "public"."appora_app_data" ADD CONSTRAINT "appora_app_data_pkey" PRIMARY KEY (id);
ALTER TABLE "public"."appora_app_data" ADD CONSTRAINT "appora_app_data_user_record_unique" UNIQUE (app_id, user_id, record_key);
ALTER TABLE "public"."customer_profiles" ADD CONSTRAINT "customer_profiles_pkey" PRIMARY KEY (user_id);
ALTER TABLE "public"."payment_orders" ADD CONSTRAINT "payment_orders_amount_paise_check" CHECK (amount_paise >= 100);
ALTER TABLE "public"."payment_orders" ADD CONSTRAINT "payment_orders_currency_check" CHECK (currency = 'INR'::text);
ALTER TABLE "public"."payment_orders" ADD CONSTRAINT "payment_orders_fulfillment_status_check" CHECK (fulfillment_status = ANY (ARRAY['pending'::text, 'fulfilled'::text]));
ALTER TABLE "public"."payment_orders" ADD CONSTRAINT "payment_orders_pkey" PRIMARY KEY (id);
ALTER TABLE "public"."payment_orders" ADD CONSTRAINT "payment_orders_product_code_check" CHECK (product_code = ANY (ARRAY['app_html'::text, 'app_apk'::text, 'edit_html'::text, 'edit_apk'::text, 'topup_mini'::text, 'topup_starter'::text, 'topup_smart'::text, 'topup_29'::text, 'topup_49'::text, 'topup_99'::text, 'topup_199'::text, 'monthly_basic'::text, 'monthly_pro'::text, 'monthly_business'::text, 'yearly_basic'::text, 'yearly_pro'::text, 'yearly_business'::text]));
ALTER TABLE "public"."payment_orders" ADD CONSTRAINT "payment_orders_razorpay_order_id_key" UNIQUE (razorpay_order_id);
ALTER TABLE "public"."payment_orders" ADD CONSTRAINT "payment_orders_razorpay_payment_id_key" UNIQUE (razorpay_payment_id);
ALTER TABLE "public"."payment_orders" ADD CONSTRAINT "payment_orders_receipt_key" UNIQUE (receipt);
ALTER TABLE "public"."payment_orders" ADD CONSTRAINT "payment_orders_status_check" CHECK (status = ANY (ARRAY['created'::text, 'paid'::text, 'failed'::text]));
ALTER TABLE "public"."product_roadmap" ADD CONSTRAINT "product_roadmap_pkey" PRIMARY KEY (id);
ALTER TABLE "public"."product_roadmap" ADD CONSTRAINT "product_roadmap_status_check" CHECK (status = ANY (ARRAY['Live'::text, 'In Development'::text, 'Planned'::text, 'Future'::text]));
ALTER TABLE "public"."support_messages" ADD CONSTRAINT "support_messages_pkey" PRIMARY KEY (id);
ALTER TABLE "public"."user_apps" ADD CONSTRAINT "user_apps_pkey" PRIMARY KEY (id);

CREATE UNIQUE INDEX IF NOT EXISTS ai_credit_reservations_pkey ON appora_private.ai_credit_reservations USING btree (request_id);
CREATE INDEX IF NOT EXISTS ai_credit_reservations_user_created_idx ON appora_private.ai_credit_reservations USING btree (user_id, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS ai_edit_failure_limits_pkey ON appora_private.ai_edit_failure_limits USING btree (user_id, app_id);
CREATE INDEX IF NOT EXISTS app_entitlements_app_id_idx ON appora_private.app_entitlements USING btree (app_id);
CREATE UNIQUE INDEX IF NOT EXISTS app_entitlements_payment_order_id_key ON appora_private.app_entitlements USING btree (payment_order_id);
CREATE UNIQUE INDEX IF NOT EXISTS app_entitlements_pkey ON appora_private.app_entitlements USING btree (id);
CREATE INDEX IF NOT EXISTS app_entitlements_user_id_idx ON appora_private.app_entitlements USING btree (user_id);
CREATE UNIQUE INDEX IF NOT EXISTS billing_subscriptions_payment_order_id_key ON appora_private.billing_subscriptions USING btree (payment_order_id);
CREATE UNIQUE INDEX IF NOT EXISTS billing_subscriptions_pkey ON appora_private.billing_subscriptions USING btree (id);
CREATE INDEX IF NOT EXISTS billing_subscriptions_user_id_idx ON appora_private.billing_subscriptions USING btree (user_id);
CREATE UNIQUE INDEX IF NOT EXISTS credit_accounts_pkey ON appora_private.credit_accounts USING btree (user_id);
CREATE UNIQUE INDEX IF NOT EXISTS credit_grants_pkey ON appora_private.credit_grants USING btree (id);
CREATE INDEX IF NOT EXISTS credit_grants_user_expiry_idx ON appora_private.credit_grants USING btree (user_id, expires_at, created_at) WHERE (remaining_amount > 0);
CREATE UNIQUE INDEX IF NOT EXISTS credit_grants_user_id_idempotency_key_key ON appora_private.credit_grants USING btree (user_id, idempotency_key);
CREATE INDEX IF NOT EXISTS credit_ledger_grant_id_idx ON appora_private.credit_ledger USING btree (grant_id);
CREATE UNIQUE INDEX IF NOT EXISTS credit_ledger_pkey ON appora_private.credit_ledger USING btree (id);
CREATE INDEX IF NOT EXISTS credit_ledger_user_created_idx ON appora_private.credit_ledger USING btree (user_id, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS credit_ledger_user_id_idempotency_key_key ON appora_private.credit_ledger USING btree (user_id, idempotency_key);
CREATE UNIQUE INDEX IF NOT EXISTS razorpay_webhook_events_pkey ON appora_private.razorpay_webhook_events USING btree (event_id);
CREATE INDEX IF NOT EXISTS ai_edit_jobs_active_idx ON public.ai_edit_jobs USING btree (status, updated_at) WHERE (status = ANY (ARRAY['queued'::text, 'running'::text]));
CREATE INDEX IF NOT EXISTS ai_edit_jobs_app_id_idx ON public.ai_edit_jobs USING btree (app_id);
CREATE UNIQUE INDEX IF NOT EXISTS ai_edit_jobs_pkey ON public.ai_edit_jobs USING btree (id);
CREATE UNIQUE INDEX IF NOT EXISTS ai_edit_jobs_request_id_key ON public.ai_edit_jobs USING btree (request_id);
CREATE INDEX IF NOT EXISTS ai_edit_jobs_saved_app_id_idx ON public.ai_edit_jobs USING btree (saved_app_id);
CREATE INDEX IF NOT EXISTS ai_edit_jobs_user_recent_idx ON public.ai_edit_jobs USING btree (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS ai_generation_jobs_active_idx ON public.ai_generation_jobs USING btree (status, updated_at) WHERE (status = ANY (ARRAY['queued'::text, 'running'::text]));
CREATE UNIQUE INDEX IF NOT EXISTS ai_generation_jobs_pkey ON public.ai_generation_jobs USING btree (id);
CREATE UNIQUE INDEX IF NOT EXISTS ai_generation_jobs_request_id_key ON public.ai_generation_jobs USING btree (request_id);
CREATE INDEX IF NOT EXISTS ai_generation_jobs_saved_app_id_idx ON public.ai_generation_jobs USING btree (saved_app_id);
CREATE INDEX IF NOT EXISTS ai_generation_jobs_user_recent_idx ON public.ai_generation_jobs USING btree (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS ai_usage_events_created_idx ON public.ai_usage_events USING btree (created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS ai_usage_events_pkey ON public.ai_usage_events USING btree (id);
CREATE UNIQUE INDEX IF NOT EXISTS ai_usage_events_request_id_uidx ON public.ai_usage_events USING btree (request_id) WHERE (request_id IS NOT NULL);
CREATE INDEX IF NOT EXISTS ai_usage_events_user_created_idx ON public.ai_usage_events USING btree (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS apk_build_jobs_app_created_idx ON public.apk_build_jobs USING btree (app_id, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS apk_build_jobs_pkey ON public.apk_build_jobs USING btree (id);
CREATE INDEX IF NOT EXISTS apk_build_jobs_user_created_idx ON public.apk_build_jobs USING btree (user_id, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS app_notifications_dedupe_key_key ON public.app_notifications USING btree (dedupe_key);
CREATE UNIQUE INDEX IF NOT EXISTS app_notifications_pkey ON public.app_notifications USING btree (id);
CREATE INDEX IF NOT EXISTS app_notifications_user_created_idx ON public.app_notifications USING btree (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS app_notifications_user_unread_idx ON public.app_notifications USING btree (user_id, created_at DESC) WHERE (read_at IS NULL);
CREATE UNIQUE INDEX IF NOT EXISTS appora_app_data_pkey ON public.appora_app_data USING btree (id);
CREATE INDEX IF NOT EXISTS appora_app_data_user_app_idx ON public.appora_app_data USING btree (user_id, app_id);
CREATE UNIQUE INDEX IF NOT EXISTS appora_app_data_user_record_unique ON public.appora_app_data USING btree (app_id, user_id, record_key);
CREATE UNIQUE INDEX IF NOT EXISTS customer_profiles_pkey ON public.customer_profiles USING btree (user_id);
CREATE INDEX IF NOT EXISTS payment_orders_app_id_idx ON public.payment_orders USING btree (app_id);
CREATE UNIQUE INDEX IF NOT EXISTS payment_orders_pkey ON public.payment_orders USING btree (id);
CREATE UNIQUE INDEX IF NOT EXISTS payment_orders_razorpay_order_id_key ON public.payment_orders USING btree (razorpay_order_id);
CREATE UNIQUE INDEX IF NOT EXISTS payment_orders_razorpay_payment_id_key ON public.payment_orders USING btree (razorpay_payment_id);
CREATE UNIQUE INDEX IF NOT EXISTS payment_orders_receipt_key ON public.payment_orders USING btree (receipt);
CREATE INDEX IF NOT EXISTS payment_orders_status_created_idx ON public.payment_orders USING btree (status, created_at);
CREATE INDEX IF NOT EXISTS payment_orders_user_created_idx ON public.payment_orders USING btree (user_id, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS product_roadmap_pkey ON public.product_roadmap USING btree (id);
CREATE INDEX IF NOT EXISTS product_roadmap_public_order_idx ON public.product_roadmap USING btree (is_published, sort_order, updated_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS support_messages_pkey ON public.support_messages USING btree (id);
CREATE INDEX IF NOT EXISTS support_messages_user_id_idx ON public.support_messages USING btree (user_id);
CREATE UNIQUE INDEX IF NOT EXISTS user_apps_appora_app_id_uidx ON public.user_apps USING btree (appora_app_id);
CREATE UNIQUE INDEX IF NOT EXISTS user_apps_pkey ON public.user_apps USING btree (id);
CREATE INDEX IF NOT EXISTS user_apps_user_updated_idx ON public.user_apps USING btree (user_id, updated_at DESC);

ALTER TABLE "appora_private"."app_entitlements" ADD CONSTRAINT "app_entitlements_app_id_fkey" FOREIGN KEY (app_id) REFERENCES user_apps(id) ON DELETE CASCADE;
ALTER TABLE "appora_private"."app_entitlements" ADD CONSTRAINT "app_entitlements_payment_order_id_fkey" FOREIGN KEY (payment_order_id) REFERENCES payment_orders(id) ON DELETE RESTRICT;
ALTER TABLE "appora_private"."app_entitlements" ADD CONSTRAINT "app_entitlements_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE "appora_private"."billing_subscriptions" ADD CONSTRAINT "billing_subscriptions_payment_order_id_fkey" FOREIGN KEY (payment_order_id) REFERENCES payment_orders(id) ON DELETE RESTRICT;
ALTER TABLE "appora_private"."billing_subscriptions" ADD CONSTRAINT "billing_subscriptions_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE "appora_private"."credit_accounts" ADD CONSTRAINT "credit_accounts_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE "appora_private"."credit_grants" ADD CONSTRAINT "credit_grants_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE "appora_private"."credit_ledger" ADD CONSTRAINT "credit_ledger_grant_id_fkey" FOREIGN KEY (grant_id) REFERENCES appora_private.credit_grants(id) ON DELETE SET NULL;
ALTER TABLE "appora_private"."credit_ledger" ADD CONSTRAINT "credit_ledger_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE "public"."ai_edit_jobs" ADD CONSTRAINT "ai_edit_jobs_app_id_fkey" FOREIGN KEY (app_id) REFERENCES user_apps(id) ON DELETE CASCADE;
ALTER TABLE "public"."ai_edit_jobs" ADD CONSTRAINT "ai_edit_jobs_saved_app_id_fkey" FOREIGN KEY (saved_app_id) REFERENCES user_apps(id) ON DELETE SET NULL;
ALTER TABLE "public"."ai_edit_jobs" ADD CONSTRAINT "ai_edit_jobs_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE "public"."ai_generation_jobs" ADD CONSTRAINT "ai_generation_jobs_saved_app_id_fkey" FOREIGN KEY (saved_app_id) REFERENCES user_apps(id) ON DELETE SET NULL;
ALTER TABLE "public"."ai_generation_jobs" ADD CONSTRAINT "ai_generation_jobs_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE "public"."ai_usage_events" ADD CONSTRAINT "ai_usage_events_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE "public"."apk_build_jobs" ADD CONSTRAINT "apk_build_jobs_app_id_fkey" FOREIGN KEY (app_id) REFERENCES user_apps(id) ON DELETE CASCADE;
ALTER TABLE "public"."apk_build_jobs" ADD CONSTRAINT "apk_build_jobs_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE "public"."app_notifications" ADD CONSTRAINT "app_notifications_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE "public"."appora_app_data" ADD CONSTRAINT "appora_app_data_app_id_fkey" FOREIGN KEY (app_id) REFERENCES user_apps(appora_app_id) ON DELETE CASCADE;
ALTER TABLE "public"."appora_app_data" ADD CONSTRAINT "appora_app_data_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE "public"."customer_profiles" ADD CONSTRAINT "customer_profiles_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE "public"."payment_orders" ADD CONSTRAINT "payment_orders_app_id_fkey" FOREIGN KEY (app_id) REFERENCES user_apps(id) ON DELETE SET NULL;
ALTER TABLE "public"."payment_orders" ADD CONSTRAINT "payment_orders_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
ALTER TABLE "public"."support_messages" ADD CONSTRAINT "support_messages_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE "public"."user_apps" ADD CONSTRAINT "user_apps_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

CREATE OR REPLACE FUNCTION appora_private.check_ai_edit_limit(p_user_id uuid, p_app_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'appora_private', 'public'
AS $function$
declare v_row appora_private.ai_edit_failure_limits%rowtype;
begin
  if not exists (select 1 from public.user_apps where id=p_app_id and user_id=p_user_id) then
    return jsonb_build_object('ok',false,'error','App not found or access denied.');
  end if;
  select * into v_row from appora_private.ai_edit_failure_limits
   where user_id=p_user_id and app_id=p_app_id for update;
  if not found then return jsonb_build_object('ok',true,'allowed',true,'consecutive_failures',0); end if;
  if v_row.provider_cooldown_until is not null and v_row.provider_cooldown_until>now() then
    return jsonb_build_object('ok',true,'allowed',false,'blocked_reason','provider_cooldown',
      'consecutive_failures',v_row.consecutive_failures,'blocked_until',v_row.provider_cooldown_until,
      'retry_after_seconds',greatest(1,ceil(extract(epoch from (v_row.provider_cooldown_until-now())))::integer));
  end if;
  if v_row.blocked_until is not null and v_row.blocked_until>now() then
    return jsonb_build_object('ok',true,'allowed',false,'blocked_reason','failed_attempts',
      'consecutive_failures',v_row.consecutive_failures,'blocked_until',v_row.blocked_until,
      'retry_after_seconds',greatest(1,ceil(extract(epoch from (v_row.blocked_until-now())))::integer));
  end if;
  if v_row.blocked_until is not null and v_row.blocked_until<=now() then
    update appora_private.ai_edit_failure_limits set consecutive_failures=0,blocked_until=null,updated_at=now()
     where user_id=p_user_id and app_id=p_app_id;
    return jsonb_build_object('ok',true,'allowed',true,'consecutive_failures',0);
  end if;
  if v_row.provider_cooldown_until is not null and v_row.provider_cooldown_until<=now() then
    update appora_private.ai_edit_failure_limits set provider_cooldown_until=null,updated_at=now()
     where user_id=p_user_id and app_id=p_app_id;
  end if;
  return jsonb_build_object('ok',true,'allowed',true,'consecutive_failures',v_row.consecutive_failures);
end;
$function$;

CREATE OR REPLACE FUNCTION appora_private.claim_ai_edit_job(p_job_id uuid, p_github_run_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_job public.ai_edit_jobs%rowtype; v_html text;
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
 select * into v_job from public.ai_edit_jobs where id=p_job_id for update;
 if not found then raise exception 'ai_edit_job_not_found'; end if;
 if v_job.status='succeeded' then return jsonb_build_object('ok',true,'status','succeeded','duplicate',true); end if;
 if v_job.status='running' and v_job.github_run_id is distinct from p_github_run_id then raise exception 'ai_edit_job_already_claimed'; end if;
 if v_job.status not in ('queued','running') then raise exception 'ai_edit_job_not_claimable'; end if;
 select html_content into v_html from public.user_apps where id=v_job.app_id and user_id=v_job.user_id;
 if v_html is null then raise exception 'app_not_found_or_not_owned'; end if;
 update public.ai_edit_jobs set status='running',github_run_id=p_github_run_id,attempts=attempts+1,updated_at=now() where id=p_job_id;
 return jsonb_build_object('ok',true,'status','running','job_id',v_job.id,'request_id',v_job.request_id,
 'user_id',v_job.user_id,'app_id',v_job.app_id,'appora_app_id',v_job.appora_app_id,'app_name',v_job.app_name,
 'prompt',v_job.prompt,'original_html',v_html,'reserved_credits',v_job.reserved_credits,
 'supabase_url',current_setting('app.settings.supabase_url',true));
end $function$;

CREATE OR REPLACE FUNCTION appora_private.complete_ai_edit_job(p_job_id uuid, p_github_run_id bigint, p_html_content text, p_actual_credits bigint, p_usage_metadata jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_job public.ai_edit_jobs%rowtype; v_saved jsonb; v_app_id uuid;
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
 select * into v_job from public.ai_edit_jobs where id=p_job_id for update;
 if not found or v_job.status not in ('running','succeeded') then raise exception 'ai_edit_job_not_claimed'; end if;
 if v_job.github_run_id is distinct from p_github_run_id then raise exception 'ai_edit_runner_mismatch'; end if;
 if v_job.status='succeeded' then return jsonb_build_object('ok',true,'duplicate',true,'app_id',v_job.saved_app_id,'status','succeeded'); end if;
 v_saved:=appora_private.save_ai_edited_app(v_job.user_id,v_job.app_id,p_html_content,v_job.request_id,p_actual_credits,coalesce(p_usage_metadata,'{}'::jsonb));
 v_app_id:=nullif(v_saved->>'app_id','')::uuid;
 if v_app_id is null then raise exception 'ai_edit_save_failed'; end if;
 perform appora_private.reset_ai_edit_failures(v_job.user_id,v_job.app_id);
 update public.ai_edit_jobs set status='succeeded',saved_app_id=v_app_id,error_code=null,usage_metadata=coalesce(p_usage_metadata,'{}'::jsonb),updated_at=now() where id=p_job_id;
 return jsonb_build_object('ok',true,'app_id',v_app_id,'status','succeeded');
end $function$;

CREATE OR REPLACE FUNCTION appora_private.complete_ai_generation_job(p_job_id uuid, p_github_run_id bigint, p_html_content text, p_actual_credits bigint, p_usage_metadata jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_job public.ai_generation_jobs%rowtype; v_saved jsonb; v_app_id uuid;
 v_prompt bigint; v_output bigint; v_thinking bigint;
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
 select * into v_job from public.ai_generation_jobs where id=p_job_id for update;
 if not found or v_job.status not in ('running','succeeded') then raise exception 'ai_generation_job_not_claimed'; end if;
 if v_job.github_run_id is distinct from p_github_run_id then raise exception 'ai_generation_runner_mismatch'; end if;
 if v_job.status='succeeded' then return jsonb_build_object('ok',true,'duplicate',true,'app_id',v_job.saved_app_id,'status','succeeded'); end if;
 v_saved:=appora_private.save_ai_generated_app(v_job.user_id,v_job.app_name,v_job.app_idea,p_html_content,v_job.appora_app_id,v_job.request_id,p_actual_credits,coalesce(p_usage_metadata,'{}'::jsonb));
 v_app_id:=nullif(v_saved->>'app_id','')::uuid;
 if v_app_id is null then raise exception 'ai_generation_app_save_failed'; end if;
 v_prompt:=greatest(0,coalesce(nullif(p_usage_metadata->>'prompt_tokens','')::bigint,0));
 v_output:=greatest(0,coalesce(nullif(p_usage_metadata->>'candidate_tokens','')::bigint,0));
 v_thinking:=greatest(0,coalesce(nullif(p_usage_metadata->>'thinking_tokens','')::bigint,0));
 insert into public.ai_usage_events(request_id,user_id,appora_app_id,operation_type,model_id,prompt_tokens,output_tokens,thinking_tokens,total_tokens)
 values(v_job.request_id,v_job.user_id,v_job.appora_app_id,'generate','gemini-3.8-flash',
   case when coalesce((p_usage_metadata->>'usage_metadata_missing')::boolean,false) then null else v_prompt end,
   case when coalesce((p_usage_metadata->>'usage_metadata_missing')::boolean,false) then null else v_output end,
   case when coalesce((p_usage_metadata->>'usage_metadata_missing')::boolean,false) then null else v_thinking end,
   case when coalesce((p_usage_metadata->>'usage_metadata_missing')::boolean,false) then null else v_prompt+v_output+v_thinking end)
 on conflict (request_id) where request_id is not null do nothing;
 update public.ai_generation_jobs set status='succeeded',saved_app_id=v_app_id,error_code=null,usage_metadata=coalesce(p_usage_metadata,'{}'::jsonb),updated_at=now() where id=p_job_id;
 return jsonb_build_object('ok',true,'app_id',v_app_id,'status','succeeded','duplicate',coalesce((v_saved->>'duplicate')::boolean,false));
end; $function$;

CREATE OR REPLACE FUNCTION appora_private.consume_credits(p_user_id uuid, p_amount bigint, p_source text, p_idempotency_key text, p_metadata jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_balance bigint;
  v_grant record;
  v_take bigint;
  v_left bigint;
  v_allocations jsonb := '[]'::jsonb;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;
  if p_user_id is null or p_amount <= 0 or p_amount > 1000000
     or p_idempotency_key is null or length(trim(p_idempotency_key)) = 0
     or p_source is null or length(trim(p_source)) = 0 then
    raise exception 'invalid_credit_debit';
  end if;

  insert into appora_private.credit_accounts(user_id) values (p_user_id)
    on conflict (user_id) do nothing;
  select balance into v_balance from appora_private.credit_accounts
    where user_id = p_user_id for update;

  if exists (
    select 1 from appora_private.credit_ledger
    where user_id = p_user_id and idempotency_key = p_idempotency_key
  ) then
    return jsonb_build_object('ok', true, 'duplicate', true, 'balance', v_balance);
  end if;

  perform appora_private.expire_credit_grants(p_user_id);

  select balance into v_balance
  from appora_private.credit_accounts where user_id = p_user_id;

  if v_balance < p_amount then
    return jsonb_build_object('ok', false, 'reason', 'insufficient_credits', 'balance', v_balance);
  end if;

  v_left := p_amount;
  for v_grant in
    select id, remaining_amount
    from appora_private.credit_grants
    where user_id = p_user_id
      and remaining_amount > 0
      and (
        expires_at is null
        or expires_at > now()
        or (
          grant_type in ('monthly_plan','yearly_plan','bonus')
          and expires_at > now() - interval '7 days'
        )
      )
    order by expires_at asc nulls last, created_at asc
    for update
  loop
    exit when v_left = 0;
    v_take := least(v_left, v_grant.remaining_amount);
    update appora_private.credit_grants
    set remaining_amount = remaining_amount - v_take
    where id = v_grant.id;
    v_allocations := v_allocations || jsonb_build_array(
      jsonb_build_object('grant_id', v_grant.id, 'amount', v_take)
    );
    v_left := v_left - v_take;
  end loop;

  if v_left <> 0 then
    raise exception 'credit_grant_balance_mismatch';
  end if;

  update appora_private.credit_accounts
  set balance = balance - p_amount, updated_at = now()
  where user_id = p_user_id returning balance into v_balance;

  insert into appora_private.credit_ledger(
    user_id, entry_type, amount, balance_after, source, idempotency_key, metadata
  ) values (
    p_user_id, 'debit', -p_amount, v_balance, p_source, p_idempotency_key,
    coalesce(p_metadata, '{}'::jsonb) || jsonb_build_object('allocations', v_allocations)
  );

  return jsonb_build_object('ok', true, 'duplicate', false, 'balance', v_balance);
end;
$function$;

CREATE OR REPLACE FUNCTION appora_private.create_ai_edit_job(p_job_id uuid, p_user_id uuid, p_request_id uuid, p_app_id uuid, p_appora_app_id uuid, p_app_name text, p_prompt text, p_reserved_credits bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_res jsonb;
 v_existing public.ai_edit_jobs%rowtype;
 v_active_edit public.ai_edit_jobs%rowtype;
 v_active_generation public.ai_generation_jobs%rowtype;
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
 if p_job_id is null or p_job_id<>p_request_id or p_user_id is null or p_app_id is null or p_appora_app_id is null
 or p_app_name is null or length(btrim(p_app_name))=0 or length(p_app_name)>160
 or p_prompt is null or length(p_prompt)<100 or length(p_prompt)>2000000
 or p_reserved_credits is null or p_reserved_credits<=0 or p_reserved_credits>1000000 then raise exception 'invalid_ai_edit_job'; end if;

 perform pg_advisory_xact_lock(hashtextextended(p_user_id::text,0));

 select * into v_existing from public.ai_edit_jobs where request_id=p_request_id for update;
 if found then
  if v_existing.user_id<>p_user_id then raise exception 'ai_edit_job_conflict'; end if;
  return jsonb_build_object('ok',true,'existing',true,'job_id',v_existing.id,'status',v_existing.status);
 end if;

 select * into v_active_edit from public.ai_edit_jobs
 where user_id=p_user_id and status in ('queued','running')
 order by created_at desc limit 1 for update;
 if found then
  return jsonb_build_object('ok',false,'reason','ai_operation_in_progress','active_operation','edit','status',v_active_edit.status);
 end if;

 select * into v_active_generation from public.ai_generation_jobs
 where user_id=p_user_id and status in ('queued','running')
 order by created_at desc limit 1 for update;
 if found then
  return jsonb_build_object('ok',false,'reason','ai_operation_in_progress','active_operation','generate','status',v_active_generation.status);
 end if;

 perform 1 from public.user_apps where id=p_app_id and user_id=p_user_id for update;
 if not found then raise exception 'app_not_found_or_not_owned'; end if;

 v_res:=appora_private.reserve_ai_credits(p_user_id,p_request_id,p_reserved_credits,'edit');
 if coalesce((v_res->>'ok')::boolean,false) is not true or coalesce(v_res->>'status','')<>'reserved' then
  return coalesce(v_res,'{"ok":false,"reason":"credit_reservation_failed"}'::jsonb);
 end if;
 insert into public.ai_edit_jobs(id,request_id,user_id,app_id,appora_app_id,app_name,prompt,reserved_credits)
 values(p_job_id,p_request_id,p_user_id,p_app_id,p_appora_app_id,btrim(p_app_name),p_prompt,p_reserved_credits);
 return jsonb_build_object('ok',true,'existing',false,'job_id',p_job_id,'status','queued','reserved_credits',p_reserved_credits);
end;
$function$;

CREATE OR REPLACE FUNCTION appora_private.create_ai_generation_job(p_job_id uuid, p_user_id uuid, p_request_id uuid, p_appora_app_id uuid, p_app_name text, p_app_idea text, p_prompt text, p_reserved_credits bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_res jsonb;
 v_existing public.ai_generation_jobs%rowtype;
 v_active_generation public.ai_generation_jobs%rowtype;
 v_active_edit public.ai_edit_jobs%rowtype;
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
 if p_job_id is null or p_user_id is null or p_request_id is null or p_appora_app_id is null or p_job_id<>p_request_id
 or p_app_name is null or length(btrim(p_app_name))=0 or length(p_app_name)>160
 or p_app_idea is null or length(btrim(p_app_idea))=0 or length(p_app_idea)>20000
 or p_prompt is null or length(p_prompt)<100 or length(p_prompt)>100000
 or p_reserved_credits is null or p_reserved_credits<=0 or p_reserved_credits>1000000 then raise exception 'invalid_ai_generation_job'; end if;

 perform pg_advisory_xact_lock(hashtextextended(p_user_id::text,0));

 select * into v_existing from public.ai_generation_jobs where request_id=p_request_id for update;
 if found then
  if v_existing.user_id<>p_user_id then raise exception 'ai_generation_job_conflict'; end if;
  return jsonb_build_object('ok',true,'existing',true,'job_id',v_existing.id,'status',v_existing.status);
 end if;

 select * into v_active_generation from public.ai_generation_jobs
 where user_id=p_user_id and status in ('queued','running')
 order by created_at desc limit 1 for update;
 if found then
  return jsonb_build_object('ok',false,'reason','ai_operation_in_progress','active_operation','generate','status',v_active_generation.status);
 end if;

 select * into v_active_edit from public.ai_edit_jobs
 where user_id=p_user_id and status in ('queued','running')
 order by created_at desc limit 1 for update;
 if found then
  return jsonb_build_object('ok',false,'reason','ai_operation_in_progress','active_operation','edit','status',v_active_edit.status);
 end if;

 v_res:=appora_private.reserve_ai_credits(p_user_id,p_request_id,p_reserved_credits,'generate');
 if coalesce((v_res->>'ok')::boolean,false) is not true or coalesce(v_res->>'status','')<>'reserved' then
  return coalesce(v_res,'{"ok":false,"reason":"credit_reservation_failed"}'::jsonb);
 end if;
 insert into public.ai_generation_jobs(id,request_id,user_id,appora_app_id,app_name,app_idea,prompt,reserved_credits,status)
 values(p_job_id,p_request_id,p_user_id,p_appora_app_id,btrim(p_app_name),p_app_idea,p_prompt,p_reserved_credits,'queued');
 return jsonb_build_object('ok',true,'existing',false,'job_id',p_job_id,'status','queued','reserved_credits',p_reserved_credits,'balance',v_res->'balance');
end;
$function$;

CREATE OR REPLACE FUNCTION appora_private.emit_credit_ledger_notification()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_title text; v_message text; v_amount bigint := abs(new.amount);
begin
  if new.entry_type = 'grant' then v_title := 'Credits added'; v_message := v_amount::text||' Credits have been added to your balance.';
  elsif new.entry_type = 'refund' then v_title := 'Credits refunded'; v_message := v_amount::text||' Credits have been returned to your balance.';
  elsif new.entry_type = 'debit' then v_title := 'Credits used'; v_message := v_amount::text||' Credits have been used. Check Billing & Credits for details.';
  else return new; end if;
  insert into public.app_notifications(user_id,category,title,message,dedupe_key,related_entity_type,related_entity_id)
  values(new.user_id,'credits',v_title,v_message,'credit-ledger:'||new.id::text,'credit_ledger',new.id)
  on conflict (dedupe_key) do nothing;
  return new;
end; $function$;

CREATE OR REPLACE FUNCTION appora_private.emit_job_status_notification()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_new jsonb := to_jsonb(new);
  v_old jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) else '{}'::jsonb end;
  v_status text := coalesce(v_new ->> 'status', '');
  v_previous_status text := coalesce(v_old ->> 'status', '');
  v_user_id uuid := nullif(v_new ->> 'user_id', '')::uuid;
  v_job_id uuid := nullif(v_new ->> 'id', '')::uuid;
  v_category text; v_title text; v_message text;
begin
  if tg_op = 'UPDATE' and v_status is not distinct from v_previous_status then return new; end if;
  if tg_table_name = 'apk_build_jobs' then
    v_category := 'apk';
    if v_status = 'completed' then v_title := 'APK build completed'; v_message := 'Your Android APK is ready to download. Re-downloads are free.';
    elsif v_status = 'failed' then v_title := 'APK build failed'; v_message := 'Your APK build could not be completed. Any eligible reserved Credits are handled by the refund process.';
    else return new; end if;
  elsif tg_table_name = 'ai_generation_jobs' then
    v_category := 'ai';
    if v_status = 'succeeded' then v_title := 'AI app generation completed'; v_message := 'Your app has been generated and saved successfully.';
    elsif v_status = 'failed' then v_title := 'AI app generation failed'; v_message := 'Your app could not be generated. Reserved Credits are released according to the billing rules.';
    else return new; end if;
  elsif tg_table_name = 'ai_edit_jobs' then
    v_category := 'ai';
    if v_status = 'succeeded' then v_title := 'AI app edit completed'; v_message := 'Your updated app has been saved successfully.';
    elsif v_status = 'failed' then v_title := 'AI app edit failed'; v_message := 'Your previous app remains safe. Reserved Credits are released according to the billing rules.';
    else return new; end if;
  else return new; end if;
  if v_user_id is null or v_job_id is null then return new; end if;
  insert into public.app_notifications(user_id,category,title,message,dedupe_key,related_entity_type,related_entity_id)
  values(v_user_id,v_category,v_title,v_message,'job:'||tg_table_name||':'||v_job_id::text||':'||v_status,tg_table_name,v_job_id)
  on conflict (dedupe_key) do nothing;
  return new;
end; $function$;

CREATE OR REPLACE FUNCTION appora_private.expire_credit_grants(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_grant record;
  v_balance bigint;
  v_amount bigint;
  v_total bigint := 0;
  v_count integer := 0;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;
  if p_user_id is null then raise exception 'invalid_user'; end if;

  insert into appora_private.credit_accounts(user_id)
  values (p_user_id) on conflict (user_id) do nothing;

  select balance into v_balance
  from appora_private.credit_accounts
  where user_id = p_user_id
  for update;

  for v_grant in
    select id, remaining_amount
    from appora_private.credit_grants
    where user_id = p_user_id
      and remaining_amount > 0
      and expires_at is not null
      and case
        when grant_type in ('monthly_plan','yearly_plan','bonus')
          then expires_at + interval '7 days' <= now()
        else expires_at <= now()
      end
    for update
  loop
    v_amount := v_grant.remaining_amount;
    update appora_private.credit_grants
    set remaining_amount = 0
    where id = v_grant.id and user_id = p_user_id;

    if v_amount > 0 then
      update appora_private.credit_accounts
      set balance = greatest(balance - v_amount, 0), updated_at = now()
      where user_id = p_user_id
      returning balance into v_balance;

      insert into appora_private.credit_ledger(
        user_id, grant_id, entry_type, amount, balance_after,
        source, idempotency_key, metadata
      ) values (
        p_user_id, v_grant.id, 'expiry', -v_amount, v_balance,
        'grant_expiry', 'expiry:' || v_grant.id::text,
        jsonb_build_object('expired_at', now(), 'policy', 'subscription_7_day_grace')
      ) on conflict (user_id, idempotency_key) do nothing;

      v_count := v_count + 1;
      v_total := v_total + v_amount;
    end if;
  end loop;

  select balance into v_balance
  from appora_private.credit_accounts
  where user_id = p_user_id;

  return jsonb_build_object(
    'ok', true, 'expired_grants', v_count,
    'expired_credits', v_total, 'balance', coalesce(v_balance,0)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION appora_private.fail_ai_edit_job(p_job_id uuid, p_github_run_id bigint, p_error_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_job public.ai_edit_jobs%rowtype; v_res appora_private.ai_credit_reservations%rowtype; v_release jsonb; v_code text; v_limit jsonb;
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
 select * into v_job from public.ai_edit_jobs where id=p_job_id for update;
 if not found then return jsonb_build_object('ok',false,'reason','job_not_found'); end if;
 if v_job.github_run_id is distinct from p_github_run_id then raise exception 'ai_edit_runner_mismatch'; end if;
 if v_job.status='succeeded' then return jsonb_build_object('ok',true,'status','succeeded','already_saved',true); end if;
 if v_job.status='failed' then return jsonb_build_object('ok',true,'status','failed','duplicate',true); end if;
 select * into v_res from appora_private.ai_credit_reservations where request_id=v_job.request_id and user_id=v_job.user_id for update;
 if found and v_res.status='reserved' then v_release:=appora_private.release_ai_credits(v_job.user_id,v_job.request_id,'edit_failed');
 elsif found and v_res.status='settled' then raise exception 'cannot_fail_settled_edit'; end if;
 v_code:=left(coalesce(nullif(p_error_code,''),'edit_failed'),80);
 if v_code='provider_temporary_failure' then
   perform appora_private.set_ai_edit_provider_cooldown(v_job.user_id,v_job.app_id);
 elsif v_code not in ('workflow_dispatch_failed','worker_failed','runner_timeout','provider_usage_metadata_missing') then
   v_limit:=appora_private.record_ai_edit_failure(v_job.user_id,v_job.app_id);
 end if;
 update public.ai_edit_jobs set status='failed',error_code=v_code,updated_at=now() where id=p_job_id;
 return jsonb_build_object('ok',true,'status','failed','credits_released',coalesce(v_release->>'status','not_reserved'),
   'failure_counted',v_limit is not null,'failure_count',v_limit->'consecutive_failures','blocked',v_limit->'blocked');
end $function$;

CREATE OR REPLACE FUNCTION appora_private.fail_ai_generation_job(p_job_id uuid, p_github_run_id bigint, p_error_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_job public.ai_generation_jobs%rowtype; v_res appora_private.ai_credit_reservations%rowtype; v_release jsonb;
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
 select * into v_job from public.ai_generation_jobs where id=p_job_id for update;
 if not found then return jsonb_build_object('ok',false,'reason','job_not_found'); end if;
 if v_job.status='queued' and v_job.github_run_id is null and p_github_run_id is not null then
  update public.ai_generation_jobs set github_run_id=p_github_run_id where id=p_job_id;
  v_job.github_run_id:=p_github_run_id;
 end if;
 if v_job.github_run_id is distinct from p_github_run_id then raise exception 'ai_generation_runner_mismatch'; end if;
 if v_job.status='succeeded' then return jsonb_build_object('ok',true,'status','succeeded','already_saved',true); end if;
 if v_job.status='failed' then return jsonb_build_object('ok',true,'status','failed','duplicate',true); end if;
 select * into v_res from appora_private.ai_credit_reservations where request_id=v_job.request_id and user_id=v_job.user_id for update;
 if found and v_res.status='reserved' then v_release:=appora_private.release_ai_credits(v_job.user_id,v_job.request_id,'generation_failed');
 elsif found and v_res.status='settled' then raise exception 'cannot_fail_settled_generation'; end if;
 update public.ai_generation_jobs set status='failed',error_code=left(coalesce(nullif(p_error_code,''),'generation_failed'),80),updated_at=now() where id=p_job_id;
 return jsonb_build_object('ok',true,'status','failed','credits_released',coalesce(v_release->>'status','not_reserved'));
end; $function$;

CREATE OR REPLACE FUNCTION appora_private.grant_credits(p_user_id uuid, p_amount bigint, p_grant_type text, p_source text, p_idempotency_key text, p_expires_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_metadata jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_balance bigint;
  v_grant_id uuid;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;
  if p_user_id is null or p_amount <= 0 or p_amount > 1000000
     or p_idempotency_key is null or length(trim(p_idempotency_key)) = 0
     or p_grant_type not in ('topup','monthly_plan','yearly_plan','bonus','refund','admin_adjustment')
     or p_source is null or length(trim(p_source)) = 0 then
    raise exception 'invalid_credit_grant';
  end if;

  insert into appora_private.credit_accounts(user_id) values (p_user_id)
    on conflict (user_id) do nothing;
  select balance into v_balance from appora_private.credit_accounts
    where user_id = p_user_id for update;

  if exists (select 1 from appora_private.credit_ledger
             where user_id = p_user_id and idempotency_key = p_idempotency_key) then
    return jsonb_build_object('ok', true, 'duplicate', true, 'balance', v_balance);
  end if;

  insert into appora_private.credit_grants(
    user_id, grant_type, source, granted_amount, remaining_amount,
    expires_at, idempotency_key, metadata
  ) values (
    p_user_id, p_grant_type, p_source, p_amount, p_amount,
    p_expires_at, p_idempotency_key, coalesce(p_metadata, '{}'::jsonb)
  ) returning id into v_grant_id;

  update appora_private.credit_accounts
    set balance = balance + p_amount, updated_at = now()
    where user_id = p_user_id returning balance into v_balance;

  insert into appora_private.credit_ledger(
    user_id, grant_id, entry_type, amount, balance_after, source, idempotency_key, metadata
  ) values (
    p_user_id, v_grant_id, 'grant', p_amount, v_balance, p_source,
    p_idempotency_key, coalesce(p_metadata, '{}'::jsonb)
  );
  return jsonb_build_object('ok', true, 'duplicate', false, 'balance', v_balance, 'grant_id', v_grant_id);
end;
$function$;

CREATE OR REPLACE FUNCTION appora_private.record_ai_edit_failure(p_user_id uuid, p_app_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'appora_private', 'public'
AS $function$
declare
  v_count integer;
  v_blocked_until timestamptz;
begin
  if not exists (select 1 from public.user_apps where id = p_app_id and user_id = p_user_id) then
    return jsonb_build_object('ok', false, 'error', 'App not found or access denied.');
  end if;
  insert into appora_private.ai_edit_failure_limits(user_id, app_id, consecutive_failures, last_failure_at, updated_at)
  values (p_user_id, p_app_id, 1, now(), now())
  on conflict (user_id, app_id) do update
    set consecutive_failures = case
          when appora_private.ai_edit_failure_limits.blocked_until is not null
               and appora_private.ai_edit_failure_limits.blocked_until <= now() then 1
          else appora_private.ai_edit_failure_limits.consecutive_failures + 1
        end,
        blocked_until = null,
        last_failure_at = now(),
        updated_at = now()
  returning consecutive_failures into v_count;
  if v_count >= 3 then
    v_blocked_until := now() + interval '30 minutes';
    update appora_private.ai_edit_failure_limits
       set blocked_until = v_blocked_until, updated_at = now()
     where user_id = p_user_id and app_id = p_app_id;
  end if;
  return jsonb_build_object(
    'ok', true, 'consecutive_failures', v_count,
    'blocked', (v_blocked_until is not null),
    'blocked_until', v_blocked_until
  );
end;
$function$;

CREATE OR REPLACE FUNCTION appora_private.recover_stale_ai_credit_reservations(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_res record; v_result jsonb; v_recovered jsonb:='[]'::jsonb; v_count integer:=0;
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
 if p_user_id is null then raise exception 'invalid_user'; end if;
 for v_res in
  select r.request_id from appora_private.ai_credit_reservations r
  where r.user_id=p_user_id and r.status='reserved' and r.saved_app_id is null
   and r.created_at<now()-interval '10 minutes'
   and not exists(select 1 from public.ai_generation_jobs j where j.request_id=r.request_id and j.status in ('queued','running'))
   and not exists(select 1 from public.ai_edit_jobs j where j.request_id=r.request_id and j.status in ('queued','running'))
  order by r.created_at for update skip locked
 loop
  v_result:=appora_private.release_ai_credits(p_user_id,v_res.request_id,'stale_interrupted_request');
  if coalesce(v_result->>'status','')='released' then
   v_count:=v_count+1;
   v_recovered:=v_recovered||jsonb_build_array(jsonb_build_object('request_id',v_res.request_id,'restored_credits',coalesce((v_result->>'restored_credits')::bigint,0)));
  end if;
 end loop;
 return jsonb_build_object('ok',true,'recovered_count',v_count,'recovered',v_recovered);
end $function$;

CREATE OR REPLACE FUNCTION appora_private.release_ai_credits(p_user_id uuid, p_request_id uuid, p_reason text DEFAULT 'failed'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_res appora_private.ai_credit_reservations%rowtype;
  v_restored bigint;
  v_balance bigint;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then
    raise exception 'not_authorized';
  end if;

  select * into v_res
    from appora_private.ai_credit_reservations
   where request_id=p_request_id and user_id=p_user_id
   for update;

  if not found then
    return jsonb_build_object(
      'ok',true,'duplicate',false,'status','not_found',
      'restored_credits',0
    );
  end if;

  if v_res.status='released' then
    select balance into v_balance
      from appora_private.credit_accounts
     where user_id=p_user_id;
    return jsonb_build_object(
      'ok',true,'duplicate',true,'status','released','balance',v_balance
    );
  end if;

  if v_res.status<>'reserved' then
    raise exception 'ai_reservation_already_settled';
  end if;

  v_restored := appora_private.restore_ai_reservation_credits(
    p_user_id,p_request_id,v_res.reserved_credits,p_reason
  );

  update appora_private.ai_credit_reservations
     set status='released',updated_at=now()
   where request_id=p_request_id;

  select balance into v_balance
    from appora_private.credit_accounts
   where user_id=p_user_id;

  return jsonb_build_object(
    'ok',true,'duplicate',false,'status','released',
    'restored_credits',v_restored,'balance',v_balance
  );
end;
$function$;

CREATE OR REPLACE FUNCTION appora_private.reserve_ai_credits(p_user_id uuid, p_request_id uuid, p_amount bigint, p_operation_type text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_debit jsonb;
  v_allocations jsonb;
  v_balance bigint;
  v_existing appora_private.ai_credit_reservations%rowtype;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then raise exception 'not_authorized'; end if;
  if p_user_id is null or p_request_id is null or p_amount <= 0 or p_amount > 1000000
     or p_operation_type not in ('generate','edit') then raise exception 'invalid_ai_reservation'; end if;

  perform 1 from appora_private.credit_accounts where user_id=p_user_id for update;
  select * into v_existing from appora_private.ai_credit_reservations
    where request_id=p_request_id for update;
  if found then
    if v_existing.user_id <> p_user_id or v_existing.reserved_credits <> p_amount
       or v_existing.operation_type <> p_operation_type then raise exception 'ai_reservation_conflict'; end if;
    select balance into v_balance from appora_private.credit_accounts where user_id=p_user_id;
    return jsonb_build_object('ok',true,'duplicate',true,'status',v_existing.status,
      'reserved_credits',v_existing.reserved_credits,'charged_credits',v_existing.charged_credits,'balance',coalesce(v_balance,0));
  end if;

  v_debit := appora_private.consume_credits(
    p_user_id,p_amount,'ai_'||p_operation_type||'_reservation',
    'ai-reserve:'||p_request_id::text,
    jsonb_build_object('request_id',p_request_id,'operation_type',p_operation_type)
  );
  if coalesce((v_debit->>'ok')::boolean,false)=false then return v_debit; end if;

  select metadata->'allocations' into v_allocations
    from appora_private.credit_ledger
    where user_id=p_user_id and idempotency_key='ai-reserve:'||p_request_id::text
      and entry_type='debit';
  insert into appora_private.ai_credit_reservations(
    request_id,user_id,operation_type,reserved_credits,allocations
  ) values (p_request_id,p_user_id,p_operation_type,p_amount,coalesce(v_allocations,'[]'::jsonb));

  select balance into v_balance from appora_private.credit_accounts where user_id=p_user_id;
  return jsonb_build_object('ok',true,'duplicate',false,'status','reserved',
    'reserved_credits',p_amount,'balance',v_balance);
end;
$function$;

CREATE OR REPLACE FUNCTION appora_private.reset_ai_edit_failures(p_user_id uuid, p_app_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'appora_private', 'public'
AS $function$
begin
  if not exists (select 1 from public.user_apps where id=p_app_id and user_id=p_user_id) then
    return jsonb_build_object('ok',false,'error','App not found or access denied.');
  end if;
  insert into appora_private.ai_edit_failure_limits(user_id,app_id,consecutive_failures,blocked_until,provider_cooldown_until,updated_at)
  values(p_user_id,p_app_id,0,null,null,now())
  on conflict(user_id,app_id) do update
    set consecutive_failures=0,blocked_until=null,provider_cooldown_until=null,updated_at=now();
  return jsonb_build_object('ok',true,'consecutive_failures',0);
end;
$function$;

CREATE OR REPLACE FUNCTION appora_private.restore_ai_reservation_credits(p_user_id uuid, p_request_id uuid, p_restore_amount bigint, p_reason text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_res appora_private.ai_credit_reservations%rowtype;
  v_item jsonb;
  v_grant_id uuid;
  v_alloc bigint;
  v_restore bigint;
  v_left bigint;
  v_total bigint := 0;
  v_balance bigint;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;

  select * into v_res
  from appora_private.ai_credit_reservations
  where request_id = p_request_id and user_id = p_user_id
  for update;
  if not found then raise exception 'ai_reservation_not_found'; end if;
  if p_restore_amount < 0 or p_restore_amount > v_res.reserved_credits then
    raise exception 'invalid_ai_restore_amount';
  end if;

  v_left := p_restore_amount;
  for v_item in
    select value
    from jsonb_array_elements(v_res.allocations) with ordinality as a(value,ord)
    order by ord desc
  loop
    exit when v_left = 0;
    v_grant_id := (v_item->>'grant_id')::uuid;
    v_alloc := (v_item->>'amount')::bigint;
    v_restore := least(v_left, v_alloc);

    update appora_private.credit_grants
    set remaining_amount = remaining_amount + v_restore
    where id = v_grant_id
      and user_id = p_user_id
      and (expires_at is null or expires_at > now()
        or (grant_type in ('monthly_plan','yearly_plan','bonus')
            and expires_at > now() - interval '7 days'))
      and remaining_amount + v_restore <= granted_amount;

    if found then
      v_total := v_total + v_restore;
      v_left := v_left - v_restore;
    end if;
  end loop;

  if v_total > 0 then
    update appora_private.credit_accounts
    set balance = balance + v_total, updated_at = now()
    where user_id = p_user_id returning balance into v_balance;

    insert into appora_private.credit_ledger(
      user_id, entry_type, amount, balance_after, source, idempotency_key, metadata
    ) values (
      p_user_id, 'refund', v_total, v_balance, 'ai_' || p_reason || '_release',
      'ai-restore:' || p_request_id::text,
      jsonb_build_object(
        'request_id', p_request_id,
        'requested_restore', p_restore_amount,
        'restored', v_total,
        'reason', p_reason
      )
    ) on conflict (user_id,idempotency_key) do nothing;
  end if;

  return v_total;
end;
$function$;

CREATE OR REPLACE FUNCTION appora_private.save_ai_edited_app(p_user_id uuid, p_app_id uuid, p_html_content text, p_request_id uuid, p_actual_credits bigint, p_usage_metadata jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_updated_id uuid;
  v_settlement jsonb;
  v_res appora_private.ai_credit_reservations%rowtype;
begin
  if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
  if p_user_id is null or p_app_id is null or p_request_id is null
     or p_html_content is null or length(p_html_content)<20 or length(p_html_content)>2000000
     or position('<!doctype html' in lower(p_html_content))=0
     or position('</html>' in lower(p_html_content))=0
     or p_actual_credits is null or p_actual_credits<0 or p_actual_credits>1000000 then
    raise exception 'invalid_ai_edit_save';
  end if;
  select * into v_res from appora_private.ai_credit_reservations
   where request_id=p_request_id and user_id=p_user_id for update;
  if not found or v_res.operation_type<>'edit' then raise exception 'ai_edit_reservation_not_found'; end if;
  if v_res.status='settled' then
    if v_res.saved_app_id is null or v_res.saved_app_id<>p_app_id then
      raise exception 'settled_edit_app_mismatch';
    end if;
    return jsonb_build_object('ok',true,'duplicate',true,'app_id',v_res.saved_app_id,
      'settlement',jsonb_build_object('ok',true,'duplicate',true,'status','settled','charged_credits',v_res.charged_credits));
  end if;
  if v_res.status<>'reserved' then raise exception 'ai_edit_reservation_not_active'; end if;
  update public.user_apps set html_content=p_html_content,updated_at=now()
   where id=p_app_id and user_id=p_user_id returning id into v_updated_id;
  if v_updated_id is null then raise exception 'app_not_found_or_not_owned'; end if;
  v_settlement:=appora_private.settle_ai_credits(p_user_id,p_request_id,p_actual_credits,coalesce(p_usage_metadata,'{}'::jsonb));
  update appora_private.ai_credit_reservations set saved_app_id=v_updated_id,updated_at=now()
   where request_id=p_request_id;
  return jsonb_build_object('ok',true,'duplicate',false,'app_id',v_updated_id,'settlement',v_settlement);
end;
$function$;

CREATE OR REPLACE FUNCTION appora_private.save_ai_generated_app(p_user_id uuid, p_app_name text, p_app_idea text, p_html_content text, p_appora_app_id uuid, p_request_id uuid, p_actual_credits bigint, p_usage_metadata jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_res appora_private.ai_credit_reservations%rowtype;
  v_saved_id uuid;
  v_settlement jsonb;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then
    raise exception 'not_authorized';
  end if;

  if p_user_id is null or p_request_id is null or p_appora_app_id is null
     or p_app_name is null or length(btrim(p_app_name))=0 or length(p_app_name)>160
     or p_app_idea is null or length(btrim(p_app_idea))=0 or length(p_app_idea)>20000
     or p_html_content is null or length(p_html_content)<20 or length(p_html_content)>2000000
     or position('<!doctype html' in lower(p_html_content))=0
     or position('</html>' in lower(p_html_content))=0
     or p_actual_credits is null or p_actual_credits<0 or p_actual_credits>1000000 then
    raise exception 'invalid_ai_generation_save';
  end if;

  select * into v_res
    from appora_private.ai_credit_reservations
   where request_id=p_request_id and user_id=p_user_id
   for update;

  if not found or v_res.operation_type<>'generate' then
    raise exception 'ai_generation_reservation_not_found';
  end if;

  if v_res.status='settled' then
    if v_res.saved_app_id is null then
      raise exception 'settled_generation_missing_saved_app';
    end if;
    return jsonb_build_object(
      'ok',true,'duplicate',true,'app_id',v_res.saved_app_id,
      'settlement',jsonb_build_object(
        'ok',true,'duplicate',true,'status','settled',
        'charged_credits',v_res.charged_credits
      )
    );
  end if;

  if v_res.status<>'reserved' then
    raise exception 'ai_generation_reservation_not_active';
  end if;

  insert into public.user_apps
    (user_id,app_name,app_idea,html_content,appora_app_id)
  values
    (p_user_id,btrim(p_app_name),p_app_idea,p_html_content,p_appora_app_id)
  returning id into v_saved_id;

  v_settlement := appora_private.settle_ai_credits(
    p_user_id,p_request_id,p_actual_credits,coalesce(p_usage_metadata,'{}'::jsonb)
  );

  update appora_private.ai_credit_reservations
     set saved_app_id=v_saved_id,updated_at=now()
   where request_id=p_request_id and user_id=p_user_id;

  return jsonb_build_object(
    'ok',true,'duplicate',false,'app_id',v_saved_id,'settlement',v_settlement
  );
end;
$function$;

CREATE OR REPLACE FUNCTION appora_private.set_ai_edit_provider_cooldown(p_user_id uuid, p_app_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'appora_private', 'public'
AS $function$
declare v_until timestamptz;
begin
  if not exists (select 1 from public.user_apps where id=p_app_id and user_id=p_user_id) then
    return jsonb_build_object('ok',false,'error','App not found or access denied.');
  end if;
  v_until:=now()+interval '1 minute';
  insert into appora_private.ai_edit_failure_limits(user_id,app_id,consecutive_failures,provider_cooldown_until,updated_at)
  values(p_user_id,p_app_id,0,v_until,now())
  on conflict(user_id,app_id) do update
    set provider_cooldown_until=v_until,updated_at=now();
  return jsonb_build_object('ok',true,'provider_cooldown_until',v_until);
end;
$function$;

CREATE OR REPLACE FUNCTION appora_private.settle_ai_credits(p_user_id uuid, p_request_id uuid, p_actual_credits bigint, p_usage_metadata jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_res appora_private.ai_credit_reservations%rowtype;
  v_restore bigint;
  v_restored bigint;
  v_balance bigint;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then raise exception 'not_authorized'; end if;
  select * into v_res from appora_private.ai_credit_reservations where request_id=p_request_id and user_id=p_user_id for update;
  if not found then raise exception 'ai_reservation_not_found'; end if;
  if v_res.status='settled' then
    select balance into v_balance from appora_private.credit_accounts where user_id=p_user_id;
    return jsonb_build_object('ok',true,'duplicate',true,'status',v_res.status,'charged_credits',v_res.charged_credits,'balance',v_balance);
  end if;
  if v_res.status<>'reserved' or p_actual_credits<0 or p_actual_credits>v_res.reserved_credits then
    raise exception 'invalid_ai_settlement';
  end if;
  v_restore := v_res.reserved_credits-p_actual_credits;
  v_restored := appora_private.restore_ai_reservation_credits(p_user_id,p_request_id,v_restore,'settlement');
  update appora_private.ai_credit_reservations set status='settled',charged_credits=p_actual_credits,
    usage_metadata=coalesce(p_usage_metadata,'{}'::jsonb),updated_at=now()
    where request_id=p_request_id;
  select balance into v_balance from appora_private.credit_accounts where user_id=p_user_id;
  return jsonb_build_object('ok',true,'duplicate',false,'status','settled',
    'charged_credits',p_actual_credits,'restored_credits',v_restored,'balance',v_balance);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_billing_report()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_customers jsonb;
  v_payments jsonb;
  v_subscriptions jsonb;
  v_entitlements jsonb;
  v_credit_grants jsonb;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;

  select coalesce(jsonb_agg(row_data order by created_at desc), '[]'::jsonb)
    into v_customers
  from (
    select
      p.created_at,
      jsonb_build_object(
        'user_id', p.user_id,
        'full_name', p.full_name,
        'email', p.email,
        'phone', p.phone,
        'created_at', p.created_at,
        'apps_created', coalesce(a.apps_created, 0),
        'credit_balance', coalesce(c.balance, 0)
      ) as row_data
    from public.customer_profiles p
    left join (
      select user_id, count(*)::integer as apps_created
      from public.user_apps
      group by user_id
    ) a on a.user_id = p.user_id
    left join appora_private.credit_accounts c on c.user_id = p.user_id
    order by p.created_at desc
    limit 500
  ) customer_rows;

  select coalesce(jsonb_agg(row_data order by created_at desc), '[]'::jsonb)
    into v_payments
  from (
    select created_at,
      jsonb_build_object(
        'id', id, 'user_id', user_id, 'product_code', product_code,
        'amount_paise', amount_paise, 'currency', currency, 'status', status,
        'created_at', created_at, 'paid_at', paid_at,
        'fulfillment_status', fulfillment_status
      ) as row_data
    from public.payment_orders
    order by created_at desc
    limit 500
  ) payment_rows;

  select coalesce(jsonb_agg(row_data order by ends_at desc), '[]'::jsonb)
    into v_subscriptions
  from (
    select ends_at,
      jsonb_build_object(
        'user_id', user_id, 'plan_code', plan_code,
        'billing_interval', billing_interval, 'status', status,
        'starts_at', starts_at, 'ends_at', ends_at
      ) as row_data
    from appora_private.billing_subscriptions
    order by ends_at desc
    limit 500
  ) subscription_rows;

  select coalesce(jsonb_agg(row_data order by created_at desc), '[]'::jsonb)
    into v_entitlements
  from (
    select created_at,
      jsonb_build_object(
        'user_id', user_id, 'app_id', app_id,
        'entitlement_type', entitlement_type, 'app_format', app_format,
        'created_at', created_at, 'used_at', used_at
      ) as row_data
    from appora_private.app_entitlements
    order by created_at desc
    limit 500
  ) entitlement_rows;

  select coalesce(jsonb_agg(row_data order by created_at desc), '[]'::jsonb)
    into v_credit_grants
  from (
    select created_at,
      jsonb_build_object(
        'user_id', user_id, 'grant_type', grant_type, 'source', source,
        'granted_amount', granted_amount, 'remaining_amount', remaining_amount,
        'expires_at', expires_at, 'created_at', created_at
      ) as row_data
    from appora_private.credit_grants
    order by created_at desc
    limit 500
  ) grant_rows;

  return jsonb_build_object(
    'customers', v_customers,
    'payments', v_payments,
    'subscriptions', v_subscriptions,
    'entitlements', v_entitlements,
    'credit_grants', v_credit_grants,
    'limits', jsonb_build_object(
      'customers', 500, 'payments', 500, 'subscriptions', 500,
      'entitlements', 500, 'credit_grants', 500
    )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.appora_check_ai_edit_limit(p_user_id uuid, p_app_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'appora_private', 'public'
AS $function$ select appora_private.check_ai_edit_limit(p_user_id,p_app_id); $function$;

CREATE OR REPLACE FUNCTION public.appora_claim_ai_edit_job(p_job_id uuid, p_github_run_id bigint)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ select appora_private.claim_ai_edit_job($1,$2); $function$;

CREATE OR REPLACE FUNCTION public.appora_complete_ai_edit_job(p_job_id uuid, p_github_run_id bigint, p_html_content text, p_actual_credits bigint, p_usage_metadata jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ select appora_private.complete_ai_edit_job($1,$2,$3,$4,$5); $function$;

CREATE OR REPLACE FUNCTION public.appora_complete_ai_generation_job(p_job_id uuid, p_github_run_id bigint, p_html_content text, p_actual_credits bigint, p_usage_metadata jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ select appora_private.complete_ai_generation_job($1,$2,$3,$4,$5); $function$;

CREATE OR REPLACE FUNCTION public.appora_create_ai_edit_job(p_job_id uuid, p_user_id uuid, p_request_id uuid, p_app_id uuid, p_appora_app_id uuid, p_app_name text, p_prompt text, p_reserved_credits bigint)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ select appora_private.create_ai_edit_job($1,$2,$3,$4,$5,$6,$7,$8); $function$;

CREATE OR REPLACE FUNCTION public.appora_create_ai_generation_job(p_job_id uuid, p_user_id uuid, p_request_id uuid, p_appora_app_id uuid, p_app_name text, p_app_idea text, p_prompt text, p_reserved_credits bigint)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ select appora_private.create_ai_generation_job($1,$2,$3,$4,$5,$6,$7,$8); $function$;

CREATE OR REPLACE FUNCTION public.appora_fail_ai_edit_job(p_job_id uuid, p_github_run_id bigint, p_error_code text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ select appora_private.fail_ai_edit_job($1,$2,$3); $function$;

CREATE OR REPLACE FUNCTION public.appora_fail_ai_generation_job(p_job_id uuid, p_github_run_id bigint, p_error_code text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ select appora_private.fail_ai_generation_job($1,$2,$3); $function$;

CREATE OR REPLACE FUNCTION public.appora_record_ai_edit_failure(p_user_id uuid, p_app_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'appora_private', 'public'
AS $function$ select appora_private.record_ai_edit_failure(p_user_id,p_app_id); $function$;

CREATE OR REPLACE FUNCTION public.appora_recover_stale_ai_credit_reservations(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ select appora_private.recover_stale_ai_credit_reservations(p_user_id); $function$;

CREATE OR REPLACE FUNCTION public.appora_release_ai_credits(p_user_id uuid, p_request_id uuid, p_reason text DEFAULT 'failed'::text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ select appora_private.release_ai_credits(p_user_id,p_request_id,p_reason); $function$;

CREATE OR REPLACE FUNCTION public.appora_reserve_ai_credits(p_user_id uuid, p_request_id uuid, p_amount bigint, p_operation_type text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ select appora_private.reserve_ai_credits(p_user_id,p_request_id,p_amount,p_operation_type); $function$;

CREATE OR REPLACE FUNCTION public.appora_reset_ai_edit_failures(p_user_id uuid, p_app_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'appora_private', 'public'
AS $function$ select appora_private.reset_ai_edit_failures(p_user_id,p_app_id); $function$;

CREATE OR REPLACE FUNCTION public.appora_save_ai_edited_app(p_user_id uuid, p_app_id uuid, p_html_content text, p_request_id uuid, p_actual_credits bigint, p_usage_metadata jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select appora_private.save_ai_edited_app(
    p_user_id,p_app_id,p_html_content,p_request_id,p_actual_credits,p_usage_metadata
  );
$function$;

CREATE OR REPLACE FUNCTION public.appora_save_ai_generated_app(p_user_id uuid, p_app_name text, p_app_idea text, p_html_content text, p_appora_app_id uuid, p_request_id uuid, p_actual_credits bigint, p_usage_metadata jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select appora_private.save_ai_generated_app(
    p_user_id,p_app_name,p_app_idea,p_html_content,p_appora_app_id,
    p_request_id,p_actual_credits,p_usage_metadata
  );
$function$;

CREATE OR REPLACE FUNCTION public.appora_set_ai_edit_provider_cooldown(p_user_id uuid, p_app_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'appora_private', 'public'
AS $function$ select appora_private.set_ai_edit_provider_cooldown(p_user_id,p_app_id); $function$;

CREATE OR REPLACE FUNCTION public.appora_settle_ai_credits(p_user_id uuid, p_request_id uuid, p_actual_credits bigint, p_usage_metadata jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ select appora_private.settle_ai_credits(p_user_id,p_request_id,p_actual_credits,p_usage_metadata); $function$;

CREATE OR REPLACE FUNCTION public.complete_app_edit(p_user_id uuid, p_app_id uuid, p_app_format text, p_html_content text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_entitlement_id uuid;
begin
  if coalesce(auth.jwt() ->> 'role','') <> 'service_role' then
    raise exception 'not_authorized';
  end if;
  if p_user_id is null or p_app_id is null or p_app_format not in ('html','apk')
     or p_html_content is null or length(p_html_content) < 100
     or length(p_html_content) > 2000000 then
    raise exception 'invalid_app_edit';
  end if;
  if not exists(select 1 from public.user_apps where id=p_app_id and user_id=p_user_id for update) then
    raise exception 'app_not_owned_by_customer';
  end if;

  select id into v_entitlement_id
  from appora_private.app_entitlements
  where user_id=p_user_id and app_id=p_app_id
    and entitlement_type='app_edit' and app_format=p_app_format
    and used_at is null
  order by created_at asc
  for update skip locked
  limit 1;

  if v_entitlement_id is null then
    raise exception 'no_unused_edit_entitlement';
  end if;

  update public.user_apps
  set html_content=p_html_content, updated_at=now()
  where id=p_app_id and user_id=p_user_id;

  update appora_private.app_entitlements
  set used_at=now()
  where id=v_entitlement_id and user_id=p_user_id and used_at is null;

  return jsonb_build_object('ok',true,'used_entitlement_id',v_entitlement_id,'app_id',p_app_id,'app_format',p_app_format);
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_customer_apk_build_job(p_job_id uuid, p_user_id uuid, p_app_id uuid, p_storage_path text, p_app_updated_at timestamp with time zone, p_credits bigint DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_debit jsonb;
  v_active record;
BEGIN
  IF coalesce(auth.jwt() ->> 'role', '') <> 'service_role' THEN
    RAISE EXCEPTION 'not_authorized';
  END IF;
  IF p_job_id IS NULL OR p_user_id IS NULL OR p_app_id IS NULL
     OR p_storage_path IS NULL OR length(trim(p_storage_path)) = 0
     OR p_credits <> 100 THEN
    RAISE EXCEPTION 'invalid_apk_build_request';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended(p_user_id::text || ':' || p_app_id::text, 0)
  );

  SELECT id, status
    INTO v_active
    FROM public.apk_build_jobs
   WHERE user_id = p_user_id
     AND app_id = p_app_id
     AND status IN ('queued', 'building')
   ORDER BY created_at DESC
   LIMIT 1
   FOR UPDATE;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'ok', true,
      'already_active', true,
      'job_id', v_active.id,
      'status', v_active.status,
      'credits_charged', 0
    );
  END IF;

  INSERT INTO public.apk_build_jobs(
    id, user_id, app_id, storage_path, status, credits_charged,
    credits_refunded, app_updated_at
  ) VALUES (
    p_job_id, p_user_id, p_app_id, p_storage_path, 'queued', p_credits,
    false, p_app_updated_at
  );

  v_debit := appora_private.consume_credits(
    p_user_id,
    p_credits,
    'apk_build',
    'apk-build:' || p_job_id::text,
    jsonb_build_object('job_id', p_job_id, 'app_id', p_app_id)
  );

  IF coalesce((v_debit ->> 'ok')::boolean, false) IS NOT TRUE THEN
    DELETE FROM public.apk_build_jobs WHERE id = p_job_id;
    RETURN jsonb_build_object(
      'ok', false,
      'reason', coalesce(v_debit ->> 'reason', 'credit_debit_failed'),
      'balance', v_debit -> 'balance'
    );
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'job_id', p_job_id,
    'credits_charged', p_credits,
    'balance', v_debit -> 'balance'
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fail_customer_apk_build_job(p_job_id uuid, p_error_code text DEFAULT 'apk_build_failed'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_job public.apk_build_jobs%rowtype;
  v_refund jsonb;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;

  select * into v_job
  from public.apk_build_jobs
  where id = p_job_id
  for update;

  if not found then
    return jsonb_build_object('ok', false, 'reason', 'job_not_found');
  end if;
  if v_job.status = 'completed' then
    return jsonb_build_object('ok', true, 'status', 'completed', 'refunded', false);
  end if;
  if v_job.status = 'failed' and v_job.credits_refunded then
    return jsonb_build_object('ok', true, 'status', 'failed', 'refunded', true, 'duplicate', true);
  end if;

  if v_job.credits_charged > 0 and not v_job.credits_refunded then
    v_refund := appora_private.grant_credits(
      v_job.user_id,
      v_job.credits_charged,
      'refund',
      'apk_build_failed',
      'apk-build-refund:' || v_job.id::text,
      null,
      jsonb_build_object('job_id', v_job.id, 'app_id', v_job.app_id, 'reason', coalesce(p_error_code, 'apk_build_failed'))
    );
  end if;

  update public.apk_build_jobs
  set status = 'failed',
      error_code = coalesce(nullif(trim(p_error_code), ''), 'apk_build_failed'),
      credits_refunded = (credits_charged > 0),
      updated_at = now()
  where id = p_job_id;

  return jsonb_build_object(
    'ok', true,
    'status', 'failed',
    'refunded', (v_job.credits_charged > 0),
    'refund', coalesce(v_refund, '{}'::jsonb)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.fulfill_payment_order(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.payment_orders%rowtype;
  v_now timestamptz := now();
  v_amount bigint;
  v_bonus bigint := 0;
  v_interval text;
  v_starts_at timestamptz;
  v_ends_at timestamptz;
  v_subscription_end timestamptz;
  v_previous_end timestamptz;
  v_active_end timestamptz;
  v_expiry timestamptz;
  v_result jsonb;
  v_balance bigint;
  v_grace_renewal boolean := false;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;

  select * into v_order
  from public.payment_orders
  where id = p_order_id
  for update;

  if not found then raise exception 'payment_order_not_found'; end if;
  if v_order.fulfillment_status = 'fulfilled' then
    return jsonb_build_object('ok', true, 'duplicate', true, 'status', 'fulfilled');
  end if;
  if v_order.fulfillment_enabled is not true then
    return jsonb_build_object('ok', false, 'eligible', false, 'status', 'not_enabled');
  end if;
  if v_order.status <> 'paid' or v_order.payment_captured is not true
     or v_order.razorpay_payment_id is null then
    raise exception 'payment_not_confirmed';
  end if;

  case v_order.product_code
    when 'topup_mini' then v_amount := 20;
    when 'topup_29' then v_amount := 50;
    when 'topup_49' then v_amount := 100;
    when 'topup_starter' then v_amount := 50;
    when 'topup_smart' then v_amount := 100;
    when 'topup_99' then v_amount := 200;
    when 'topup_199' then v_amount := 500;
    when 'monthly_basic' then v_amount := 800; v_interval := 'month';
    when 'monthly_pro' then v_amount := 1700; v_interval := 'month';
    when 'monthly_business' then v_amount := 3500; v_interval := 'month';
    when 'yearly_basic' then v_amount := 3000; v_interval := 'year';
    when 'yearly_pro' then v_amount := 6500; v_interval := 'year';
    when 'yearly_business' then v_amount := 16000; v_interval := 'year';
    when 'app_html', 'app_apk', 'edit_html', 'edit_apk' then
      if v_order.app_id is null then raise exception 'app_id_required_for_entitlement'; end if;
      if not exists (
        select 1 from public.user_apps a
        where a.id = v_order.app_id and a.user_id = v_order.user_id
      ) then raise exception 'app_not_owned_by_customer'; end if;
      insert into appora_private.app_entitlements(
        user_id, app_id, payment_order_id, entitlement_type, app_format
      ) values (
        v_order.user_id, v_order.app_id, v_order.id,
        case when v_order.product_code like 'edit_%' then 'app_edit' else 'app_download' end,
        case when v_order.product_code like '%_html' then 'html' else 'apk' end
      );
      update public.payment_orders
      set fulfillment_status = 'fulfilled', fulfilled_at = v_now, updated_at = v_now
      where id = v_order.id;
      return jsonb_build_object(
        'ok', true, 'duplicate', false, 'status', 'fulfilled',
        'entitlement', case when v_order.product_code like 'edit_%' then 'app_edit' else 'app_download' end,
        'format', case when v_order.product_code like '%_html' then 'html' else 'apk' end
      );
    else
      raise exception 'unsupported_product_code';
  end case;

  insert into appora_private.credit_accounts(user_id)
  values (v_order.user_id) on conflict (user_id) do nothing;
  perform 1 from appora_private.credit_accounts
  where user_id = v_order.user_id for update;

  if v_order.product_code like 'topup_%' then
    perform appora_private.expire_credit_grants(v_order.user_id);

    select max(s.ends_at) into v_subscription_end
    from appora_private.billing_subscriptions s
    where s.user_id = v_order.user_id
      and s.billing_interval in ('month', 'year')
      and s.status = 'active'
      and s.ends_at > v_now;

    v_expiry := coalesce(v_subscription_end, v_now + interval '24 hours');

    v_result := appora_private.grant_credits(
      v_order.user_id, v_amount, 'topup', v_order.product_code,
      'payment:' || v_order.id::text || ':topup', v_expiry,
      jsonb_build_object(
        'payment_order_id', v_order.id,
        'razorpay_payment_id', v_order.razorpay_payment_id,
        'validity_policy', case
          when v_subscription_end is null then '24_hours_without_active_subscription'
          else 'active_subscription_expiry'
        end,
        'subscription_expires_at', v_subscription_end
      )
    );
  else
    select max(s.ends_at) into v_active_end
    from appora_private.billing_subscriptions s
    where s.user_id = v_order.user_id
      and s.billing_interval in ('month', 'year')
      and s.status = 'active'
      and s.ends_at > v_now;

    select max(s.ends_at) into v_previous_end
    from appora_private.billing_subscriptions s
    where s.user_id = v_order.user_id
      and s.billing_interval in ('month', 'year');

    v_starts_at := greatest(
      coalesce((
        select max(s.ends_at)
        from appora_private.billing_subscriptions s
        where s.user_id = v_order.user_id
          and s.billing_interval = v_interval
          and s.status = 'active'
          and s.ends_at > v_now
      ), v_now),
      v_now
    );
    v_ends_at := case
      when v_interval = 'month' then v_starts_at + interval '1 month'
      else v_starts_at + interval '1 year'
    end;

    v_grace_renewal := v_active_end is null
      and v_previous_end is not null
      and v_previous_end <= v_now
      and v_previous_end + interval '7 days' > v_now;

    if v_previous_end is not null and v_active_end is null
       and v_previous_end + interval '7 days' <= v_now then
      update appora_private.credit_grants
      set expires_at = v_previous_end
      where user_id = v_order.user_id
        and grant_type = 'bonus'
        and source = 'signup_welcome_bonus'
        and expires_at is null;
    end if;

    perform appora_private.expire_credit_grants(v_order.user_id);

    if v_grace_renewal then
      update appora_private.credit_grants
      set expires_at = v_ends_at,
          metadata = metadata || jsonb_build_object(
            'carried_forward_on_renewal', true,
            'renewal_payment_order_id', v_order.id
          )
      where user_id = v_order.user_id
        and grant_type in ('monthly_plan','yearly_plan','bonus')
        and remaining_amount > 0
        and (
          expires_at = v_previous_end
          or (grant_type = 'bonus' and source = 'signup_welcome_bonus' and expires_at is null)
        );
    else
      update appora_private.credit_grants
      set expires_at = v_ends_at,
          metadata = metadata || jsonb_build_object('subscription_expires_at',v_ends_at)
      where user_id = v_order.user_id
        and grant_type = 'bonus'
        and source = 'signup_welcome_bonus'
        and expires_at is null;
    end if;

    insert into appora_private.billing_subscriptions(
      user_id, payment_order_id, plan_code, billing_interval, starts_at, ends_at, status
    ) values (
      v_order.user_id, v_order.id, v_order.product_code, v_interval,
      v_starts_at, v_ends_at, 'active'
    );

    v_result := appora_private.grant_credits(
      v_order.user_id, v_amount,
      case when v_interval = 'month' then 'monthly_plan' else 'yearly_plan' end,
      v_order.product_code, 'payment:' || v_order.id::text || ':plan', v_ends_at,
      jsonb_build_object(
        'payment_order_id', v_order.id,
        'plan_code', v_order.product_code,
        'period_end', v_ends_at,
        'renewal_grace_carry_forward', v_grace_renewal
      )
    );

    v_bonus := 100;
    v_result := appora_private.grant_credits(
      v_order.user_id, v_bonus, 'bonus', 'subscription_welcome_bonus',
      'payment:' || v_order.id::text || ':bonus', v_ends_at,
      jsonb_build_object(
        'payment_order_id', v_order.id,
        'reason', 'subscription_purchase_bonus',
        'bonus_credits', v_bonus,
        'renewal_grace_carry_forward', v_grace_renewal
      )
    );
  end if;

  select balance into v_balance
  from appora_private.credit_accounts
  where user_id = v_order.user_id;

  update public.payment_orders
  set fulfillment_status = 'fulfilled', fulfilled_at = v_now, updated_at = v_now
  where id = v_order.id;

  return jsonb_build_object(
    'ok', true, 'duplicate', false, 'status', 'fulfilled',
    'credits', v_amount, 'bonus_credits', v_bonus, 'balance', v_balance
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_billing_summary(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_balance bigint;
  v_subscriptions jsonb;
  v_latest_subscription jsonb;
  v_entitlements jsonb;
  v_payments jsonb;
  v_credit_history jsonb;
begin
  if coalesce(auth.jwt()->>'role','')<>'service_role' then
    raise exception 'not_authorized';
  end if;

  perform appora_private.expire_credit_grants(p_user_id);

  select coalesce(a.balance,0) into v_balance
  from (select p_user_id as user_id) x
  left join appora_private.credit_accounts a on a.user_id=x.user_id;

  select coalesce(jsonb_agg(jsonb_build_object(
    'plan_code',s.plan_code,'billing_interval',s.billing_interval,
    'starts_at',s.starts_at,'ends_at',s.ends_at,'status',s.status
  ) order by s.ends_at desc),'[]'::jsonb)
  into v_subscriptions
  from appora_private.billing_subscriptions s
  where s.user_id=p_user_id and s.status='active' and s.ends_at>now();

  select case when s.payment_order_id is null then null else jsonb_build_object(
    'plan_code',s.plan_code,'billing_interval',s.billing_interval,
    'starts_at',s.starts_at,'ends_at',s.ends_at,'status',s.status,
    'grace_deadline',s.ends_at+interval '7 days',
    'grace_active',s.ends_at<=now() and s.ends_at+interval '7 days'>now()
  ) end
  into v_latest_subscription
  from (
    select * from appora_private.billing_subscriptions
    where user_id=p_user_id
    order by ends_at desc,created_at desc
    limit 1
  ) s;

  select coalesce(jsonb_agg(jsonb_build_object(
    'app_id',e.app_id,'entitlement_type',e.entitlement_type,
    'app_format',e.app_format,'created_at',e.created_at,'used_at',e.used_at
  ) order by e.created_at desc),'[]'::jsonb)
  into v_entitlements from appora_private.app_entitlements e where e.user_id=p_user_id;

  select coalesce(jsonb_agg(jsonb_build_object(
    'product_code',p.product_code,'amount_paise',p.amount_paise,
    'status',p.status,'fulfillment_status',p.fulfillment_status,'created_at',p.created_at
  ) order by p.created_at desc),'[]'::jsonb)
  into v_payments from (
    select * from public.payment_orders where user_id=p_user_id
    order by created_at desc limit 10
  ) p;

  select coalesce(jsonb_agg(jsonb_build_object(
    'entry_type',c.entry_type,'amount',c.amount,'balance_after',c.balance_after,
    'source',c.source,'reason',coalesce(c.metadata->>'reason',c.metadata->>'operation_type'),
    'created_at',c.created_at
  ) order by c.created_at desc),'[]'::jsonb)
  into v_credit_history from (
    select entry_type,amount,balance_after,source,metadata,created_at
    from appora_private.credit_ledger where user_id=p_user_id
    order by created_at desc limit 20
  ) c;

  return jsonb_build_object(
    'balance',v_balance,
    'subscriptions',v_subscriptions,
    'latest_subscription',v_latest_subscription,
    'entitlements',v_entitlements,
    'recent_payments',v_payments,
    'recent_credit_history',v_credit_history
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.is_appora_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select coalesce((auth.jwt() ->> 'email') = 'mahenderdeshwalia@gmail.com', false);
$function$;

CREATE OR REPLACE FUNCTION public.process_razorpay_webhook_event(p_event_id text, p_event_type text, p_razorpay_order_id text, p_razorpay_payment_id text, p_amount_paise bigint, p_currency text, p_payment_status text, p_payment_captured boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_event appora_private.razorpay_webhook_events%rowtype;
  v_order public.payment_orders%rowtype;
  v_fulfillment jsonb;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then raise exception 'not_authorized'; end if;
  if p_event_id is null or length(p_event_id) < 1 or length(p_event_id) > 255 then raise exception 'invalid_event_id'; end if;
  insert into appora_private.razorpay_webhook_events(event_id,event_type,razorpay_order_id,razorpay_payment_id,amount_paise,currency,payment_status,payment_captured)
  values(p_event_id,p_event_type,p_razorpay_order_id,p_razorpay_payment_id,p_amount_paise,p_currency,p_payment_status,coalesce(p_payment_captured,false))
  on conflict(event_id) do nothing;
  select * into v_event from appora_private.razorpay_webhook_events where event_id=p_event_id for update;
  if v_event.event_type <> p_event_type
     or v_event.razorpay_order_id is distinct from p_razorpay_order_id
     or v_event.razorpay_payment_id is distinct from p_razorpay_payment_id
     or v_event.amount_paise is distinct from p_amount_paise
     or v_event.currency is distinct from p_currency
     or v_event.payment_status is distinct from p_payment_status
     or v_event.payment_captured is distinct from coalesce(p_payment_captured,false) then
    raise exception 'webhook_event_id_payload_mismatch';
  end if;
  if v_event.status in ('processed','ignored') then return jsonb_build_object('ok',true,'duplicate',true,'status',v_event.status,'result',v_event.result); end if;
  if p_event_type <> 'payment.captured' then
    update appora_private.razorpay_webhook_events set status='ignored',result=jsonb_build_object('reason','event_not_used_for_fulfillment'),processed_at=now() where event_id=p_event_id;
    return jsonb_build_object('ok',true,'status','ignored','reason','event_not_used_for_fulfillment');
  end if;
  if coalesce(p_payment_status,'') <> 'captured' or p_payment_captured is not true or coalesce(p_amount_paise,0)<=0 or coalesce(p_currency,'')<>'INR' or p_razorpay_order_id is null or p_razorpay_payment_id is null then
    update appora_private.razorpay_webhook_events set status='ignored',result=jsonb_build_object('reason','payment_not_captured_or_invalid'),processed_at=now() where event_id=p_event_id;
    return jsonb_build_object('ok',true,'status','ignored','reason','payment_not_captured_or_invalid');
  end if;
  select * into v_order from public.payment_orders where razorpay_order_id=p_razorpay_order_id for update;
  if not found then
    update appora_private.razorpay_webhook_events set status='ignored',result=jsonb_build_object('reason','order_not_found'),processed_at=now() where event_id=p_event_id;
    return jsonb_build_object('ok',true,'status','ignored','reason','order_not_found');
  end if;
  if v_order.fulfillment_enabled is not true then
    update appora_private.razorpay_webhook_events set status='ignored',result=jsonb_build_object('reason','legacy_order_not_eligible'),processed_at=now() where event_id=p_event_id;
    return jsonb_build_object('ok',true,'status','ignored','reason','legacy_order_not_eligible');
  end if;
  if v_order.amount_paise<>p_amount_paise or v_order.currency<>p_currency or (v_order.razorpay_payment_id is not null and v_order.razorpay_payment_id<>p_razorpay_payment_id) then
    update appora_private.razorpay_webhook_events set status='ignored',result=jsonb_build_object('reason','payment_details_do_not_match_order'),processed_at=now() where event_id=p_event_id;
    return jsonb_build_object('ok',true,'status','ignored','reason','payment_details_do_not_match_order');
  end if;
  if v_order.status not in ('created','paid') then
    update appora_private.razorpay_webhook_events set status='ignored',result=jsonb_build_object('reason','order_not_in_fulfillable_state'),processed_at=now() where event_id=p_event_id;
    return jsonb_build_object('ok',true,'status','ignored','reason','order_not_in_fulfillable_state');
  end if;
  if v_order.status='created' then
    update public.payment_orders set status='paid',razorpay_payment_id=p_razorpay_payment_id,signature_verified=false,payment_captured=true,paid_at=coalesce(paid_at,now()),updated_at=now() where id=v_order.id;
  elsif v_order.razorpay_payment_id<>p_razorpay_payment_id or v_order.payment_captured is not true then raise exception 'paid_order_payment_state_mismatch';
  end if;
  v_fulfillment:=public.fulfill_payment_order(v_order.id);
  if coalesce((v_fulfillment->>'status'),'')<>'fulfilled' then raise exception 'payment_fulfillment_not_completed'; end if;
  update appora_private.razorpay_webhook_events set status='processed',result=v_fulfillment,processed_at=now() where event_id=p_event_id;
  return jsonb_build_object('ok',true,'duplicate',false,'status','processed','fulfillment',v_fulfillment);
end;
$function$;

CREATE OR REPLACE FUNCTION public.sync_customer_profile()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_balance bigint;
  v_grant_id uuid;
  v_bonus_key text;
begin
  if coalesce(new.raw_user_meta_data ->> 'account_type', '') = 'generated_app_user' then
    delete from public.customer_profiles where user_id = new.id;
    return new;
  end if;

  insert into public.customer_profiles (user_id, full_name, email, phone)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name', ''),
    coalesce(new.email, ''),
    nullif(new.raw_user_meta_data ->> 'phone', '')
  )
  on conflict (user_id) do update
  set email = excluded.email,
      full_name = case when excluded.full_name <> '' then excluded.full_name else public.customer_profiles.full_name end,
      phone = coalesce(excluded.phone, public.customer_profiles.phone);

  -- Grant the signup bonus only on the original auth.users INSERT.
  -- The per-user idempotency key prevents duplicate grants on retries.
  if tg_op = 'INSERT' then
    v_bonus_key := 'welcome-bonus:' || new.id::text;

    insert into appora_private.credit_accounts(user_id)
    values (new.id)
    on conflict (user_id) do nothing;

    select balance into v_balance
    from appora_private.credit_accounts
    where user_id = new.id
    for update;

    if not exists (
      select 1
      from appora_private.credit_ledger
      where user_id = new.id and idempotency_key = v_bonus_key
    ) then
      insert into appora_private.credit_grants(
        user_id, grant_type, source, granted_amount, remaining_amount,
        expires_at, idempotency_key, metadata
      ) values (
        new.id, 'bonus', 'signup_welcome_bonus', 100, 100,
        null, v_bonus_key,
        jsonb_build_object('reason','new_customer_signup','bonus_credits',100)
      )
      returning id into v_grant_id;

      update appora_private.credit_accounts
      set balance = balance + 100, updated_at = now()
      where user_id = new.id
      returning balance into v_balance;

      insert into appora_private.credit_ledger(
        user_id, grant_id, entry_type, amount, balance_after,
        source, idempotency_key, metadata
      ) values (
        new.id, v_grant_id, 'grant', 100, v_balance,
        'signup_welcome_bonus', v_bonus_key,
        jsonb_build_object('reason','new_customer_signup','bonus_credits',100)
      );
    end if;
  end if;

  return new;
end;
$function$;

ALTER TABLE "appora_private"."ai_credit_reservations" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "appora_private"."ai_edit_failure_limits" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "appora_private"."app_entitlements" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "appora_private"."billing_subscriptions" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "appora_private"."credit_accounts" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "appora_private"."credit_grants" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "appora_private"."credit_ledger" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "appora_private"."razorpay_webhook_events" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."ai_edit_jobs" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."ai_generation_jobs" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."ai_usage_events" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."apk_build_jobs" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."app_notifications" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."appora_app_data" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."customer_profiles" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."payment_orders" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."product_roadmap" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."support_messages" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."user_apps" ENABLE ROW LEVEL SECURITY;

CREATE POLICY "ai_generation_jobs_service_role_only" ON "public"."ai_generation_jobs" AS PERMISSIVE FOR ALL TO "service_role" USING (true) WITH CHECK (true);
CREATE POLICY "Users and APPORA admin can read AI usage events" ON "public"."ai_usage_events" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((( SELECT auth.uid() AS uid) = user_id) OR ( SELECT is_appora_admin() AS is_appora_admin)));
CREATE POLICY "Users can insert their own AI usage events" ON "public"."ai_usage_events" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((user_id = ( SELECT auth.uid() AS uid)));
CREATE POLICY "Users can read their own app notifications" ON "public"."app_notifications" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "Users can update their own notification read state" ON "public"."app_notifications" AS PERMISSIVE FOR UPDATE TO "authenticated" USING ((( SELECT auth.uid() AS uid) = user_id)) WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "End users can delete their own app data" ON "public"."appora_app_data" AS PERMISSIVE FOR DELETE TO "authenticated" USING ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "End users can insert their own app data" ON "public"."appora_app_data" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "End users can read their own app data" ON "public"."appora_app_data" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "End users can update their own app data" ON "public"."appora_app_data" AS PERMISSIVE FOR UPDATE TO "authenticated" USING ((( SELECT auth.uid() AS uid) = user_id)) WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "Customers can update own profile" ON "public"."customer_profiles" AS PERMISSIVE FOR UPDATE TO "authenticated" USING ((( SELECT auth.uid() AS uid) = user_id)) WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "Customers can view own profile or admin can view all" ON "public"."customer_profiles" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((( SELECT auth.uid() AS uid) = user_id) OR ( SELECT is_appora_admin() AS is_appora_admin)));
CREATE POLICY "APPORA admins can delete roadmap items" ON "public"."product_roadmap" AS PERMISSIVE FOR DELETE TO "authenticated" USING (is_appora_admin());
CREATE POLICY "APPORA admins can insert roadmap items" ON "public"."product_roadmap" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK (is_appora_admin());
CREATE POLICY "APPORA admins can update roadmap items" ON "public"."product_roadmap" AS PERMISSIVE FOR UPDATE TO "authenticated" USING (is_appora_admin()) WITH CHECK (is_appora_admin());
CREATE POLICY "Public can view published roadmap items" ON "public"."product_roadmap" AS PERMISSIVE FOR SELECT TO "anon", "authenticated" USING (((is_published = true) OR is_appora_admin()));
CREATE POLICY "APPORA admin can update messages" ON "public"."support_messages" AS PERMISSIVE FOR UPDATE TO "authenticated" USING (( SELECT is_appora_admin() AS is_appora_admin)) WITH CHECK (( SELECT is_appora_admin() AS is_appora_admin));
CREATE POLICY "Customers and APPORA admin can view support messages" ON "public"."support_messages" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((( SELECT auth.uid() AS uid) = user_id) OR ( SELECT is_appora_admin() AS is_appora_admin)));
CREATE POLICY "Customers can send messages" ON "public"."support_messages" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "Users and APPORA admin can view customer apps" ON "public"."user_apps" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((( SELECT auth.uid() AS uid) = user_id) OR ( SELECT is_appora_admin() AS is_appora_admin)));
CREATE POLICY "Users can create their own apps" ON "public"."user_apps" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "Users can delete their own apps" ON "public"."user_apps" AS PERMISSIVE FOR DELETE TO "authenticated" USING ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "Users can update their own apps" ON "public"."user_apps" AS PERMISSIVE FOR UPDATE TO "authenticated" USING ((( SELECT auth.uid() AS uid) = user_id)) WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "customer_apps_delete_own_folder" ON "storage"."objects" AS PERMISSIVE FOR DELETE TO "authenticated" USING (((bucket_id = 'customer-apps'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));
CREATE POLICY "customer_apps_insert_own_folder" ON "storage"."objects" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK (((bucket_id = 'customer-apps'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));
CREATE POLICY "customer_apps_select_own_folder" ON "storage"."objects" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((bucket_id = 'customer-apps'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));
CREATE POLICY "customer_apps_update_own_folder" ON "storage"."objects" AS PERMISSIVE FOR UPDATE TO "authenticated" USING (((bucket_id = 'customer-apps'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text))) WITH CHECK (((bucket_id = 'customer-apps'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));

CREATE TRIGGER notify_credit_ledger_change AFTER INSERT ON appora_private.credit_ledger FOR EACH ROW EXECUTE FUNCTION appora_private.emit_credit_ledger_notification();
CREATE TRIGGER on_auth_user_profile_sync AFTER INSERT OR UPDATE OF email, raw_user_meta_data ON auth.users FOR EACH ROW EXECUTE FUNCTION sync_customer_profile();
CREATE TRIGGER notify_ai_edit_job_status AFTER INSERT OR UPDATE OF status ON ai_edit_jobs FOR EACH ROW EXECUTE FUNCTION appora_private.emit_job_status_notification();
CREATE TRIGGER notify_ai_generation_job_status AFTER INSERT OR UPDATE OF status ON ai_generation_jobs FOR EACH ROW EXECUTE FUNCTION appora_private.emit_job_status_notification();
CREATE TRIGGER notify_apk_build_job_status AFTER INSERT OR UPDATE OF status ON apk_build_jobs FOR EACH ROW EXECUTE FUNCTION appora_private.emit_job_status_notification();

REVOKE ALL ON TABLE "appora_private"."ai_credit_reservations" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "appora_private"."ai_edit_failure_limits" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "appora_private"."app_entitlements" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "appora_private"."billing_subscriptions" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "appora_private"."credit_accounts" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "appora_private"."credit_grants" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "appora_private"."credit_ledger" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "appora_private"."razorpay_webhook_events" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "public"."ai_edit_jobs" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "public"."ai_generation_jobs" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "public"."ai_usage_events" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "public"."apk_build_jobs" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "public"."app_notifications" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "public"."appora_app_data" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "public"."customer_profiles" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "public"."payment_orders" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "public"."product_roadmap" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "public"."support_messages" FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TABLE "public"."user_apps" FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE "appora_private"."ai_edit_failure_limits" TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE "appora_private"."app_entitlements" TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE "appora_private"."billing_subscriptions" TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE "appora_private"."credit_accounts" TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE "appora_private"."credit_grants" TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE "appora_private"."credit_ledger" TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE "appora_private"."razorpay_webhook_events" TO service_role;
GRANT ALL PRIVILEGES ON TABLE "public"."ai_edit_jobs" TO service_role;
GRANT ALL PRIVILEGES ON TABLE "public"."ai_generation_jobs" TO service_role;
GRANT SELECT, INSERT ON TABLE "public"."ai_usage_events" TO authenticated;
GRANT ALL PRIVILEGES ON TABLE "public"."ai_usage_events" TO service_role;
GRANT ALL PRIVILEGES ON TABLE "public"."apk_build_jobs" TO service_role;
GRANT SELECT ON TABLE "public"."app_notifications" TO authenticated;
GRANT ALL PRIVILEGES ON TABLE "public"."app_notifications" TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE "public"."appora_app_data" TO authenticated;
GRANT ALL PRIVILEGES ON TABLE "public"."appora_app_data" TO service_role;
GRANT SELECT, UPDATE ON TABLE "public"."customer_profiles" TO authenticated;
GRANT ALL PRIVILEGES ON TABLE "public"."customer_profiles" TO service_role;
GRANT ALL PRIVILEGES ON TABLE "public"."payment_orders" TO service_role;
GRANT SELECT ON TABLE "public"."product_roadmap" TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE "public"."product_roadmap" TO authenticated;
GRANT ALL PRIVILEGES ON TABLE "public"."product_roadmap" TO service_role;
GRANT SELECT, INSERT, UPDATE ON TABLE "public"."support_messages" TO authenticated;
GRANT ALL PRIVILEGES ON TABLE "public"."support_messages" TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE "public"."user_apps" TO authenticated;
GRANT ALL PRIVILEGES ON TABLE "public"."user_apps" TO service_role;
REVOKE UPDATE (read_at) ON TABLE public.app_notifications FROM PUBLIC, anon, authenticated, service_role;
GRANT UPDATE (read_at) ON TABLE public.app_notifications TO authenticated;
REVOKE ALL ON SEQUENCE "public"."support_messages_id_seq" FROM PUBLIC, anon, authenticated, service_role;
GRANT USAGE, SELECT, UPDATE ON SEQUENCE "public"."support_messages_id_seq" TO authenticated, service_role;
REVOKE ALL ON SEQUENCE "public"."support_messages_id_seq" FROM PUBLIC, anon, authenticated, service_role;
GRANT USAGE, SELECT, UPDATE ON SEQUENCE "public"."support_messages_id_seq" TO authenticated, service_role;
REVOKE ALL ON SEQUENCE "public"."support_messages_id_seq" FROM PUBLIC, anon, authenticated, service_role;
GRANT USAGE, SELECT, UPDATE ON SEQUENCE "public"."support_messages_id_seq" TO authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."check_ai_edit_limit"(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."claim_ai_edit_job"(uuid, bigint) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."complete_ai_edit_job"(uuid, bigint, text, bigint, jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."complete_ai_generation_job"(uuid, bigint, text, bigint, jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."consume_credits"(uuid, bigint, text, text, jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."create_ai_edit_job"(uuid, uuid, uuid, uuid, uuid, text, text, bigint) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."create_ai_generation_job"(uuid, uuid, uuid, uuid, text, text, text, bigint) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."emit_credit_ledger_notification"() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."emit_job_status_notification"() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."expire_credit_grants"(uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."fail_ai_edit_job"(uuid, bigint, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."fail_ai_generation_job"(uuid, bigint, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."grant_credits"(uuid, bigint, text, text, text, timestamp with time zone, jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."record_ai_edit_failure"(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."recover_stale_ai_credit_reservations"(uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."release_ai_credits"(uuid, uuid, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."reserve_ai_credits"(uuid, uuid, bigint, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."reset_ai_edit_failures"(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."restore_ai_reservation_credits"(uuid, uuid, bigint, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."save_ai_edited_app"(uuid, uuid, text, uuid, bigint, jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."save_ai_generated_app"(uuid, text, text, text, uuid, uuid, bigint, jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."set_ai_edit_provider_cooldown"(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "appora_private"."settle_ai_credits"(uuid, uuid, bigint, jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."admin_billing_report"() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_check_ai_edit_limit"(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_claim_ai_edit_job"(uuid, bigint) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_complete_ai_edit_job"(uuid, bigint, text, bigint, jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_complete_ai_generation_job"(uuid, bigint, text, bigint, jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_create_ai_edit_job"(uuid, uuid, uuid, uuid, uuid, text, text, bigint) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_create_ai_generation_job"(uuid, uuid, uuid, uuid, text, text, text, bigint) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_fail_ai_edit_job"(uuid, bigint, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_fail_ai_generation_job"(uuid, bigint, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_record_ai_edit_failure"(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_recover_stale_ai_credit_reservations"(uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_release_ai_credits"(uuid, uuid, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_reserve_ai_credits"(uuid, uuid, bigint, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_reset_ai_edit_failures"(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_save_ai_edited_app"(uuid, uuid, text, uuid, bigint, jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_save_ai_generated_app"(uuid, text, text, text, uuid, uuid, bigint, jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_set_ai_edit_provider_cooldown"(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."appora_settle_ai_credits"(uuid, uuid, bigint, jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."complete_app_edit"(uuid, uuid, text, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."create_customer_apk_build_job"(uuid, uuid, uuid, text, timestamp with time zone, bigint) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."fail_customer_apk_build_job"(uuid, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."fulfill_payment_order"(uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."get_billing_summary"(uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."is_appora_admin"() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."process_razorpay_webhook_event"(text, text, text, text, bigint, text, text, boolean) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION "public"."sync_customer_profile"() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION "appora_private"."check_ai_edit_limit"(uuid, uuid) TO "service_role";
GRANT EXECUTE ON FUNCTION "appora_private"."consume_credits"(uuid, bigint, text, text, jsonb) TO "service_role";
GRANT EXECUTE ON FUNCTION "appora_private"."expire_credit_grants"(uuid) TO "service_role";
GRANT EXECUTE ON FUNCTION "appora_private"."grant_credits"(uuid, bigint, text, text, text, timestamp with time zone, jsonb) TO "service_role";
GRANT EXECUTE ON FUNCTION "appora_private"."record_ai_edit_failure"(uuid, uuid) TO "service_role";
GRANT EXECUTE ON FUNCTION "appora_private"."release_ai_credits"(uuid, uuid, text) TO "service_role";
GRANT EXECUTE ON FUNCTION "appora_private"."reserve_ai_credits"(uuid, uuid, bigint, text) TO "service_role";
GRANT EXECUTE ON FUNCTION "appora_private"."reset_ai_edit_failures"(uuid, uuid) TO "service_role";
GRANT EXECUTE ON FUNCTION "appora_private"."restore_ai_reservation_credits"(uuid, uuid, bigint, text) TO "service_role";
GRANT EXECUTE ON FUNCTION "appora_private"."save_ai_edited_app"(uuid, uuid, text, uuid, bigint, jsonb) TO "service_role";
GRANT EXECUTE ON FUNCTION "appora_private"."save_ai_generated_app"(uuid, text, text, text, uuid, uuid, bigint, jsonb) TO "service_role";
GRANT EXECUTE ON FUNCTION "appora_private"."set_ai_edit_provider_cooldown"(uuid, uuid) TO "service_role";
GRANT EXECUTE ON FUNCTION "appora_private"."settle_ai_credits"(uuid, uuid, bigint, jsonb) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."admin_billing_report"() TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_check_ai_edit_limit"(uuid, uuid) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_claim_ai_edit_job"(uuid, bigint) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_complete_ai_edit_job"(uuid, bigint, text, bigint, jsonb) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_complete_ai_generation_job"(uuid, bigint, text, bigint, jsonb) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_create_ai_edit_job"(uuid, uuid, uuid, uuid, uuid, text, text, bigint) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_create_ai_generation_job"(uuid, uuid, uuid, uuid, text, text, text, bigint) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_fail_ai_edit_job"(uuid, bigint, text) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_fail_ai_generation_job"(uuid, bigint, text) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_record_ai_edit_failure"(uuid, uuid) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_recover_stale_ai_credit_reservations"(uuid) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_release_ai_credits"(uuid, uuid, text) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_reserve_ai_credits"(uuid, uuid, bigint, text) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_reset_ai_edit_failures"(uuid, uuid) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_save_ai_edited_app"(uuid, uuid, text, uuid, bigint, jsonb) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_save_ai_generated_app"(uuid, text, text, text, uuid, uuid, bigint, jsonb) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_set_ai_edit_provider_cooldown"(uuid, uuid) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."appora_settle_ai_credits"(uuid, uuid, bigint, jsonb) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."complete_app_edit"(uuid, uuid, text, text) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."create_customer_apk_build_job"(uuid, uuid, uuid, text, timestamp with time zone, bigint) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."fail_customer_apk_build_job"(uuid, text) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."fulfill_payment_order"(uuid) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."get_billing_summary"(uuid) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."is_appora_admin"() TO "anon";
GRANT EXECUTE ON FUNCTION "public"."is_appora_admin"() TO "authenticated";
GRANT EXECUTE ON FUNCTION "public"."is_appora_admin"() TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."process_razorpay_webhook_event"(text, text, text, text, bigint, text, text, boolean) TO "service_role";
GRANT EXECUTE ON FUNCTION "public"."sync_customer_profile"() TO "service_role";
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types) VALUES ('customer-apps', 'customer-apps', false, NULL, NULL);
