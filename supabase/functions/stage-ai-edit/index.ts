import {createClient} from "npm:@supabase/supabase-js@2";
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const out=(x:unknown,s=200)=>new Response(JSON.stringify(x),{status:s,headers:{...cors,"Content-Type":"application/json"}});
Deno.serve(async r=>{if(r.method==="OPTIONS")return new Response("ok",{headers:cors});try{
const auth=r.headers.get("Authorization")||"";if(!auth.startsWith("Bearer "))return out({error:"Sign-in required"},401);
const url=Deno.env.get("SUPABASE_URL")!,key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,keys=Deno.env.get("SUPABASE_PUBLISHABLE_KEYS"),pub=keys?JSON.parse(keys).default:(Deno.env.get("SUPABASE_PUBLISHABLE_KEY")||Deno.env.get("SUPABASE_ANON_KEY")),gh=Deno.env.get("GITHUB_TOKEN");
if(!url||!key||!pub||!gh)return out({error:"Worker configuration unavailable"},503);
const u=createClient(url,pub,{global:{headers:{Authorization:auth}},auth:{persistSession:false,autoRefreshToken:false}});
const {data:user,error:ue}=await u.auth.getUser(auth.slice(7));if(ue||!user.user)return out({error:"Invalid session"},401);
const db=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});const {data:deleting,error:deletionCheckError}=await db.rpc("appora_is_account_deletion_pending",{p_user_id:user.user.id});if(deletionCheckError)return out({error:"Unable to verify account status"},503);if(deleting===true)return out({error:"Account deletion is in progress"},409);const b=await r.json();if(b?.action==="status"){const {data:latest,error}=await db.from("ai_edit_jobs").select("id,app_id,status,error_code,saved_app_id,updated_at,created_at").eq("user_id",user.user.id).order("created_at",{ascending:false}).limit(1).maybeSingle();if(error)throw error;return out({ok:true,job:latest});}if(!b.request_id||!b.app_id||!b.appora_app_id||!b.prompt||b.prompt.length<100||b.prompt.length>2000000||!Number.isSafeInteger(b.reserved_credits)||b.reserved_credits<=0)return out({error:"Invalid Edit request"},400);
const {data:j,error}=await db.rpc("appora_create_ai_edit_job",{p_job_id:b.request_id,p_user_id:user.user.id,p_request_id:b.request_id,p_app_id:b.app_id,p_appora_app_id:b.appora_app_id,p_app_name:b.app_name,p_prompt:b.prompt,p_reserved_credits:b.reserved_credits});
if(error)throw error;
if(!j?.ok){
 const insufficient=j?.reason==="insufficient_credits",busy=j?.reason==="ai_operation_in_progress",available=Number(j?.balance??0);
 return out({
  error:busy?"Another AI task is already running. Please wait until it finishes or fails.":insufficient?"Not enough Credits for this Edit.":j?.reason||"Could not reserve Credits",
  reason:j?.reason,
  required_credits:insufficient?b.reserved_credits:undefined,
  available_credits:insufficient?available:undefined,
  shortfall:insufficient?Math.max(0,b.reserved_credits-available):undefined
 },busy?409:insufficient?402:409);
}
if(!j.existing){const d=await fetch("https://api.github.com/repos/apporaai/appora-ai/actions/workflows/customer-ai-edit.yml/dispatches",{method:"POST",headers:{Authorization:`Bearer ${gh}`,Accept:"application/vnd.github+json","X-GitHub-Api-Version":"2022-11-28","Content-Type":"application/json"},body:JSON.stringify({ref:"staging/appora-staging",inputs:{job_id:j.job_id}})});
if(!d.ok){const detail=(await d.text()).slice(0,500);console.error(`GitHub workflow dispatch rejected: HTTP ${d.status}; ${detail}`);await db.rpc("appora_fail_ai_edit_job",{p_job_id:j.job_id,p_github_run_id:null,p_error_code:"workflow_dispatch_failed"});return out({error:"Background Edit could not start; Credits released"},502);}}
return out({ok:true,status:j.status||"queued",job_id:j.job_id,existing:Boolean(j.existing)},202);
}catch(e){console.error("AI Edit queue error",e instanceof Error?e.message:String(e));return out({error:"Could not safely queue AI Edit"},500);}});