import { createClient } from "npm:@supabase/supabase-js@2";
const cors = {"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info, x-appora-timestamp, x-appora-nonce, x-appora-signature","Access-Control-Allow-Methods":"POST, OPTIONS"};
const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...cors,"Content-Type":"application/json"}});
function hexToBytes(hex:string):Uint8Array<ArrayBuffer>|null{if(!/^[0-9a-f]{64}$/i.test(hex))return null;const out=new Uint8Array(32);for(let i=0;i<32;i++)out[i]=parseInt(hex.slice(i*2,i*2+2),16);return out;}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return json({error:"Method not allowed"},405);
 try{
  const secret=Deno.env.get("APPORA_INTERNAL_BILLING_SECRET");if(!secret)return json({error:"Billing secret is not configured."},503);
  const authHeader=req.headers.get("Authorization")||"";const token=authHeader.startsWith("Bearer ")?authHeader.slice(7):"";
  if(!token)return json({error:"User authentication required."},401);
  const url=Deno.env.get("SUPABASE_URL")!;const publishableKeys=Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
  const publishableKey=publishableKeys?JSON.parse(publishableKeys).default:Deno.env.get("SUPABASE_ANON_KEY");
  if(!publishableKey)return json({error:"Authentication service unavailable."},503);
  const authClient=createClient(url,publishableKey,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:userData,error:authError}=await authClient.auth.getUser(token);
  if(authError||!userData.user)return json({error:"Invalid user session."},401);
  const rawBody=await req.text();const body=JSON.parse(rawBody);
  if(String(body?.user_id||"")!==userData.user.id)return json({error:"User identity mismatch."},403);
  const timestamp=req.headers.get("X-Appora-Timestamp")||"";const nonce=req.headers.get("X-Appora-Nonce")||"";
  const signature=hexToBytes(req.headers.get("X-Appora-Signature")||"");const parsedTimestamp=Number(timestamp);const now=Math.floor(Date.now()/1000);
  if(!Number.isSafeInteger(parsedTimestamp)||Math.abs(now-parsedTimestamp)>300||!/^[a-f0-9]{32}$/i.test(nonce)||!signature)return json({error:"Invalid or expired signed request."},401);
  const key=await crypto.subtle.importKey("raw",new TextEncoder().encode(secret),{name:"HMAC",hash:"SHA-256"},false,["verify"]);
  const message=new TextEncoder().encode(timestamp+"."+nonce+"."+userData.user.id+"."+rawBody);
  if(!await crypto.subtle.verify("HMAC",key,signature,message))return json({error:"Invalid billing signature."},401);
  const serviceKey=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!serviceKey)return json({error:"Billing service unavailable."},503);
  const admin=createClient(url,serviceKey,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:deleting,error:deletionCheckError}=await admin.rpc("appora_is_account_deletion_pending",{p_user_id:userData.user.id});
  if(deletionCheckError)return json({error:"Unable to verify account status."},503);
  if(deleting===true && !["release","recover_stale_reservations"].includes(body.action))return json({error:"Account deletion is in progress."},409);
  if(body.action==="recover_stale_reservations"){
   const {data,error}=await admin.rpc("appora_recover_stale_ai_credit_reservations",{p_user_id:userData.user.id});
   if(error)throw error;
   if(!data||data.ok!==true)return json({error:"Stale reservation recovery could not be confirmed."},500);
   return json(data);
  }
  const requestId=String(body.request_id||"");
  if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(requestId))return json({error:"Invalid request ID."},400);
  let result;
  if(body.action==="reserve"){
   const amount=Number(body.amount);if(!Number.isSafeInteger(amount)||amount<=0||amount>1000000||!["generate","edit"].includes(body.operation_type))return json({error:"Invalid reservation request."},400);
   const {data,error}=await admin.rpc("appora_reserve_ai_credits",{p_user_id:userData.user.id,p_request_id:requestId,p_amount:amount,p_operation_type:body.operation_type});if(error)throw error;result=data;
  }else if(body.action==="settle"){
   const amount=Number(body.actual_credits);if(!Number.isSafeInteger(amount)||amount<0||amount>1000000)return json({error:"Invalid settlement request."},400);
   const {data,error}=await admin.rpc("appora_settle_ai_credits",{p_user_id:userData.user.id,p_request_id:requestId,p_actual_credits:amount,p_usage_metadata:body.usage_metadata&&typeof body.usage_metadata==="object"?body.usage_metadata:{}});if(error)throw error;result=data;
  }else if(body.action==="release"){
   const reason=String(body.reason||"failed").slice(0,80);const {data,error}=await admin.rpc("appora_release_ai_credits",{p_user_id:userData.user.id,p_request_id:requestId,p_reason:reason});if(error)throw error;result=data;
  }else if(body.action==="save_generate"){
   const apporaAppId=String(body.appora_app_id||"");
   const appName=String(body.app_name||"");
   const appIdea=String(body.app_idea||"");
   const html=String(body.html_content||"");
   const amount=Number(body.actual_credits);
   const normalizedHtml=html.toLowerCase();
   if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(apporaAppId)||
      !appName.trim()||appName.length>160||!appIdea.trim()||appIdea.length>20000||
      html.length<20||html.length>2000000||!normalizedHtml.includes("<!doctype html")||!normalizedHtml.includes("</html>")||
      !Number.isSafeInteger(amount)||amount<0||amount>1000000)return json({error:"Invalid generated app save."},400);
   const {data,error}=await admin.rpc("appora_save_ai_generated_app",{
    p_user_id:userData.user.id,p_app_name:appName,p_app_idea:appIdea,p_html_content:html,
    p_appora_app_id:apporaAppId,p_request_id:requestId,p_actual_credits:amount,
    p_usage_metadata:body.usage_metadata&&typeof body.usage_metadata==="object"?body.usage_metadata:{}
   });
   if(error)throw error;result=data;
  }else if(body.action==="save_edit"){
   const appId=String(body.app_id||"");
   const html=String(body.html_content||"");
   const amount=Number(body.actual_credits);
   const normalizedHtml=html.toLowerCase();
   if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(appId)||
      html.length<20||html.length>2000000||!normalizedHtml.includes("<!doctype html")||!normalizedHtml.includes("</html>")||
      !Number.isSafeInteger(amount)||amount<0||amount>1000000)return json({error:"Invalid edited app save."},400);
   const {data,error}=await admin.rpc("appora_save_ai_edited_app",{
    p_user_id:userData.user.id,p_app_id:appId,p_html_content:html,p_request_id:requestId,
    p_actual_credits:amount,p_usage_metadata:body.usage_metadata&&typeof body.usage_metadata==="object"?body.usage_metadata:{}
   });
   if(error)throw error;result=data;
  }else if(["edit_limit_check","edit_limit_fail","edit_limit_success","edit_limit_provider_cooldown"].includes(body.action)){
   const appId=String(body.app_id||"");
   if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(appId))return json({error:"Invalid app ID."},400);
   const rpcName=body.action==="edit_limit_check"?"appora_check_ai_edit_limit":body.action==="edit_limit_fail"?"appora_record_ai_edit_failure":body.action==="edit_limit_provider_cooldown"?"appora_set_ai_edit_provider_cooldown":"appora_reset_ai_edit_failures";
   const {data,error}=await admin.rpc(rpcName,{p_user_id:userData.user.id,p_app_id:appId});
   if(error)throw error;result=data;
  }else return json({error:"Unsupported billing action."},400);
  return json(result);
 }catch(_error){return json({error:"AI billing operation failed safely."},500);}
});