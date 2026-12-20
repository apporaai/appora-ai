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
  const db=createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data,error}=await db.rpc("appora_fail_ai_generation_job",{p_job_id:b.job_id,p_github_run_id:Number(runId),p_error_code:String(b.error_code||"generation_failed").slice(0,80)});
  if(error)throw error;return json(data||{ok:false},data?.ok?200:409);
 }catch(_e){return json({error:"Failure recovery could not be confirmed"},500);}
});