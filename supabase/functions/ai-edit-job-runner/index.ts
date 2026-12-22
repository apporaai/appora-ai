import {createClient} from "npm:@supabase/supabase-js@2";
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-github-token, x-github-run-id","Access-Control-Allow-Methods":"POST, OPTIONS"};
const out=(x:unknown,s=200)=>new Response(JSON.stringify(x),{status:s,headers:{...cors,"Content-Type":"application/json"}});
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const MAX_BODY=2_200_000;
async function trusted(t:string,id:string){
  if(!t||!/^[0-9]+$/.test(id)) return false;
  const r=await fetch(`https://api.github.com/repos/apporaai/appora-ai/actions/runs/${id}`,{headers:{Authorization:`Bearer ${t}`,Accept:"application/vnd.github+json","X-GitHub-Api-Version":"2022-11-28"}});
  if(!r.ok) return false;
  const x=await r.json();
  return x.repository?.full_name==="apporaai/appora-ai"&&x.event==="workflow_dispatch"&&x.head_branch==="staging/appora-staging"&&x.path===".github/workflows/customer-ai-edit.yml";
}
Deno.serve(async r=>{
  if(r.method==="OPTIONS") return new Response("ok",{headers:cors});
  if(r.method!=="POST") return out({error:"Method not allowed"},405);
  const declared=Number(r.headers.get("content-length")||0);
  if(declared>MAX_BODY) return out({error:"Request body too large"},413);
  let rpc="unknown";
  try{
    const t=r.headers.get("x-github-token")||"",rid=r.headers.get("x-github-run-id")||"";
    if(!await trusted(t,rid)) return out({error:"Untrusted runner"},403);
    const raw=await r.text();
    if(raw.length>MAX_BODY) return out({error:"Request body too large"},413);
    let b:Record<string,unknown>;
    try{b=JSON.parse(raw);}catch{return out({error:"Invalid JSON body"},400);}
    if(!b||typeof b!=="object"||Array.isArray(b)) return out({error:"Invalid request body"},400);
    const action=b.action;
    if(typeof b.job_id!=="string"||!UUID.test(b.job_id)) return out({error:"Valid job_id required"},400);
    if(action==="complete"){
      if(typeof b.html_content!=="string"||b.html_content.length<20||b.html_content.length>2_000_000||!b.html_content.toLowerCase().includes("<!doctype html")||!b.html_content.toLowerCase().includes("</html>")) return out({error:"Invalid HTML content"},400);
      if(!Number.isSafeInteger(b.actual_credits)||Number(b.actual_credits)<0||Number(b.actual_credits)>1_000_000) return out({error:"Invalid actual_credits"},400);
      if(b.usage_metadata!==undefined&&(!b.usage_metadata||typeof b.usage_metadata!=="object"||Array.isArray(b.usage_metadata))) return out({error:"Invalid usage_metadata"},400);
    }else if(action==="fail"){
      if(b.error_code!==undefined&&typeof b.error_code!=="string") return out({error:"Invalid error_code"},400);
    }else if(action!=="claim") return out({error:"Invalid action"},400);
    const url=Deno.env.get("SUPABASE_URL")||"";
    const key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"";
    const keys=Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
    let pub="";
    if(keys){try{pub=JSON.parse(keys)?.default||"";}catch{console.error("Invalid SUPABASE_PUBLISHABLE_KEYS JSON");}}
    pub=pub||Deno.env.get("SUPABASE_PUBLISHABLE_KEY")||Deno.env.get("SUPABASE_ANON_KEY")||"";
    if(!url||!key) return out({error:"Worker configuration unavailable"},503);
    const db=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
    let args:Record<string,unknown>;
    if(action==="claim"){rpc="appora_claim_ai_edit_job";args={p_job_id:b.job_id,p_github_run_id:Number(rid)};}
    else if(action==="complete"){rpc="appora_complete_ai_edit_job";args={p_job_id:b.job_id,p_github_run_id:Number(rid),p_html_content:b.html_content,p_actual_credits:b.actual_credits,p_usage_metadata:b.usage_metadata||{}};}
    else{rpc="appora_fail_ai_edit_job";args={p_job_id:b.job_id,p_github_run_id:Number(rid),p_error_code:String(b.error_code||"edit_failed").slice(0,80)};}
    const {data,error}=await db.rpc(rpc,args);
    if(error){
      const code=String(error.code||"rpc_error").slice(0,40);
      console.error("AI Edit RPC failed",rpc,code,String(error.message||"").slice(0,240));
      return out({error:"Edit job operation failed safely",diagnostic_code:code},500);
    }
    if(action==="claim"&&!pub){console.error("AI Edit runner configuration missing publishable key");return out({error:"Worker configuration unavailable"},503);}
    return out(action==="claim"?{...data,supabase_url:url,supabase_publishable_key:pub}:data);
  }catch(e){
    const message=e instanceof Error?e.message:String(e);
    console.error("AI Edit job operation failed",rpc,message.slice(0,240));
    return out({error:"Edit job operation failed safely",diagnostic_code:"runner_internal_error"},500);
  }
});