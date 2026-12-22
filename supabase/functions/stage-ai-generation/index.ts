import { createClient } from "npm:@supabase/supabase-js@2";
const cors={ "Access-Control-Allow-Origin":"*", "Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info", "Access-Control-Allow-Methods":"POST, OPTIONS" };
const json=(b:unknown,s=200)=>new Response(JSON.stringify(b),{status:s,headers:{...cors,"Content-Type":"application/json"}});
const uuid=(v:unknown)=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(v);
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return json({error:"Method not allowed"},405);
 try{
  const auth=req.headers.get("Authorization")||"";
  if(!auth.startsWith("Bearer "))return json({error:"Sign-in required"},401);
  const url=Deno.env.get("SUPABASE_URL")!,service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const keys=Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
  const publishable=keys?JSON.parse(keys).default:(Deno.env.get("SUPABASE_ANON_KEY")??Deno.env.get("SUPABASE_PUBLISHABLE_KEY"));
  const gh=Deno.env.get("GITHUB_TOKEN");
  if(!url||!service||!publishable||!gh)return json({error:"Staging worker configuration unavailable"},503);
  const userClient=createClient(url,publishable,{global:{headers:{Authorization:auth}},auth:{persistSession:false,autoRefreshToken:false}});
  const {data:userData,error:userError}=await userClient.auth.getUser(auth.slice(7));
  if(userError||!userData.user)return json({error:"Invalid session"},401);
  const b=await req.json().catch(()=>null);
  if(!b||!uuid(b.request_id)||!uuid(b.appora_app_id)||typeof b.app_name!=="string"||!b.app_name.trim()||b.app_name.length>160||
     typeof b.app_idea!=="string"||!b.app_idea.trim()||b.app_idea.length>20000||
     typeof b.prompt!=="string"||b.prompt.length<100||b.prompt.length>100000||
     !Number.isSafeInteger(b.reserved_credits)||b.reserved_credits<=0||b.reserved_credits>1000000)
    return json({error:"Invalid generation request"},400);
  const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:deleting,error:deletionCheckError}=await admin.rpc("appora_is_account_deletion_pending",{p_user_id:userData.user.id});
  if(deletionCheckError)return json({error:"Unable to verify account status"},503);
  if(deleting===true)return json({error:"Account deletion is in progress"},409);
  const {data:created,error:createError}=await admin.rpc("appora_create_ai_generation_job",{
    p_job_id:b.request_id,p_user_id:userData.user.id,p_request_id:b.request_id,p_appora_app_id:b.appora_app_id,
    p_app_name:b.app_name.trim(),p_app_idea:b.app_idea.trim(),p_prompt:b.prompt,p_reserved_credits:b.reserved_credits
  });
  if(createError)throw createError;
  if(!created?.ok){
    const insufficient=created?.reason==="insufficient_credits";
    const busy=created?.reason==="ai_operation_in_progress";
    const available=Number(created?.balance??0);
    return json({
      error:busy?"Another AI task is already running. Please wait until it finishes or fails.":insufficient?"Not enough Credits for this generation.":"Unable to reserve Credits safely.",
      reason:created?.reason,
      required_credits:insufficient?b.reserved_credits:undefined,
      available_credits:insufficient?available:undefined,
      shortfall:insufficient?Math.max(0,b.reserved_credits-available):undefined,
      balance:created?.balance
    },busy?409:insufficient?402:409);
  }
  const jobId=created.job_id;
  const {data:job,error:jobError}=await admin.from("ai_generation_jobs").select("id,status,github_run_id").eq("id",jobId).eq("user_id",userData.user.id).maybeSingle();
  if(jobError||!job)return json({error:"Generation job could not be loaded"},500);
  if(!created.existing&&job.status==="queued"&&job.github_run_id===null){
    const dispatch=await fetch("https://api.github.com/repos/apporaai/appora-ai/actions/workflows/customer-apk-build.yml/dispatches",{
      method:"POST",headers:{Authorization:`Bearer ${gh}`,Accept:"application/vnd.github+json","X-GitHub-Api-Version":"2022-11-28","Content-Type":"application/json"},
      body:JSON.stringify({ref:"staging/appora-staging",inputs:{job_id:jobId}})
    });
    if(!dispatch.ok){
      await admin.rpc("appora_fail_ai_generation_job",{p_job_id:jobId,p_github_run_id:null,p_error_code:"workflow_dispatch_failed"});
      return json({error:"Background generation could not be started. Reserved Credits have been returned."},502);
    }
  }
  return json({ok:true,status:job.status==="running"?"running":"queued",job_id:jobId,existing:Boolean(created.existing)},202);
 }catch(_e){return json({error:"Could not safely queue app generation"},500);}
});