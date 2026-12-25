/* APPORA Native Private Storage API: chunked transfers, local-only. */
(() => {
  if (window.APPORA_NATIVE_FILES) return;
  const bridge=window.apporaNativeStorage;
  if(!bridge||typeof bridge.postMessage!=="function"){console.warn("Native bridge unavailable; browser-local API remains active.");return;}
  const pending=new Map(); let sequence=0;
  function request(action,fields={}) {
    const requestId="ns-"+Date.now()+"-"+(++sequence);
    return new Promise((resolve,reject)=>{
      const timeout=setTimeout(()=>{pending.delete(requestId);reject(new Error("Native storage request timed out."));},120000);
      pending.set(requestId,{resolve,reject,timeout}); bridge.postMessage(JSON.stringify({requestId,action,...fields}));
    });
  }
  bridge.onmessage=(event)=>{let r;try{r=JSON.parse(event.data);}catch(_){return;}const p=pending.get(r.requestId);if(!p)return;clearTimeout(p.timeout);pending.delete(r.requestId);if(r.ok)p.resolve(r.result);else p.reject(new Error(r.error||"Native storage failed."));};
  const MAX=1024*1024*1024;
  const api={
    mode:"native-private",available:true,
    async save(file){
      if(!(file instanceof Blob))throw new Error("save() expects a File or Blob.");
      if(file.size<1||file.size>MAX)throw new Error("File size must be between 1 byte and 1 GB.");
      const name=String(file.name||("upload-"+Date.now())).slice(0,120);
      const s=await request("saveStart",{name,mimeType:file.type||"application/octet-stream",size:file.size});
      const chunk=Math.min(s.chunkBytes||262144,262144);
      try{
        for(let offset=0;offset<file.size;offset+=chunk){
          const b=new Uint8Array(await file.slice(offset,Math.min(offset+chunk,file.size)).arrayBuffer());let binary="";
          for(let i=0;i<b.length;i+=32768)binary+=String.fromCharCode(...b.subarray(i,i+32768));
          await request("saveChunk",{uploadId:s.uploadId,offset,data:btoa(binary)});
        }
        return await request("saveFinish",{uploadId:s.uploadId});
      }catch(e){try{await request("saveAbort",{uploadId:s.uploadId});}catch(_){}throw e;}
    },
    async readStream(name,onChunk){
      if(typeof onChunk!=="function")throw new Error("readStream() expects an onChunk callback.");
      const info=await request("readInfo",{name:String(name)}),chunk=Math.min(info.chunkBytes||262144,262144);
      for(let offset=0;offset<info.size;offset+=chunk){
        const len=Math.min(chunk,info.size-offset),r=await request("readChunk",{name:String(name),offset,length:len});
        const bin=atob(r.data),bytes=new Uint8Array(bin.length);
        for(let i=0;i<bin.length;i++)bytes[i]=bin.charCodeAt(i);
        await onChunk(bytes,offset,info);
      }
      return {name:info.name,size:info.size,mimeType:info.mimeType||"application/octet-stream"};
    },
    async read(name){
      const parts=[];
      const info=await api.readStream(name,bytes=>{parts.push(bytes);});
      return new Blob(parts,{type:info.mimeType});
    },
    async export(name){return request("export",{name:String(name)});},
    async list(){const r=await request("list");return r.files||[];},
    async delete(name){return request("delete",{name:String(name)});}
  };
  window.APPORA_NATIVE_FILES=api;let current=window.APPORA;
  try{Object.defineProperty(window,"APPORA",{configurable:true,enumerable:true,get(){return current;},set(v){current=v;if(v&&typeof v==="object")v.files=api;}});}
  catch(_){if(current&&typeof current==="object")current.files=api;}
  if(current&&typeof current==="object")current.files=api;
  console.info("APPORA Native Storage ready (1 GB/file, chunked).");
})();
