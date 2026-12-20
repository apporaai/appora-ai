-- Reject a reused Razorpay webhook event ID when ANY stored payment payload field differs.
-- This follow-up migration is required because the clean Production baseline was already applied.
CREATE OR REPLACE FUNCTION public.process_razorpay_webhook_event(
  p_event_id text,
  p_event_type text,
  p_razorpay_order_id text,
  p_razorpay_payment_id text,
  p_amount_paise bigint,
  p_currency text,
  p_payment_status text,
  p_payment_captured boolean
)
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
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;
  if p_event_id is null or length(p_event_id) < 1 or length(p_event_id) > 255 then
    raise exception 'invalid_event_id';
  end if;

  insert into appora_private.razorpay_webhook_events(
    event_id,event_type,razorpay_order_id,razorpay_payment_id,
    amount_paise,currency,payment_status,payment_captured
  )
  values(
    p_event_id,p_event_type,p_razorpay_order_id,p_razorpay_payment_id,
    p_amount_paise,p_currency,p_payment_status,coalesce(p_payment_captured,false)
  )
  on conflict(event_id) do nothing;

  select * into v_event
  from appora_private.razorpay_webhook_events
  where event_id=p_event_id
  for update;

  -- A repeated event ID must reproduce the complete original payload.
  if v_event.event_type <> p_event_type
     or v_event.razorpay_order_id is distinct from p_razorpay_order_id
     or v_event.razorpay_payment_id is distinct from p_razorpay_payment_id
     or v_event.amount_paise is distinct from p_amount_paise
     or v_event.currency is distinct from p_currency
     or v_event.payment_status is distinct from p_payment_status
     or v_event.payment_captured is distinct from coalesce(p_payment_captured,false) then
    raise exception 'webhook_event_id_payload_mismatch';
  end if;

  if v_event.status in ('processed','ignored') then
    return jsonb_build_object('ok',true,'duplicate',true,'status',v_event.status,'result',v_event.result);
  end if;

  if p_event_type <> 'payment.captured' then
    update appora_private.razorpay_webhook_events
    set status='ignored',result=jsonb_build_object('reason','event_not_used_for_fulfillment'),processed_at=now()
    where event_id=p_event_id;
    return jsonb_build_object('ok',true,'status','ignored','reason','event_not_used_for_fulfillment');
  end if;

  if coalesce(p_payment_status,'') <> 'captured'
     or p_payment_captured is not true
     or coalesce(p_amount_paise,0)<=0
     or coalesce(p_currency,'')<>'INR'
     or p_razorpay_order_id is null
     or p_razorpay_payment_id is null then
    update appora_private.razorpay_webhook_events
    set status='ignored',result=jsonb_build_object('reason','payment_not_captured_or_invalid'),processed_at=now()
    where event_id=p_event_id;
    return jsonb_build_object('ok',true,'status','ignored','reason','payment_not_captured_or_invalid');
  end if;

  select * into v_order
  from public.payment_orders
  where razorpay_order_id=p_razorpay_order_id
  for update;

  if not found then
    update appora_private.razorpay_webhook_events
    set status='ignored',result=jsonb_build_object('reason','order_not_found'),processed_at=now()
    where event_id=p_event_id;
    return jsonb_build_object('ok',true,'status','ignored','reason','order_not_found');
  end if;

  if v_order.fulfillment_enabled is not true then
    update appora_private.razorpay_webhook_events
    set status='ignored',result=jsonb_build_object('reason','legacy_order_not_eligible'),processed_at=now()
    where event_id=p_event_id;
    return jsonb_build_object('ok',true,'status','ignored','reason','legacy_order_not_eligible');
  end if;

  if v_order.amount_paise<>p_amount_paise
     or v_order.currency<>p_currency
     or (v_order.razorpay_payment_id is not null and v_order.razorpay_payment_id<>p_razorpay_payment_id) then
    update appora_private.razorpay_webhook_events
    set status='ignored',result=jsonb_build_object('reason','payment_details_do_not_match_order'),processed_at=now()
    where event_id=p_event_id;
    return jsonb_build_object('ok',true,'status','ignored','reason','payment_details_do_not_match_order');
  end if;

  if v_order.status not in ('created','paid') then
    update appora_private.razorpay_webhook_events
    set status='ignored',result=jsonb_build_object('reason','order_not_in_fulfillable_state'),processed_at=now()
    where event_id=p_event_id;
    return jsonb_build_object('ok',true,'status','ignored','reason','order_not_in_fulfillable_state');
  end if;

  if v_order.status='created' then
    update public.payment_orders
    set status='paid',razorpay_payment_id=p_razorpay_payment_id,
        signature_verified=false,payment_captured=true,
        paid_at=coalesce(paid_at,now()),updated_at=now()
    where id=v_order.id;
  elsif v_order.razorpay_payment_id<>p_razorpay_payment_id or v_order.payment_captured is not true then
    raise exception 'paid_order_payment_state_mismatch';
  end if;

  v_fulfillment:=public.fulfill_payment_order(v_order.id);
  if coalesce((v_fulfillment->>'status'),'')<>'fulfilled' then
    raise exception 'payment_fulfillment_not_completed';
  end if;

  update appora_private.razorpay_webhook_events
  set status='processed',result=v_fulfillment,processed_at=now()
  where event_id=p_event_id;

  return jsonb_build_object('ok',true,'duplicate',false,'status','processed','fulfillment',v_fulfillment);
end;
$function$;

REVOKE ALL ON FUNCTION public.process_razorpay_webhook_event(text,text,text,text,bigint,text,text,boolean)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.process_razorpay_webhook_event(text,text,text,text,bigint,text,text,boolean)
TO service_role;
