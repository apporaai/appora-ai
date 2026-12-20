import { createClient } from "npm:@supabase/supabase-js@2";
const cors={ "Access-Control-Allow-Origin":"*", "Access-Control-Allow-Headers":"authorization, apikey, content-type, x-github-token, x-github-run-id", "Access-Control-Allow-Methods":"POST, OPTIONS" };
const json=(b:unknown,s=200)=>new Response(JSON.stringify(b),{status:s,headers:{...cors,"Content-Type":"application/json"}});
const uuid=(v:unknown)=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(v);
async function trusted(token:string,runId:string){
 const r=await fetch(`https://api.github.com/repos/apporaai/appora-ai/actions/runs/${runId}`,{headers:{Authorization:`Bearer ${token}`,Accept:"application/vnd.github+json","X-GitHub-Api-Version":"2022-11-28"}});
 if(!r.ok)return false;const x=await r.json();
 return x.repository?.full_name==="apporaai/appora-ai"&&x.event==="workflow_dispatch"&&x.head_branch==="production/appora-production"&&x.path===".github/workflows/customer-apk-build-production.yml";
}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return json({error:"Method not allowed"},405);
 try{
  const token=req.headers.get("x-github-token")||"",runId=req.headers.get("x-github-run-id")||"";
  if(!token||!/^\d+$/.test(runId)||!await trusted(token,runId))return json({error:"Trusted Production runner required"},403);
  const b=await req.json().catch(()=>null);if(!uuid(b?.job_id))return json({error:"Valid job_id required"},400);
  const url=Deno.env.get("SUPABASE_URL")!,service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const keys=Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
  const publishable=keys?JSON.parse(keys).default:(Deno.env.get("SUPABASE_ANON_KEY")??Deno.env.get("SUPABASE_PUBLISHABLE_KEY"));
  if(!url||!service||!publishable)return json({error:"Worker configuration unavailable"},503);
  const db=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:job,error:loadError}=await db.from("ai_generation_jobs").select("id,user_id,appora_app_id,app_name,app_idea,prompt,reserved_credits,status,github_run_id,attempts").eq("id",b.job_id).maybeSingle();
  if(loadError||!job)return json({error:"Generation job not found"},404);
  if(job.status==="running"&&job.github_run_id===Number(runId))return json({job_id:job.id,appora_app_id:job.appora_app_id,app_name:job.app_name,app_idea:job.app_idea,prompt:job.prompt,reserved_credits:job.reserved_credits,user_id:job.user_id,supabase_url:url,supabase_publishable_key:publishable});
  if(job.status!=="queued")return json({error:"Job already claimed or finished"},409);
  const {data:claimed,error:claimError}=await db.from("ai_generation_jobs").update({status:"running",github_run_id:Number(runId),attempts:Number(job.attempts||0)+1,updated_at:new Date().toISOString()}).eq("id",job.id).eq("status","queued").select("id").maybeSingle();
  if(claimError||!claimed)return json({error:"Job was claimed by another runner"},409);
  return json({job_id:job.id,appora_app_id:job.appora_app_id,app_name:job.app_name,app_idea:job.app_idea,prompt:job.prompt,reserved_credits:job.reserved_credits,user_id:job.user_id,supabase_url:url,supabase_publishable_key:publishable});
 }catch(_e){return json({error:"Unable to claim generation job"},500);}
});