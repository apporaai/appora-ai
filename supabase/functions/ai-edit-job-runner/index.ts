import {createClient} from "npm:@supabase/supabase-js@2";
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-github-token, x-github-run-id","Access-Control-Allow-Methods":"POST, OPTIONS"};
const out=(x:unknown,s=200)=>new Response(JSON.stringify(x),{status:s,headers:{...cors,"Content-Type":"application/json"}});
async function trusted(t:string,id:string){
  if(!t||!/^\d+$/.test(id)) return false;
  const r=await fetch(`https://api.github.com/repos/apporaai/appora-ai/actions/runs/${id}`,{headers:{Authorization:`Bearer ${t}`,Accept:"application/vnd.github+json"}});
  if(!r.ok) return false;
  const x=await r.json();
  return x.repository?.full_name==="apporaai/appora-ai"&&x.event==="workflow_dispatch"&&x.head_branch==="production/appora-production"&&x.path===".github/workflows/customer-ai-edit-production.yml";
}
Deno.serve(async r=>{
  if(r.method==="OPTIONS") return new Response("ok",{headers:cors});
  let rpc="unknown";
  try{
    const t=r.headers.get("x-github-token")||"",rid=r.headers.get("x-github-run-id")||"";
    if(!await trusted(t,rid)) return out({error:"Untrusted Production runner"},403);
    const b=await r.json();
    const url=Deno.env.get("SUPABASE_URL")||"";
    const key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"";
    const keys=Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
    let pub="";
    if(keys){try{pub=JSON.parse(keys)?.default||"";}catch(e){console.error("Invalid SUPABASE_PUBLISHABLE_KEYS JSON");}}
    pub=pub||Deno.env.get("SUPABASE_PUBLISHABLE_KEY")||Deno.env.get("SUPABASE_ANON_KEY")||"";
    if(!url||!key) return out({error:"Worker configuration unavailable"},503);
    const db=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
    let args:Record<string,unknown>;
    if(b.action==="claim"){rpc="appora_claim_ai_edit_job";args={p_job_id:b.job_id,p_github_run_id:Number(rid)};}
    else if(b.action==="complete"){rpc="appora_complete_ai_edit_job";args={p_job_id:b.job_id,p_github_run_id:Number(rid),p_html_content:b.html_content,p_actual_credits:b.actual_credits,p_usage_metadata:b.usage_metadata||{}};}
    else if(b.action==="fail"){rpc="appora_fail_ai_edit_job";args={p_job_id:b.job_id,p_github_run_id:Number(rid),p_error_code:String(b.error_code||"edit_failed").slice(0,80)};}
    else return out({error:"Invalid action"},400);
    const {data,error}=await db.rpc(rpc,args);
    if(error){
      const code=String(error.code||"rpc_error").slice(0,40);
      console.error("AI Edit RPC failed",rpc,code,String(error.message||"").slice(0,240));
      return out({error:"Edit job operation failed safely",diagnostic_code:code},500);
    }
    if(b.action==="claim"&&!pub){console.error("AI Edit runner configuration missing publishable key");return out({error:"Worker configuration unavailable"},503);}
    return out(b.action==="claim"?{...data,supabase_url:url,supabase_publishable_key:pub}:data);
  }catch(e){
    const message=e instanceof Error?e.message:String(e);
    console.error("AI Edit job operation failed",rpc,message.slice(0,240));
    return out({error:"Edit job operation failed safely",diagnostic_code:"runner_internal_error"},500);
  }
});